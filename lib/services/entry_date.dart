import 'package:drift/drift.dart';
import '../database/app_database.dart';

class EntryDate {
  /// Les dates dans le futur sont refusées (2 minutes de marge)
  static String? futureError(DateTime when) =>
      when.isAfter(DateTime.now().add(const Duration(minutes: 2)))
          ? 'La date et l’heure ne peuvent pas être dans le futur.'
          : null;

  /// Une date qui tombe dans une journée déjà clôturée est refusée (verrouillée)
  static Future<String?> closedDayError(
      AppDatabase db, int eid, DateTime when) async {
    final closed = await (db.select(db.workDays)
          ..where((d) =>
              d.establishmentId.equals(eid) &
              d.closedAt.isNotNull() &
              d.openedAt.isSmallerOrEqualValue(when) &
              d.closedAt.isBiggerOrEqualValue(when)))
        .get();
    return closed.isEmpty
        ? null
        : 'Cette date est dans une journée déjà clôturée (verrouillée).';
  }
}