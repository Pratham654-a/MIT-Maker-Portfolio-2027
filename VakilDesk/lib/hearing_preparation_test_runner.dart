import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';
import 'hearing_preparation_service.dart';
import 'judicial_twin_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  String result;

  try {
    await runHearingPreparationTests();
    result = 'All hearing preparation integration tests passed';
  } catch (error, stack) {
    debugPrint('TEST FAILED: $error');
    debugPrintStack(stackTrace: stack);
    result = 'Integration test failed. Check terminal.';
  }

  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(body: Center(child: Text(result))),
    ),
  );
}

void check(bool condition, String message) {
  if (!condition) {
    throw StateError('FAILED: $message');
  }

  debugPrint('PASS: $message');
}

Future<void> runHearingPreparationTests() async {
  final helper = DatabaseHelper.instance;
  final db = await helper.database;
  final service = HearingPreparationService.instance;
  final twinService = JudicialTwinService.instance;

  const caseId = 2;

  debugPrint('===== HEARING PREPARATION TESTS =====');

  final cases = await db.query('cases', where: 'id = ?', whereArgs: [caseId]);

  check(
    cases.length == 1 &&
        cases.first['caseNumber'] == '104/2026' &&
        cases.first['clientName'] == 'Test Client B',
    '01 - Correct synthetic test case identified',
  );

  final beforeState = jsonEncode(await twinService.buildCaseState(caseId));

  final beforeSnapshot = jsonEncode(
    await twinService.getLatestSnapshot(caseId),
  );

  final beforeTimeline = jsonEncode(await twinService.getCaseTimeline(caseId));

  final beforeSources = jsonEncode(
    await twinService.getCaseDataSources(caseId),
  );

  final brief = await service.buildHearingBrief(
    caseId,
    referenceDate: DateTime(2026, 12, 9),
  );

  final caseInfo = brief['caseInformation'] as Map;
  final hearingInfo = brief['hearingInformation'] as Map;
  final tasks = brief['taskAnalysis'] as Map;
  final documents = brief['documentAnalysis'] as Map;
  final history = brief['judicialHistory'] as Map;
  final conflicts = brief['conflictAnalysis'] as Map;
  final warnings = brief['warnings'] as List;
  final checklist = brief['preparationChecklist'] as List;

  check(brief['caseId'] == caseId, '02 - Correct case ID');

  check(
    caseInfo['clientName'] == 'Test Client B',
    '03 - Correct client information',
  );

  check(
    hearingInfo['nextHearingDate'] == '28/12/2026',
    '04 - Correct hearing date',
  );

  check(brief['daysUntilHearing'] == 19, '05 - Hearing countdown accuracy');

  check(tasks['totalTasks'] == 3, '06 - Total task count');

  check(tasks['pendingCount'] == 2, '07 - Pending task count');

  check(tasks['urgentCount'] == 1, '08 - Urgent task count');

  check(tasks['overdueCount'] == 0, '09 - Overdue task count');

  check(tasks['dueBeforeHearingCount'] == 2, '10 - Tasks due before hearing');
  check(tasks['missingDeadlineCount'] == 0, '11 - Valid task deadlines');

  check(documents['totalDocuments'] == 2, '12 - Document count');

  check(
    documents['requiresManualReview'] == true,
    '13 - Document review required',
  );

  check((history['totalEvents'] as int) > 0, '14 - Judicial history available');

  check(
    history['latestSnapshotVersion'] != null,
    '15 - Snapshot information available',
  );

  check(
    (history['totalDataSources'] as int) > 0,
    '16 - Data provenance available',
  );

  check(
    conflicts['officiallyVerified'] == false,
    '17 - No false official verification',
  );

  check(conflicts['requiresHumanReview'] == true, '18 - Human review required');

  check(
    warnings.any((item) => item.toString().contains('not officially verified')),
    '19 - Official verification warning',
  );

  check(
    checklist.contains('Confirm the hearing date with the court.'),
    '20 - Court confirmation checklist',
  );

  final hearingDay = await service.buildHearingBrief(
    caseId,
    referenceDate: DateTime(2026, 12, 28),
  );

  check(hearingDay['daysUntilHearing'] == 0, '21 - Hearing day countdown');

  final pastHearing = await service.buildHearingBrief(
    caseId,
    referenceDate: DateTime(2026, 12, 29),
  );

  check(pastHearing['daysUntilHearing'] == -1, '22 - Past hearing countdown');

  check(
    (pastHearing['warnings'] as List).any(
      (item) => item.toString().contains('hearing date has passed'),
    ),
    '23 - Past hearing warning',
  );

  final overdueBrief = await service.buildHearingBrief(
    caseId,
    referenceDate: DateTime(2026, 12, 23),
  );

  check(
    overdueBrief['taskAnalysis']['overdueCount'] == 2,
    '24 - Overdue task detection',
  );

  check(
    overdueBrief['taskAnalysis']['urgentCount'] == 2,
    '25 - Overdue tasks treated as urgent',
  );

  check(
    jsonEncode(await twinService.buildCaseState(caseId)) == beforeState,
    '26 - Case state unchanged',
  );

  check(
    jsonEncode(await twinService.getLatestSnapshot(caseId)) == beforeSnapshot,
    '27 - Snapshot unchanged',
  );

  check(
    jsonEncode(await twinService.getCaseTimeline(caseId)) == beforeTimeline,
    '28 - Judicial timeline unchanged',
  );

  check(
    jsonEncode(await twinService.getCaseDataSources(caseId)) == beforeSources,
    '29 - Data provenance unchanged',
  );

  final integrity = await db.rawQuery('PRAGMA integrity_check');

  check(
    integrity.first.values.first == 'ok',
    '30 - Database integrity verified',
  );

  final foreignKeys = await db.rawQuery('PRAGMA foreign_key_check');

  check(foreignKeys.isEmpty, '31 - No foreign key violations');

  debugPrint('===== HEARING CONFLICT TESTS =====');

  final twins = await db.query(
    'judicial_twins',
    where: 'caseId = ?',
    whereArgs: [caseId],
  );

  if (twins.length != 1) {
    throw StateError('Expected one existing synthetic twin');
  }

  final twinId = twins.single['id'];

  final testReference =
      'SYNTHETIC-CONFLICT-${DateTime.now().microsecondsSinceEpoch}';

  int? syntheticSourceId;

  try {
    syntheticSourceId = await twinService.registerDataSource(
      caseId: caseId,
      sourceType: 'SyntheticTest',
      sourceName: 'Synthetic Hearing Conflict Test',
      fieldName: 'nextHearingDate',
      fieldValue: '30/12/2026',
      sourceReference: testReference,
    );

    check(syntheticSourceId > 0, '32 - Synthetic conflict source registered');

    final conflictBrief = await service.buildHearingBrief(
      caseId,
      referenceDate: DateTime(2026, 12, 9),
    );

    final analysis = conflictBrief['conflictAnalysis'] as Map;
    final conflictWarnings = conflictBrief['warnings'] as List;
    final conflictChecklist = conflictBrief['preparationChecklist'] as List;

    check(
      analysis['hasHearingConflict'] == true &&
          analysis['hearingConflictCount'] == 1,
      '33 - Hearing conflict detected',
    );

    final hearingConflict =
        (analysis['hearingConflicts'] as List).single as Map;

    final values = hearingConflict['conflictingValues'] as List;

    check(
      values.contains('28/12/2026') && values.contains('30/12/2026'),
      '34 - Both conflicting dates identified',
    );

    check(
      conflictWarnings.any(
        (item) => item.toString().contains(
          'IMPORTANT: Conflicting hearing dates detected',
        ),
      ),
      '35 - Important conflict warning generated',
    );

    check(
      conflictChecklist.contains('Confirm the hearing date with the court.') &&
          conflictChecklist.any(
            (item) =>
                item.toString().contains('Resolve hearing date conflicts'),
          ),
      '36 - Court confirmation and conflict review required',
    );

    check(
      analysis['requiresHumanReview'] == true,
      '37 - Human review required',
    );

    check(
      analysis['officiallyVerified'] == false &&
          (analysis['hearingSources'] as List).any(
            (source) =>
                source['id'] == syntheticSourceId &&
                source['verificationStatus'] == 'Unverified',
          ),
      '38 - No false official verification',
    );

    check(
      conflictBrief['hearingInformation']['nextHearingDate'] == '28/12/2026' &&
          jsonEncode(await twinService.buildCaseState(caseId)) == beforeState,
      '39 - Existing hearing date and case state preserved',
    );

    check(
      jsonEncode(await twinService.getLatestSnapshot(caseId)) == beforeSnapshot,
      '40 - Judicial snapshot unchanged',
    );

    check(
      jsonEncode(await twinService.getCaseTimeline(caseId)) == beforeTimeline,
      '41 - Judicial timeline unchanged',
    );
  } finally {
    if (syntheticSourceId != null) {
      final removed = await db.delete(
        'judicial_data_sources',
        where: '''
        id = ? AND
        twinId = ? AND
        sourceType = ? AND
        sourceReference = ?
      ''',
        whereArgs: [syntheticSourceId, twinId, 'SyntheticTest', testReference],
      );

      if (removed != 1) {
        throw StateError('Synthetic source cleanup failed');
      }
    }
  }

  check(
    jsonEncode(await twinService.getCaseDataSources(caseId)) == beforeSources,
    '42 - Synthetic source removed and original sources preserved',
  );

  final finalIntegrity = await db.rawQuery('PRAGMA integrity_check');

  check(
    finalIntegrity.first.values.first == 'ok',
    '43 - Database integrity preserved',
  );

  final finalForeignKeys = await db.rawQuery('PRAGMA foreign_key_check');

  check(finalForeignKeys.isEmpty, '44 - No foreign key violations');

  debugPrint('===== ALL 44 INTEGRATION CHECKS PASSED =====');
}
