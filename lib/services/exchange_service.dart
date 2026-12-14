import 'package:drift/drift.dart';
import '../database/app_database.dart';
import '../format.dart';
import 'audit_service.dart';
import 'sales_service.dart';

class ExchangeLine {
  ExchangeLine({
    required this.drinkId,
    required this.qty,
    required this.price,
    this.damaged = false,
  });
  final int drinkId;
  final int qty;
  final int price;
  final bool damaged; // boisson rendue abîmée : elle ne retourne pas en stock
}

class ExchangeService {
  ExchangeService(this.db);
  final AppDatabase db;

  Future<Map<int, int>> _stock(int eid) async {
    final rows = await (db.select(db.stockMovements)
          ..where((m) => m.establishmentId.equals(eid)))
        .get();
    final map = <int, int>{};
    for (final m in rows) {
      map[m.drinkId] = (map[m.drinkId] ?? 0) + m.quantity;
    }
    return map;
  }

  /// Un échange est enregistré comme UNE vente : les boissons rendues sont des
  /// lignes négatives. Le stock, la caisse, les journaux et les bénéfices
  /// restent donc justes. mode : cash ou credit (crédit seulement si le client paie).
  Future<String?> record({
    required int eid,
    required int userId,
    required List<ExchangeLine> returned,
    required List<ExchangeLine> taken,
    required String mode,
    int? customerId,
    DateTime? at,
  }) async {
    if (returned.isEmpty || taken.isEmpty) {
      return 'Un échange comporte au moins une boisson rendue et une boisson prise.';
    }
    final day = await SalesService(db).openDay(eid);
    if (day == null) {
      return 'Démarre d’abord la journée de travail (écran Accueil).';
    }
    final when = at ?? DateTime.now();
    if (at != null) {
      if (at.isAfter(DateTime.now().add(const Duration(minutes: 2)))) {
        return 'La date et l’heure ne peuvent pas être dans le futur.';
      }
      if (at.isBefore(day.openedAt)) {
        return 'La date doit être dans la journée en cours (après son démarrage).';
      }
    }

    final drinks = {
      for (final d in await (db.select(db.drinks)
            ..where((d) => d.establishmentId.equals(eid)))
          .get())
        d.id: d
    };
    int sum(List<ExchangeLine> l) =>
        l.fold<int>(0, (a, x) => a + x.qty * x.price);
    final diff = sum(taken) - sum(returned);

    // Seul un client qui paie peut être mis à crédit
    var payMode = 'cash';
    int? cust;
    if (diff > 0 && mode == 'credit') {
      if (customerId == null) return 'Choisis un client pour le crédit.';
      payMode = 'credit';
      cust = customerId;
    }

    // Stock : ce qui est pris + ce qui revient en rayon
    final stock = await _stock(eid);
    final back = <int, int>{};
    for (final r in returned) {
      if (!r.damaged) back[r.drinkId] = (back[r.drinkId] ?? 0) + r.qty;
    }
    final want = <int, int>{};
    for (final t in taken) {
      want[t.drinkId] = (want[t.drinkId] ?? 0) + t.qty;
    }
    for (final e in want.entries) {
      final have = (stock[e.key] ?? 0) + (back[e.key] ?? 0);
      if (e.value > have) {
        return 'Stock insuffisant : ${drinks[e.key]?.name ?? '?'} (reste $have, demandé ${e.value}).';
      }
    }

    var newId = 0;
    // On coupe le journal automatique : une seule ligne détaillée sera écrite
    await db.customStatement('UPDATE app_session SET enabled = 0 WHERE id = 1');
    try {
      await db.transaction(() async {
        newId = await db.into(db.sales).insert(SalesCompanion.insert(
              establishmentId: eid,
              userId: userId,
              total: diff,
              workDayId: Value(day.id),
              paymentMode: Value(payMode),
              customerId: Value(cust),
              createdAt: Value(when),
            ));
        for (final l in returned) {
          final cost = drinks[l.drinkId]?.purchasePrice ?? 0;
          await db.into(db.saleItems).insert(SaleItemsCompanion.insert(
                saleId: newId,
                drinkId: Value(l.drinkId),
                quantity: -l.qty,
                unitPrice: l.price,
              ));
          await db.into(db.stockMovements).insert(
                StockMovementsCompanion.insert(
                  establishmentId: eid,
                  drinkId: l.drinkId,
                  type: 'sale',
                  quantity: l.qty,
                  unitCost: Value(cost),
                  note: Value('Vente #$newId'),
                  userId: Value(userId),
                  createdAt: Value(when),
                ),
              );
          if (l.damaged) {
            // Elle ne revient pas en rayon : on la compte comme perte
            await db.into(db.stockMovements).insert(
                  StockMovementsCompanion.insert(
                    establishmentId: eid,
                    drinkId: l.drinkId,
                    type: 'loss',
                    quantity: -l.qty,
                    unitCost: Value(cost),
                    note: Value('Échange #$newId (perdu)'),
                    userId: Value(userId),
                    createdAt: Value(when),
                  ),
                );
          }
        }
        for (final l in taken) {
          await db.into(db.saleItems).insert(SaleItemsCompanion.insert(
                saleId: newId,
                drinkId: Value(l.drinkId),
                quantity: l.qty,
                unitPrice: l.price,
              ));
          await db.into(db.stockMovements).insert(
                StockMovementsCompanion.insert(
                  establishmentId: eid,
                  drinkId: l.drinkId,
                  type: 'sale',
                  quantity: -l.qty,
                  unitCost: Value(drinks[l.drinkId]?.purchasePrice ?? 0),
                  note: Value('Vente #$newId'),
                  userId: Value(userId),
                  createdAt: Value(when),
                ),
              );
        }
      });
    } finally {
      await db.customStatement('UPDATE app_session SET enabled = 1 WHERE id = 1');
    }

    String name(ExchangeLine l) => drinks[l.drinkId]?.name ?? '?';
    final rendu = returned
        .map((l) => '${name(l)} ×${l.qty}${l.damaged ? ' (perdue)' : ''}')
        .join(', ');
    final pris = taken.map((l) => '${name(l)} ×${l.qty}').join(', ');
    final String argent;
    if (diff > 0) {
      argent =
          'le client paie ${fcfa(diff)} (${payMode == 'credit' ? 'crédit' : 'espèces'})';
    } else if (diff < 0) {
      argent = 'rendu au client : ${fcfa(-diff)}';
    } else {
      argent = 'sans écart d’argent';
    }
    await AuditService(db).logCurrent('Échange', 'Vente',
        'Échange n°$newId : rendu $rendu ; pris $pris — $argent');
    return null;
  }
}