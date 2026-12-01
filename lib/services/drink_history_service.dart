import 'package:drift/drift.dart';
import '../database/app_database.dart';

class DrinkEvent {
  DrinkEvent({
    required this.at,
    required this.seq,
    required this.kind,
    required this.label,
    required this.detail,
    required this.user,
    this.qty = 0,
    this.stockAfter,
    this.cost = 0,
  });
  final DateTime at;
  final int seq;
  final String kind; // supply, initial, sale, loss, adjust, change
  final String label;
  final String detail;
  final String user;
  final int qty;
  final int? stockAfter;
  final int cost;
}

class DrinkHistory {
  DrinkHistory(this.drink, this.stock, this.events);
  final Drink drink;
  final int stock;
  final List<DrinkEvent> events; // du plus ancien au plus récent
}

class DrinkHistoryService {
  DrinkHistoryService(this.db);
  final AppDatabase db;

  Future<DrinkHistory?> load(int eid, int drinkId) async {
    final drink = await (db.select(db.drinks)
          ..where((d) => d.id.equals(drinkId)))
        .getSingleOrNull();
    if (drink == null) return null;
    final users = {
      for (final u in await (db.select(db.users)
            ..where((u) => u.establishmentId.equals(eid)))
          .get())
        u.id: u.name
    };
    final moves = await (db.select(db.stockMovements)
          ..where((m) =>
              m.establishmentId.equals(eid) & m.drinkId.equals(drinkId))
          ..orderBy([
            (m) => OrderingTerm.asc(m.createdAt),
            (m) => OrderingTerm.asc(m.id),
          ]))
        .get();

    var running = 0;
    var seq = 0;
    final events = <DrinkEvent>[];
    for (final m in moves) {
      running += m.quantity;
      final (kind, label) = switch (m.type) {
        'supply' => ('supply', 'Approvisionnement'),
        'sale' => ('sale', 'Vente'),
        'loss' => ('loss', 'Perte'),
        _ => m.note == 'Stock initial'
            ? ('initial', 'Stock initial')
            : ('adjust', 'Ajustement d’inventaire'),
      };
      events.add(DrinkEvent(
        at: m.createdAt,
        seq: seq++,
        kind: kind,
        label: label,
        detail: m.note ?? '',
        user: m.userId == null ? '' : (users[m.userId] ?? '?'),
        qty: m.quantity,
        stockAfter: running,
        cost: m.unitCost,
      ));
    }

    // Modifications (prix, nom, seuil, création, suppression) via le journal d'audit
    final audits = await (db.select(db.auditEntries)
          ..where((a) =>
              a.entity.equals('Boisson') &
              a.detail.like('%${drink.name}%') &
              (a.establishmentId.equals(eid) | a.establishmentId.isNull())))
        .get();
    for (final a in audits) {
      events.add(DrinkEvent(
        at: a.createdAt,
        seq: 1000000 + seq++,
        kind: 'change',
        label: a.action,
        detail: a.detail,
        user: a.userName ??
            (a.userId == null ? 'Système' : (users[a.userId] ?? '?')),
      ));
    }
    events.sort((a, b) {
      final c = a.at.compareTo(b.at);
      return c != 0 ? c : a.seq.compareTo(b.seq);
    });
    return DrinkHistory(drink, running, events);
  }
}
