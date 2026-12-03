import 'package:drift/drift.dart';
import '../database/app_database.dart';

class WorkDayService {
  WorkDayService(this.db);
  final AppDatabase db;

  /// Les journées les plus récentes en premier
  Future<List<WorkDay>> recent(int eid, {int limit = 60}) =>
      (db.select(db.workDays)
            ..where((d) => d.establishmentId.equals(eid))
            ..orderBy([(d) => OrderingTerm.desc(d.openedAt)])
            ..limit(limit))
          .get();

  Future<WorkDay?> byId(int id) =>
      (db.select(db.workDays)..where((d) => d.id.equals(id)))
          .getSingleOrNull();
}
