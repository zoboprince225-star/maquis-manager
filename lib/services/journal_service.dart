import 'package:drift/drift.dart';
import '../database/app_database.dart';

class JournalEntry {
  JournalEntry({
    required this.at,
    required this.kind,
    required this.label,
    required this.detail,
    required this.user,
    required this.amount,
    required this.effect,
    required this.balance,
  });
  final DateTime at;
  final String kind; // sale_cash, sale_credit, payment, exp_cash, exp_off
  final String label;
  final String detail;
  final String user;
  final int amount; // montant de l'opération
  final int effect; // effet sur la caisse (+, − ou 0)
  final int balance; // solde de caisse après l'opération
}

class JournalData {
  JournalData({
    required this.initial,
    required this.entries,
    required this.salesCash,
    required this.salesCredit,
    required this.payments,
    required this.expCash,
    required this.expOff,
  });
  final int initial;
  final List<JournalEntry> entries;
  final int salesCash;
  final int salesCredit;
  final int payments;
  final int expCash;
  final int expOff;

  int get inflow => salesCash + payments;
  int get outflow => expCash;
  int get finalBalance => initial + inflow - outflow;
}

class _Raw {
  _Raw(this.at, this.kind, this.label, this.detail, this.user, this.amount,
      this.effect);
  final DateTime at;
  final String kind;
  final String label;
  final String detail;
  final String user;
  final int amount;
  final int effect;
}

class JournalService {
  JournalService(this.db);
  final AppDatabase db;

  /// Effet net sur la caisse entre a (inclus) et b (exclu)
  Future<int> _net(int eid, DateTime a, DateTime b) async {
    if (!b.isAfter(a)) return 0;
    final sales = await (db.select(db.sales)
          ..where((s) =>
              s.establishmentId.equals(eid) &
              s.createdAt.isBiggerOrEqualValue(a) &
              s.createdAt.isSmallerThanValue(b)))
        .get();
    final pays = await (db.select(db.creditPayments)
          ..where((p) =>
              p.establishmentId.equals(eid) &
              p.createdAt.isBiggerOrEqualValue(a) &
              p.createdAt.isSmallerThanValue(b)))
        .get();
    final exps = await (db.select(db.expenses)
          ..where((e) =>
              e.establishmentId.equals(eid) &
              e.createdAt.isBiggerOrEqualValue(a) &
              e.createdAt.isSmallerThanValue(b)))
        .get();
    var n = 0;
    for (final s in sales) {
      if (s.paymentMode != 'credit') n += s.total;
    }
    for (final p in pays) {
      n += p.amount;
    }
    for (final e in exps) {
      if (e.fromCash) n -= e.amount;
    }
    return n;
  }

  Future<int> _initial(int eid, DateTime from, DateTime to) async {
    final days = await (db.select(db.workDays)
          ..where((d) => d.establishmentId.equals(eid))
          ..orderBy([(d) => OrderingTerm.asc(d.openedAt)]))
        .get();
    // 1) une journée est déjà ouverte au début de la période (service de nuit)
    WorkDay? covering;
    for (final d in days) {
      if (!d.openedAt.isAfter(from) &&
          (d.closedAt == null || d.closedAt!.isAfter(from))) {
        covering = d;
      }
    }
    if (covering != null) {
      return covering.openingCash + await _net(eid, covering.openedAt, from);
    }
    // 2) première journée ouverte pendant la période : son fond de caisse
    for (final d in days) {
      if (!d.openedAt.isBefore(from) && d.openedAt.isBefore(to)) {
        return d.openingCash;
      }
    }
    // 3) sinon, l'état de la dernière journée avant la période
    WorkDay? prev;
    for (final d in days) {
      if (!d.openedAt.isAfter(from)) prev = d;
    }
    if (prev != null) {
      return prev.openingCash + await _net(eid, prev.openedAt, from);
    }
    return 0;
  }

  /// Période : de `from` (inclus) à `to` (exclu)
  Future<JournalData> load(int eid, DateTime from, DateTime to) async {
    final initial = await _initial(eid, from, to);

    final users = {
      for (final u in await (db.select(db.users)
            ..where((u) => u.establishmentId.equals(eid)))
          .get())
        u.id: u.name
    };
    final customers = {
      for (final c in await (db.select(db.customers)
            ..where((c) => c.establishmentId.equals(eid)))
          .get())
        c.id: c.name
    };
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

    final sales = await (db.select(db.sales)
          ..where((s) =>
              s.establishmentId.equals(eid) &
              s.createdAt.isBiggerOrEqualValue(from) &
              s.createdAt.isSmallerThanValue(to)))
        .get();
    final itemRows = await (db.select(db.saleItems).join([
      innerJoin(db.sales, db.sales.id.equalsExp(db.saleItems.saleId)),
    ])
          ..where(db.sales.establishmentId.equals(eid) &
              db.sales.createdAt.isBiggerOrEqualValue(from) &
              db.sales.createdAt.isSmallerThanValue(to)))
        .get();
    final itemsBySale = <int, List<String>>{};
    for (final r in itemRows) {
      final i = r.readTable(db.saleItems);
      final n = (i.drinkId != null ? drinks[i.drinkId] : kits[i.kitId]) ?? '?';
      (itemsBySale[i.saleId] ??= []).add('$n ×${i.quantity}');
    }
    final pays = await (db.select(db.creditPayments)
          ..where((p) =>
              p.establishmentId.equals(eid) &
              p.createdAt.isBiggerOrEqualValue(from) &
              p.createdAt.isSmallerThanValue(to)))
        .get();
    final exps = await (db.select(db.expenses)
          ..where((e) =>
              e.establishmentId.equals(eid) &
              e.createdAt.isBiggerOrEqualValue(from) &
              e.createdAt.isSmallerThanValue(to)))
        .get();

    var salesCash = 0;
    var salesCredit = 0;
    var payments = 0;
    var expCash = 0;
    var expOff = 0;
    final raw = <_Raw>[];

    for (final s in sales) {
      final items = (itemsBySale[s.id] ?? []).join(', ');
      final who = users[s.userId] ?? '?';
      if (s.paymentMode == 'credit') {
        salesCredit += s.total;
        final c = customers[s.customerId];
        raw.add(_Raw(s.createdAt, 'sale_credit', 'Vente à crédit',
            'N°${s.id}${c == null ? '' : ' · $c'} — $items', who, s.total, 0));
      } else {
        salesCash += s.total;
        raw.add(_Raw(s.createdAt, 'sale_cash', 'Vente espèces',
            'N°${s.id} — $items', who, s.total, s.total));
      }
    }
    for (final p in pays) {
      payments += p.amount;
      raw.add(_Raw(p.createdAt, 'payment', 'Crédit encaissé',
          customers[p.customerId] ?? '?', users[p.userId] ?? '?', p.amount,
          p.amount));
    }
    for (final e in exps) {
      final who = users[e.userId] ?? '?';
      if (e.fromCash) {
        expCash += e.amount;
        raw.add(_Raw(e.createdAt, 'exp_cash', 'Dépense (caisse)', e.label, who,
            e.amount, -e.amount));
      } else {
        expOff += e.amount;
        raw.add(_Raw(e.createdAt, 'exp_off', 'Dépense (hors caisse)', e.label,
            who, e.amount, 0));
      }
    }
    raw.sort((a, b) => a.at.compareTo(b.at));

    var running = initial;
    final entries = <JournalEntry>[];
    for (final r in raw) {
      running += r.effect;
      entries.add(JournalEntry(
        at: r.at,
        kind: r.kind,
        label: r.label,
        detail: r.detail,
        user: r.user,
        amount: r.amount,
        effect: r.effect,
        balance: running,
      ));
    }
    return JournalData(
      initial: initial,
      entries: entries,
      salesCash: salesCash,
      salesCredit: salesCredit,
      payments: payments,
      expCash: expCash,
      expOff: expOff,
    );
  }
}
