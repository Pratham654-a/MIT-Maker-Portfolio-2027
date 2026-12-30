import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/diary_migration/diary_import_service.dart';
import 'package:vakildesk/diary_migration/diary_models.dart';
import 'package:vakildesk/hearing_schedule_service.dart';
import 'package:vakildesk/practice_analytics_service.dart';

import 'diary_migration/test_database.dart';

void main() {
  final today = DateTime(2026, 12, 12, 16);

  PracticeAnalyticsSnapshot analytics(HearingRows cases, HearingRows diary) =>
      PracticeAnalyticsService.calculate(
        cases: cases,
        diaryHearings: diary,
        clients: const [],
        fees: const [],
        payments: const [],
        tasks: const [],
        startDate: today,
        endDate: today,
        asOf: today,
      );

  test(
    'approved diary hearings count once per case/day without changing the case',
    () async {
      initializeDiaryTestDatabase();
      final dir = await Directory.systemTemp.createTemp('synthetic-hearing-');
      addTearDown(() => dir.delete(recursive: true));
      final db = await openSyntheticDatabase(dir);
      addTearDown(db.close);
      final id = await db.insert('cases', {
        'caseNumber': 'SYN/2026',
        'clientName': 'Synthetic client',
        'courtName': 'Synthetic court',
        'hearingDate': '12/12/2026',
        'status': 'Pending',
      });
      final service = DiaryImportService(databaseProvider: () async => db);
      await service.importApproved([
        for (final (index, day) in [12, 13, 13, 11].indexed)
          ApprovedDiaryEntry(
            draft: DiaryEntryDraft(hearingDate: DateTime(2026, 12, day)),
            sourceFingerprint: 'a' * 64,
            entryIndex: index,
            existingCaseId: id,
          ),
      ], approvalConfirmed: true);

      final data = await HearingScheduleService.read(db);
      final rows = HearingScheduleService.build(
        cases: data.cases,
        diary: data.diary,
        referenceDate: today,
      );
      expect(data.diary, hasLength(4));
      expect(rows.map((r) => r['hearingDate']), [
        '12/12/2026',
        '2026-12-13',
        '2026-12-11',
      ]);
      expect(rows.first['diaryEntryId'], isNull);
      expect(rows[1]['canonicalCase'], equals(data.cases.single));
      expect(data.cases.single['hearingDate'], '12/12/2026');
      final snapshot = analytics(data.cases, data.diary);
      expect(snapshot.totalCases, 1);
      expect(snapshot.upcomingHearings, 2);
    },
  );

  test(
    'count active dates including today, retaining archived safety reminders',
    () {
      final cases = <Map<String, dynamic>>[
        {'id': 1, 'hearingDate': '12/12/2026'},
        {'id': 2, 'hearingDate': null},
        {'id': 3, 'status': ' Disposed '},
        {'id': 4, 'archivedAt': '2026-12-10', 'hearingDate': '11/12/2026'},
      ];
      final diary = <Map<String, dynamic>>[
        for (final id in [1, 2, 3, 4, 99])
          {'caseId': id, 'id': id, 'hearingDate': '2026-12-12'},
        {'caseId': 1, 'id': 11, 'hearingDate': '2026-02-31'},
      ];
      final rows = HearingScheduleService.build(
        cases: cases,
        diary: diary,
        referenceDate: today,
      );
      expect(rows.map((r) => r['id']), [1, 2, 2, 4]);
      expect(analytics(cases, diary).upcomingHearings, 2);
    },
  );
}
