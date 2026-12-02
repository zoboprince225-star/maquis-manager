import 'package:drift/drift.dart';
import '../database/app_database.dart';

class CreditRow {
  CreditRow(this.customer, this.granted, this.paid, this.owed, this.lastCredit);
  final Customer customer;
  final int granted; // crédits accordés sur la période
  final int paid; // paiements reçus sur la période
  final int owed; // reste dû actuel (toutes dates)
  final DateTime? lastCredit;
  bool get settled => owed <= 0;
}

class CreditOp {
  CreditOp(this.at, this.customerId, this.customer, this.kind, this.detail,
      this.amount, this.user);
  final DateTime at;
  final int customerId;
  final String customer;
  final String kind; // Crédit ou Paiement
  final String detail;
  final int amount;
  final String user;
}

class CreditReport {
  CreditReport(this.rows, this.ops);
  final List<CreditRow> rows;
  final List<CreditOp> ops;
}

class CreditService {
  CreditService(this.db);
  final AppDatabase db;

  /// from / to nuls = toute la période. Période : de from (inclus) à to (exclu)
  Future<CreditReport> load(int eid, DateTime? from, DateTime? to) async {
    bool inRange(DateTime d) =>
        (from == null || !d.isBefore(from)) && (to == null || d.isBefore(to));

    final customers = await (db.select(db.customers)
          ..where((c) => c.establishmentId.equals(eid))
          ..orderBy([(c) => OrderingTerm.asc(c.name)]))
        .get();
    final sales = await (db.select(db.sales)
          ..where((s) =>
              s.establishmentId.equals(eid) & s.paymentMode.equals('credit')))
        .get();
    final pays = await (db.select(db.creditPayments)
          ..where((p) => p.establishmentId.equals(eid)))
        .get();
    final users = {
      for (final u in await (db.select(db.users)
            ..where((u) => u.establishmentId.equals(eid)))
          .get())
        u.id: u.name
    };
    final names = {for (final c in customers) c.id: c.name};
    final drinks = {
      for (final d in await (db.select(db.drinks)
            ..where((d) => d.establishmentId.equals(eid)))
          .get())
        d.id: d.name
    };
    final kits = {
      for (final k in await (db.select(db.kits)
            ..where((k) => k.establishmentId.equals(eid)))
          .get())
        k.id: k.name
    };
    final itemRows = await (db.select(db.saleItems).join([
      innerJoin(db.sales, db.sales.id.equalsExp(db.saleItems.saleId)),
    ])
          ..where(db.sales.establishmentId.equals(eid) &
              db.sales.paymentMode.equals('credit')))
        .get();
    final itemsBySale = <int, List<String>>{};
    for (final r in itemRows) {
      final i = r.readTable(db.saleItems);
      final n = (i.drinkId != null ? drinks[i.drinkId] : kits[i.kitId]) ?? '?';
      (itemsBySale[i.saleId] ??= []).add('$n ×${i.quantity}');
    }

    final salesAll = <int, int>{};
    final paysAll = <int, int>{};
    final granted = <int, int>{};
    final paid = <int, int>{};
    final last = <int, DateTime>{};
    final ops = <CreditOp>[];

    for (final s in sales) {
      final c = s.customerId;
      if (c == null) continue;
      salesAll[c] = (salesAll[c] ?? 0) + s.total;
      final l = last[c];
      if (l == null || s.createdAt.isAfter(l)) last[c] = s.createdAt;
      if (inRange(s.createdAt)) {
        granted[c] = (granted[c] ?? 0) + s.total;
        ops.add(CreditOp(
            s.createdAt,
            c,
            names[c] ?? '?',
            'Crédit',
            'N°${s.id} — ${(itemsBySale[s.id] ?? []).join(', ')}',
            s.total,
            users[s.userId] ?? '?'));
      }
    }
    for (final p in pays) {
      paysAll[p.customerId] = (paysAll[p.customerId] ?? 0) + p.amount;
      if (inRange(p.createdAt)) {
        paid[p.customerId] = (paid[p.customerId] ?? 0) + p.amount;
        ops.add(CreditOp(p.createdAt, p.customerId, names[p.customerId] ?? '?',
            'Paiement', '', p.amount, users[p.userId] ?? ''));
      }
    }

    final rows = <CreditRow>[];
    for (final c in customers) {
      final g = granted[c.id] ?? 0;
      final pd = paid[c.id] ?? 0;
      final owed = (salesAll[c.id] ?? 0) - (paysAll[c.id] ?? 0);
      final active = (from == null && to == null) || g > 0 || pd > 0;
      if (active) rows.add(CreditRow(c, g, pd, owed, last[c.id]));
    }
    ops.sort((a, b) => a.at.compareTo(b.at));
    return CreditReport(rows, ops);
  }
}
