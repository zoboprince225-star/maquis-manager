import 'package:drift/drift.dart';
import '../database/app_database.dart';
import 'sales_service.dart';

class HistoryData {
  HistoryData(this.sales, this.expenses, this.userList, this.customers);
  final List<SaleRow> sales;
  final List<Expense> expenses;
  final List<User> userList;
  final Map<int, String> customers;

  Map<int, String> get users => {for (final u in userList) u.id: u.name};
}

class HistoryService {
  HistoryService(this.db);
  final AppDatabase db;

  /// Période : de `from` (inclus) à `to` (exclu)
  Future<HistoryData> load(int eid, DateTime from, DateTime to,
      {int? userId}) async {
    final allSales = await SalesService(db).salesSince(eid, from);
    final sales = allSales
        .where((r) =>
            r.sale.createdAt.isBefore(to) &&
            (userId == null || r.sale.userId == userId))
        .toList();

    final expenses = await (db.select(db.expenses)
          ..where((e) {
            Expression<bool> p = e.establishmentId.equals(eid) &
                e.createdAt.isBiggerOrEqualValue(from) &
                e.createdAt.isSmallerThanValue(to);
            if (userId != null) p = p & e.userId.equals(userId);
            return p;
          })
          ..orderBy([(e) => OrderingTerm.desc(e.createdAt)]))
        .get();

    final users = await (db.select(db.users)
          ..where((u) => u.establishmentId.equals(eid)))
        .get();
    final customers = {
      for (final c in await (db.select(db.customers)
            ..where((c) => c.establishmentId.equals(eid)))
          .get())
        c.id: c.name
    };
    return HistoryData(sales, expenses, users, customers);
  }
}
