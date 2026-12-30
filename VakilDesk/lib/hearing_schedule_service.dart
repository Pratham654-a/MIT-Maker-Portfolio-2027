import 'package:sqflite/sqflite.dart';

import 'hearing_preparation_service.dart';

typedef HearingRows = List<Map<String, dynamic>>;

class HearingScheduleService {
  // Read both sources in one snapshot so an import cannot appear half complete.
  static Future<({HearingRows cases, HearingRows diary})> read(
    Database db, {
    int? clientId,
  }) => db.transaction(
    (txn) async => (
      cases: await txn.query(
        'cases',
        where: clientId == null ? null : 'clientId = ?',
        whereArgs: clientId == null ? null : [clientId],
        orderBy: 'id DESC',
      ),
      diary: await txn.query(
        'diary_entries',
        columns: ['id', 'caseId', 'hearingDate'],
        where: clientId == null ? 'hearingDate IS NOT NULL' : 'hearingDate IS NOT NULL AND caseId IN (SELECT id FROM cases WHERE clientId = ?)',
        whereArgs: clientId == null ? null : [clientId],
        orderBy: 'id ASC',
      ),
    ),
    exclusive: false,
  );

  static Future<HearingRows> clientCalendar(
    Database db,
    int clientId,
    DateTime now,
  ) async {
    final data = await read(db, clientId: clientId);
    final today = DateTime(now.year, now.month, now.day);
    final parse = HearingPreparationService.instance.parseDate;
    final events = build(
      cases: data.cases,
      diary: data.diary,
      referenceDate: today,
    );
    final dated = <({DateTime date, Map<String, dynamic> row})>[];
    for (final row in events) {
      final date = parse(row['hearingDate']);
      if (date != null && !date.isBefore(today)) {
        dated.add((date: date, row: row));
      }
    }
    dated.sort((a, b) => a.date.compareTo(b.date));
    return [for (final event in dated) event.row];
  }

  static HearingRows build({
    required HearingRows cases,
    required HearingRows diary,
    required DateTime referenceDate,
  }) {
    final service = HearingPreparationService.instance;
    final byId = {for (final item in cases) item['id']: item};
    final seen = <(Object?, DateTime)>{};
    final hearings = <Map<String, dynamic>>[];

    void add(Map<String, dynamic> item, [Map<String, dynamic>? entry]) {
      if (item['status']?.toString().trim().toLowerCase() == 'disposed') return;
      final row = entry == null
          ? item
          : <String, dynamic>{
              ...item,
              'hearingDate': entry['hearingDate'],
              'diaryEntryId': entry['id'],
              'canonicalCase': item,
            };
      final date = service.parseDate(row['hearingDate']);
      // Keep undated canonical records visible for manual review.
      if (date == null && entry != null) return;
      if (!service.shouldIncludeInSchedule(row, referenceDate: referenceDate)) {
        return;
      }
      if (date == null || seen.add((item['id'], date))) hearings.add(row);
    }

    // A canonical date takes precedence over a matching diary entry.
    for (final item in cases) {
      add(item);
    }
    for (final entry in diary) {
      final item = byId[entry['caseId']];
      if (item != null) add(item, entry);
    }
    return hearings;
  }
}
