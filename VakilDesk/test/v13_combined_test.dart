import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:vakildesk/diary_migration/diary_image_service.dart';
import 'package:vakildesk/diary_migration/diary_import_service.dart';
import 'package:vakildesk/diary_migration/diary_models.dart';
import 'package:vakildesk/ecourts/models/judicial_case_record.dart';
import 'package:vakildesk/ecourts/services/judicial_api_client.dart';
import 'package:vakildesk/judicial_sync_service.dart';
import 'package:vakildesk/judicial_twin_service.dart';

import 'diary_migration/test_database.dart';

class _FixtureProvider implements JudicialApiClient {
  int calls = 0;
  String? cnr = 'mhct010000012024';
  DateTime now = DateTime.utc(2026, 12, 10);

  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) async {
    calls++;
    return JudicialCaseRecord(
      externalCaseId: externalCaseId,
      caseNumber: 'SYN-17/2024',
      courtName: 'Synthetic District Court',
      sourceName: 'V13 fixture',
      fetchedAt: now,
      nextHearingDate: DateTime.utc(2026, 12, 12),
      cnrNumber: cnr,
    );
  }
}

ApprovedDiaryEntry entry(int index, {int? existing}) => ApprovedDiaryEntry(
  existingCaseId: existing,
  createClient: existing == null,
  draft: DiaryEntryDraft(
    caseNumber: 'SYN-17/2024',
    caseType: 'CIV',
    caseYear: 2024,
    courtName: 'Synthetic District Court',
    clientName: 'Test client',
    hearingDate: DateTime(2026, 12, 12 + index),
    taskTitle: 'Synthetic reminder',
  ),
  sourceFingerprint: 'c' * 64,
  entryIndex: index,
);

void main() {
  final twin = JudicialTwinService.instance;
  late Directory root;
  late Database db;
  late _FixtureProvider api;
  JudicialSyncService service() => JudicialSyncService(
    database: () async => db,
    provider: 'V13 fixture',
    client: api,
    clock: () => api.now,
  );
  Future<DiaryImportResult> approve(List<ApprovedDiaryEntry> items) =>
      DiaryImportService(databaseProvider: () async => db)
          .importApproved(items, approvalConfirmed: true);
  Future<void> open({int version = 13}) async {
    db = await openSyntheticDatabase(
      root,
      fileName: 'synthetic_v12.db',
      version: version,
    );
    final opened = db;
    addTearDown(() async {
      if (opened.isOpen) await opened.close();
    });
  }

  setUpAll(initializeDiaryTestDatabase);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('v13-combined-');
    addTearDown(() => root.delete(recursive: true));
    api = _FixtureProvider();
  });

  test(
    'fresh V13 import, CNR change and clear agree in both conflict views',
    () async {
      await open();
      expect(await db.getVersion(), 13);
      final id = (await approve([entry(0)])).caseIds.single;
      final sync = service();
      await sync.associate(id, 'fixture-17');
      Future<void> check(bool conflict) async {
        final fields = await twin.detectSourceConflicts(id, executor: db);
        expect(
          fields.map((row) => row['fieldName']),
          conflict ? ['cnrNumber'] : isEmpty,
        );
        expect(
          (await sync.load(id)).conflicts,
          conflict ? ['cnrNumber'] : isEmpty,
        );
      }

      Future<void> change(String? value) async {
        await db.transaction((tx) async {
          await tx.update(
            'cases',
            {'cnrNumber': value},
            where: 'id = ?',
            whereArgs: [id],
          );
          await twin.refreshTwinStateInTransaction(tx, id);
          await twin.captureLocalProvenanceInTransaction(tx, id);
        });
      }

      final first = await sync.refresh(id);
      expect(first.values['cnrNumber'], api.cnr);
      await check(false);
      await change('MHCT010000012024');
      await check(false);
      await change('MHCT010000022024');
      await check(true);
      // Legacy clears may not have generated a provenance row.
      await db.update(
        'cases',
        {'cnrNumber': null},
        where: 'id = ?',
        whereArgs: [id],
      );
      await check(false);
      await change(null);
      await change('  ');
      await check(false);
      final history = await db.query(
        'judicial_data_sources',
        where: "sourceType = 'Local' AND fieldName = 'cnrNumber'",
        orderBy: 'id',
      );
      expect(history.map((r) => r['fieldValue']), [
        'MHCT010000012024',
        'MHCT010000022024',
        null,
      ]);
      await change('MHCT010000022024');
      await check(true);
      api.now = api.now.add(const Duration(days: 2));
      api.cnr = null;
      expect((await sync.refresh(id)).values.containsKey('cnrNumber'), isFalse);
      await check(false);
      expect(api.calls, 2);
      await expectIntegrity(db);
    },
  );

  test('rollback and retry V12 migration retain all prior rows, then import advances a V1 twin', () async {
    await open(version: 12);
    final id = await seedV12Records(db);
    await db.transaction((tx) => twin.refreshTwinStateInTransaction(tx, id));
    final snapshot = (await db.query(
      'judicial_state_snapshots',
      orderBy: 'id DESC',
      limit: 1,
    )).single;
    final state =
        jsonDecode(snapshot['stateData'] as String) as Map<String, dynamic>;
    state['schemaVersion'] = 1;
    state.remove('diaryInformation');
    for (final key in ['caseType', 'caseYear', 'cnrNumber']) {
      state['caseInformation'].remove(key);
    }
    await db.update(
      'judicial_state_snapshots',
      {'stateData': jsonEncode(state)},
      where: 'id = ?',
      whereArgs: [snapshot['id']],
    );
    final before = await snapshotDatabase(db);
    await db.execute('CREATE INDEX idx_diary_entries_case_date ON cases(id)');
    await db.close();
    await expectLater(open(), throwsA(isA<DatabaseException>()));
    await open(version: 12);
    expect(await db.getVersion(), 12);
    expect(await snapshotDatabase(db), before);
    await db.execute('DROP INDEX idx_diary_entries_case_date');
    await db.close();
    await open();
    expect(await db.getVersion(), 13);
    final migrated = await snapshotDatabase(db);
    for (final table in before.keys) {
      expect(
        await db.query(
          table,
          columns: before[table]!.first.keys.toList(),
          orderBy: 'rowid',
        ),
        before[table],
        reason: table,
      );
    }
    expect(
      await db.transaction((tx) => twin.refreshTwinStateInTransaction(tx, id)),
      0,
    );
    await approve([entry(1, existing: id)]);
    final after = await snapshotDatabase(db);
    for (final t in [
      'cases',
      'clients',
      'documents',
      'fees',
      'payments',
      'judicial_api_usage',
      'judicial_api_cache',
      'judicial_api_failures',
      'judicial_api_budgets',
    ]) {
      expect(after[t], migrated[t], reason: t);
    }
    expect(after['tasks']!.first, before['tasks']!.single);
    expect(
      after['judicial_state_snapshots']!.length,
      before['judicial_state_snapshots']!.length + 1,
    );
    final current = jsonDecode(
      after['judicial_state_snapshots']!.last['stateData'] as String,
    );
    expect(current['schemaVersion'], 2);
    expect(current['diaryInformation']['totalEntries'], 1);
    expect(current['financialInformation']['totalOutstanding'], 9000);
    expect(current['financialInformation'], state['financialInformation']);
    expect(
      after['judicial_events']!
          .skip(before['judicial_events']!.length)
          .map((e) => e['eventType']),
      unorderedEquals(['TASKS_UPDATED', 'DIARY_ENTRIES_UPDATED']),
    );
    await expectIntegrity(db);
  });

  test('import rollback, restart and relink cannot spend or refill an exhausted simulation budget', () async {
    await open();
    final id = (await approve([entry(0)])).caseIds.single;
    final sync = service();
    await sync.associate(id, 'fixture-17');
    await db.update('judicial_api_budgets', {'totalUnits': 1});
    await Future.wait([sync.refresh(id), sync.refresh(id)]);
    expect(api.calls, 1);
    final before = await snapshotDatabase(db);
    await expectLater(
      approve([entry(1, existing: id), entry(0, existing: id)]),
      throwsA(isA<DiaryDuplicateImportException>()),
    );
    expect(await snapshotDatabase(db), before);
    await approve([entry(1, existing: id)]);
    expect((await sync.load(id)).externalId, 'fixture-17');
    await db.close();
    await open();
    final restarted = service();
    expect((await restarted.refresh(id)).values['cnrNumber'], api.cnr);
    await restarted.associate(id, 'fixture-18');
    expect((await restarted.refresh(id)).status, 'Error');
    expect(api.calls, 1);
    expect(await db.query('judicial_api_usage'), before['judicial_api_usage']);
    expect(
      await db.query('judicial_api_budgets'),
      before['judicial_api_budgets'],
    );
    expect((await db.query('judicial_api_usage')).single['isSimulated'], 1);
    await expectIntegrity(db);
  });

  test(
    'two startup recoveries remove abandoned camera and OCR files only',
    () async {
      await open();
      final id = (await approve([entry(0)])).caseIds.single;
      final sync = service();
      await sync.associate(id, 'fixture-17');
      await sync.refresh(id);
      final before = await snapshotDatabase(db);
      await db.close();
      final picker = await Directory(
        p.join(root.path, DiaryImageService.pickerCacheDirectoryName),
      ).create();
      await File(
        p.join(picker.path, DiaryImageService.pickerCacheOwnerMarkerName),
      ).writeAsString(DiaryImageService.pickerCacheOwnerMarkerValue);
      final op = await Directory(
        p.join(picker.path, 'camera_00000000-0000-0000-0000-000000000001'),
      ).create();
      await File(
        p.join(op.path, DiaryImageService.pickerOperationOwnerMarkerName),
      ).writeAsString(DiaryImageService.pickerOperationOwnerMarkerValue);
      await File(p.join(op.path, 'capture.jpg')).writeAsBytes([1, 2]);
      final unknown = await File(p.join(root.path, 'capture.jpg'))
          .writeAsBytes([3]);
      final workspace = await Directory(
        p.join(root.path, 'vakildesk_diary_abandoned'),
      ).create();
      await File(
        p.join(workspace.path, DiaryImageService.workspaceOwnerMarkerName),
      ).writeAsString(DiaryImageService.workspaceOwnerMarkerValue);
      await File(p.join(workspace.path, 'ocr.jpg')).writeAsBytes([4]);
      for (var i = 0; i < 2; i++) {
        await DiaryImageService(temporaryDirectoryProvider: () async => root)
            .recoverAbandonedTemporaryFiles();
        expect(await op.exists(), isFalse);
        expect(await workspace.exists(), isFalse);
        expect(await unknown.readAsBytes(), [3]);
      }
      await open();
      expect(await snapshotDatabase(db), before);
      await expectIntegrity(db);
    },
  );
  test('reviewed simulated hearing can be applied once without changing the approved diary', () async {
    await open();
    final id = (await approve([entry(1)])).caseIds.single;
    final sync = service();
    await sync.associate(id, 'fixture-17');
    expect((await sync.refresh(id)).conflicts, ['nextHearingDate']);
    final source = (await db.query(
      'judicial_data_sources',
      where: 'sourceType = ? AND fieldName = ?',
      whereArgs: [syncSource, 'nextHearingDate'],
    )).single;
    final request = await db.insert('judicial_reconciliations', {
      'twinId': source['twinId'],
      'fieldName': 'nextHearingDate',
      'selectedSourceId': source['id'],
      'previousValue': '13/12/2026',
      'proposedValue': source['fieldValue'],
      'createdAt': api.now.toIso8601String(),
    });
    Future<void> apply() => twin.approveReconciliation(
      caseId: id,
      reconciliationId: request,
      reason: 'Reviewed synthetic evidence',
      reviewedBy: 'Fixture reviewer',
      database: db,
    );
    final before = await snapshotDatabase(db);
    await expectLater(apply(), throwsStateError);
    expect(await snapshotDatabase(db), before);
    await db.update(
      'judicial_data_sources',
      {
        'verificationStatus': 'Verified',
        'verifiedBy': 'Fixture reviewer',
        'verifiedAt': api.now.toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [source['id']],
    );
    await apply();
    await expectLater(apply(), throwsStateError);
    expect((await db.query('cases')).single['hearingDate'], '12/12/2026');
    expect(
      (await db.query('judicial_reconciliations')).single['decisionStatus'],
      'Approved',
    );
    expect((await sync.load(id)).conflicts, isEmpty);
    expect(await twin.detectSourceConflicts(id, executor: db), isEmpty);
    expect(await db.query('diary_entries'), before['diary_entries']);
    expect(await db.query('judicial_api_usage'), before['judicial_api_usage']);
    await expectIntegrity(db);
  });
}
