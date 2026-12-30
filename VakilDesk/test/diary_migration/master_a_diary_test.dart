import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vakildesk/diary_migration/diary_extractor.dart';
import 'package:vakildesk/diary_migration/diary_models.dart';
import 'package:vakildesk/diary_migration/diary_import_service.dart';
import 'package:vakildesk/diary_migration/diary_duplicate_detector.dart';
import 'package:vakildesk/diary_migration/diary_migration_screen.dart';

import 'test_database.dart';

void main() {
  const parser = DiaryExtractor();
  setUpAll(initializeDiaryTestDatabase);
  test('Hindi and Marathi labels retain opponent, distinguish parties and parse dotted dates', () {
    final draft = parser.extract(
      'मामला संख्या: १०४/२०२६\nCase type: RCS\nप्रतिवादी: नमूना\nन्यायालय: नागपूर\nपुढील तारीख: ११.१२.२०२७\nHearing purpose: Reply\nCase stage: Evidence\nफीस: ५००',
    );
    expect(draft.caseNumber, '104');
    expect(draft.caseType, 'RCS');
    expect(draft.clientName, isEmpty);
    expect(draft.opponent, 'नमूना');
    expect(draft.purpose, 'Reply');
    expect(draft.stage, 'Evidence');
    expect(draft.feeReference, '500');
    expect(draft.hearingDate, DateTime(2027, 12, 11));
  });
  test('Incomplete numbers, conflicting years, multiple courts and competing dates require review', () {
    final draft = parser.extract(
      'Case: 104/\nCourt: East\nCourt: West\nNext date: 31.02.2027',
    );
    expect(draft.caseNumber, isEmpty);
    expect(draft.courtName, isEmpty);
    expect(draft.hearingDate, isNull);
    expect(parser.extract('Case: WP 23/2024\nYear: 2025').caseYear, isNull);
    expect(
      parser
          .extract('Hearing: 12-09-2026\nNext date: 13.09.2026')
          .evidence[DiaryField.hearingDate]
          ?.certainty,
      ExtractionCertainty.ambiguous,
    );
    expect(
      parser.extract('Case No: ५/२०२६\nCNR: mhct010000012024').cnrNumber,
      'MHCT010000012024',
    );
  });
  test(
    'Legacy combined numbers and regional digits trigger a warning only',
    () {
      final matches = const DiaryDuplicateDetector().findMatches(
        parser.extract('Case: RCS 104/2026'),
        const [
          DiaryCaseRecord(
            id: 4,
            caseNumber: 'RCS/१०४/२०२६',
            courtName: 'Other',
            clientName: 'Fixture',
          ),
        ],
      );
      expect(matches.single.kind, DuplicateKind.possible);
    },
  );
  test('Notes keep explicit references without payments. Reopen prevents replay and rolls back duplicate batches', () async {
    final dir = await Directory.systemTemp.createTemp(
      'synthetic_master_diary_',
    );
    var db = await openSyntheticDatabase(dir);
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final service = DiaryImportService(databaseProvider: () async => db);
    ApprovedDiaryEntry item(int index) => ApprovedDiaryEntry(
      draft: parser.extract(
        'Case: RCS 104/2026\nClient: Synthetic\nCourt: Test\nNext date: 13.11.2027\nOpponent: Fiction\nFee: 400',
      ),
      sourceFingerprint: 'a' * 64,
      entryIndex: index,
      createClient: true,
    );
    await expectLater(
      service.importApproved([item(0), item(1)], approvalConfirmed: true),
      throwsA(isA<DiaryDuplicateImportException>()),
    );
    expect(await db.query('clients'), isEmpty);
    await service.importApproved([item(0)], approvalConfirmed: true);
    await db.close();
    db = await openSyntheticDatabase(dir);
    await expectLater(
      service.importApproved([item(0)], approvalConfirmed: true),
      throwsA(isA<DiaryDuplicateImportException>()),
    );
    final id = (await db.query('cases')).single['id'] as int;
    for (final stale in [
      ApprovedDiaryEntry(
        draft: item(0).draft,
        entryIndex: 0,
        existingCaseId: id,
        sourceFingerprint: 'b' * 64,
        legacyFingerprint: 'a' * 64,
      ),
      ApprovedDiaryEntry(
        draft: item(0).draft,
        entryIndex: 1,
        existingCaseId: id,
        sourceFingerprint: 'b' * 64,
        reviewedCase: DiaryCaseRecord(
          id: id,
          caseNumber: '104',
          courtName: 'Changed target',
          clientName: 'Synthetic',
        ),
      ),
      ApprovedDiaryEntry(
        draft: item(0).draft,
        entryIndex: 1,
        createClient: true,
        confirmNewCaseDespiteDuplicate: true,
        reviewedDuplicateIds: const {},
        sourceFingerprint: 'b' * 64,
      ),
    ]) {
      await expectLater(
        service.importApproved([stale], approvalConfirmed: true),
        throwsA(isA<DiaryDuplicateImportException>()),
      );
    }
    expect((await db.query('diary_entries')).single['notes'], contains('400'));
    expect(await db.query('fees'), isEmpty);
    expect(await db.query('payments'), isEmpty);
    await expectIntegrity(db);
  });
  testWidgets('Review allows add and remove. New text invalidates old fields', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: DiaryMigrationScreen(existingCases: [], existingClients: []),
      ),
    );
    final input = find.byType(TextField).first;
    await tester.enterText(input, 'Case: 104/2026\nHearing: 31.02.2027');
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Extract fields for review'));
    await tester.scrollUntilVisible(
      find.text('Add a manual entry'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Invalid or unclear date'), findsOneWidget);
    await tap(find.text('Add a manual entry'));
    expect(find.byTooltip('Remove entry'), findsNWidgets(2));
    await tap(find.byTooltip('Remove entry').last);
    expect(find.byTooltip('Remove entry'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Recognized text (editable; manual transcription supported)'),
      -400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(input, 'New draft');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove entry'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
