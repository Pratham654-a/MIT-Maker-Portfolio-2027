import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';
import 'judicial_twin_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  String result;

  try {
    await runAutomaticIntegrationTests();
    result = 'All automatic integration tests passed';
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

Future<void> runAutomaticIntegrationTests() async {
  final helper = DatabaseHelper.instance;
  final db = await helper.database;
  final service = JudicialTwinService.instance;

  final caseIds = <int>[];
  final clientIds = <int>[];
  final unlinkedDocumentIds = <int>[];

  final stamp = DateTime.now().millisecondsSinceEpoch;
  final now = DateTime.now().toUtc().toIso8601String();

  Future<Map<String, dynamic>> snapshotState(int caseId) async {
    final snapshot = await service.getLatestSnapshot(caseId);

    if (snapshot == null) {
      throw StateError('Missing snapshot for case $caseId');
    }

    return jsonDecode(snapshot['stateData'] as String) as Map<String, dynamic>;
  }

  Future<int> version(int caseId) async {
    final snapshot = await service.getLatestSnapshot(caseId);
    return snapshot!['stateVersion'] as int;
  }

  Future<void> checkConsistency(int caseId) async {
    final live = await service.buildCaseState(caseId);
    final saved = await snapshotState(caseId);

    check(
      jsonEncode(live) == jsonEncode(saved),
      'Snapshot matches live case $caseId',
    );
  }

  debugPrint('===== AUTOMATIC INTEGRATION TEST =====');

  try {
    // TEST 1: Create synthetic client and cases.

    final clientId = await helper.insertClient({
      'name': 'Synthetic Integration Client $stamp',
    });

    clientIds.add(clientId);

    for (int i = 1; i <= 3; i++) {
      final id = await db.insert('cases', {
        'caseNumber': 'TEST-AUTO-$stamp-$i',
        'clientName': 'Synthetic Integration Client $stamp',
        'courtName': 'Synthetic Test Court',
        'hearingDate': '28/12/2026',
        'status': 'Ongoing',
        'clientId': clientId,
      });

      caseIds.add(id);
    }

    final caseA = caseIds[0];
    final caseB = caseIds[1];
    final caseC = caseIds[2];

    await service.initializeTwin(caseA);
    await service.initializeTwin(caseB);

    await service.captureLocalProvenance(caseA);
    await service.captureLocalProvenance(caseB);

    check(
      await version(caseA) == 1 && await version(caseB) == 1,
      'Initial twin snapshots created',
    );

    // TEST 2: Automatic hearing update.

    await helper.updateCase(caseA, {'hearingDate': '30/12/2026'});

    var state = await snapshotState(caseA);

    check(
      state['hearingInformation']['nextHearingDate'] == '30/12/2026',
      'Automatic hearing synchronization',
    );

    check(await version(caseA) == 2, 'Hearing update creates new snapshot');

    final timeline = await service.getCaseTimeline(caseA);

    check(
      timeline.any((event) => event['eventType'] == 'HEARING_UPDATED'),
      'Hearing event recorded',
    );

    final sources = await service.getCaseDataSources(caseA);

    check(
      sources.any(
        (source) =>
            source['fieldName'] == 'nextHearingDate' &&
            source['fieldValue'] == '30/12/2026' &&
            source['sourceType'] == 'Local',
      ),
      'Hearing provenance updated',
    );

    // TEST 3: Duplicate snapshot prevention.

    final previousVersion = await version(caseA);

    await helper.updateCase(caseA, {'hearingDate': '30/12/2026'});

    check(
      await version(caseA) == previousVersion,
      'Unchanged case does not create duplicate snapshot',
    );

    final unchangedSources = await service.getCaseDataSources(caseA);

    check(
      unchangedSources.length == sources.length,
      'Unchanged case does not duplicate provenance',
    );

    // TEST 4: Task creation.

    final taskId = await helper.insertTask({
      'caseId': caseA,
      'title': 'Synthetic preparation task',
      'description': 'Automatic integration test',
      'dueDate': '29/12/2026',
      'priority': 'High',
      'status': 'Pending',
      'createdAt': now,
    });

    state = await snapshotState(caseA);

    check(
      state['taskInformation']['totalTasks'] == 1 &&
          state['taskInformation']['pendingTasks'] == 1,
      'Task creation synchronized',
    );

    // TEST 5: Task completion.

    await helper.updateTask(taskId, {
      'status': 'Completed',
      'completedAt': now,
    });

    state = await snapshotState(caseA);

    check(
      state['taskInformation']['completedTasks'] == 1 &&
          state['taskInformation']['pendingTasks'] == 0,
      'Task completion synchronized',
    );

    // TEST 6: Task transfer.

    await helper.updateTask(taskId, {'caseId': caseB});

    final stateA = await snapshotState(caseA);
    final stateB = await snapshotState(caseB);

    check(
      stateA['taskInformation']['totalTasks'] == 0 &&
          stateB['taskInformation']['totalTasks'] == 1,
      'Task transfer synchronizes both cases',
    );

    // TEST 7: Task deletion.

    await helper.deleteTask(taskId);

    state = await snapshotState(caseB);

    check(
      state['taskInformation']['totalTasks'] == 0,
      'Task deletion synchronized',
    );

    // TEST 8: Document creation.

    final documentId = await helper.insertDocument({
      'caseId': caseA,
      'name': 'Synthetic Petition',
      'filePath': 'synthetic-test-only.pdf',
      'category': 'Petition',
      'addedAt': now,
    });

    state = await snapshotState(caseA);

    check(
      state['documentInformation']['totalDocuments'] == 1,
      'Document addition synchronized',
    );

    // TEST 9: Document rename.

    await helper.renameDocument(documentId, 'Synthetic Renamed Petition');

    state = await snapshotState(caseA);

    final documents = state['documentInformation']['documents'] as List;

    check(
      documents.any(
        (document) => document['name'] == 'Synthetic Renamed Petition',
      ),
      'Document rename synchronized',
    );

    // TEST 10: Document deletion.

    await helper.deleteDocument(documentId);

    state = await snapshotState(caseA);

    check(
      state['documentInformation']['totalDocuments'] == 0,
      'Document deletion synchronized',
    );

    // TEST 11: Unlinked document compatibility.

    final unlinkedId = await helper.insertDocument({
      'name': 'Synthetic Unlinked Document',
      'filePath': 'synthetic-unlinked.pdf',
      'category': 'Other',
      'addedAt': now,
    });

    unlinkedDocumentIds.add(unlinkedId);

    check(
      await helper.renameDocument(unlinkedId, 'Renamed Unlinked Document') == 1,
      'Unlinked document rename works',
    );

    check(
      await helper.deleteDocument(unlinkedId) == 1,
      'Unlinked document deletion works',
    );

    // TEST 12: Fee creation.
    // Amounts are stored in paise.

    final feeId = await helper.insertFee({
      'caseId': caseA,
      'description': 'Synthetic legal fee',
      'amount': 1000000,
      'createdAt': now,
    });

    state = await snapshotState(caseA);

    check(
      state['financialInformation']['totalFees'] == 1000000,
      'Fee creation synchronized',
    );

    // TEST 13: Payment recording.

    await helper.insertPayment({
      'feeId': feeId,
      'amount': 400000,
      'paymentDate': '08/12/2026',
      'paymentMethod': 'Cash',
      'notes': 'Synthetic payment',
    });

    state = await snapshotState(caseA);

    final finance = state['financialInformation'];

    check(
      finance['totalFees'] == 1000000 &&
          finance['totalReceived'] == 400000 &&
          finance['totalOutstanding'] == 600000,
      'Payment and outstanding balance synchronized',
    );

    // TEST 14: Client name propagation.

    final newName = 'Updated Synthetic Client $stamp';

    await helper.updateClient(clientId, {'name': newName});

    for (final caseId in [caseA, caseB]) {
      state = await snapshotState(caseId);

      check(
        state['caseInformation']['clientName'] == newName &&
            state['clientInformation']['name'] == newName,
        'Client update synchronized for case $caseId',
      );
    }

    // TEST 15: Cases without initialized twins.

    await helper.updateCase(caseC, {'hearingDate': '31/12/2026'});

    final unexpectedTwins = await db.query(
      'judicial_twins',
      where: 'caseId = ?',
      whereArgs: [caseC],
    );

    check(unexpectedTwins.isEmpty, 'Case without twin remains uninitialized');

    final normalCase = await db.query(
      'cases',
      where: 'id = ?',
      whereArgs: [caseC],
    );

    check(
      normalCase.single['hearingDate'] == '31/12/2026' &&
          normalCase.single['clientName'] == newName,
      'Normal case operations remain functional',
    );

    // TEST 16: Invalid fee rollback.

    final beforeFailureVersion = await version(caseA);

    final beforeFailureState = jsonEncode(await service.buildCaseState(caseA));

    bool invalidFeeRejected = false;

    try {
      await helper.insertFee({
        'caseId': caseA,
        'description': 'Invalid synthetic fee',
        'amount': -100,
        'createdAt': now,
      });
    } catch (error, stack) {
      debugPrint('INVALID FEE ERROR: $error');
      debugPrintStack(stackTrace: stack);
      invalidFeeRejected = true;
    }

    check(invalidFeeRejected, 'Invalid fee rejected');

    check(
      await version(caseA) == beforeFailureVersion &&
          jsonEncode(await service.buildCaseState(caseA)) == beforeFailureState,
      'Failed fee leaves case and snapshot unchanged',
    );

    // TEST 17: Synchronization failure rollback.

    final twinRows = await db.query(
      'judicial_twins',
      where: 'caseId = ?',
      whereArgs: [caseA],
    );

    final twinId = twinRows.single['id'] as int;
    final correctVersion = await version(caseA);

    await db.update(
      'judicial_twins',
      {'twinVersion': correctVersion + 100},
      where: 'id = ?',
      whereArgs: [twinId],
    );

    bool syncFailureRejected = false;

    try {
      await helper.updateCase(caseA, {'hearingDate': '01/01/2027'});
    } catch (error, stack) {
      debugPrint('SYNC FAILURE ERROR: $error');
      debugPrintStack(stackTrace: stack);
      syncFailureRejected = true;
    } finally {
      await db.update(
        'judicial_twins',
        {'twinVersion': correctVersion},
        where: 'id = ?',
        whereArgs: [twinId],
      );
    }

    check(syncFailureRejected, 'Twin version mismatch rejects case update');

    final rollbackState = await service.buildCaseState(caseA);

    check(
      rollbackState['hearingInformation']['nextHearingDate'] == '30/12/2026' &&
          await version(caseA) == correctVersion,
      'Case update rolled back after synchronization failure',
    );
    // TEST 19: Automatic lifecycle initialization.

    final lifecycleCaseId = await helper.insertCase({
      'caseNumber': 'TEST-LIFECYCLE-$stamp',
      'clientName': 'Synthetic Integration Client $stamp',
      'courtName': 'Synthetic Test Court',
      'hearingDate': '20/12/2026',
      'status': 'Ongoing',
      'clientId': clientId.toString(),
    });

    caseIds.add(lifecycleCaseId);

    final lifecycleTwins = await db.query(
      'judicial_twins',
      where: 'caseId = ?',
      whereArgs: [lifecycleCaseId],
    );

    check(
      lifecycleTwins.length == 1,
      'New case automatically creates exactly one twin',
    );

    check(
      await version(lifecycleCaseId) == 1,
      'New case automatically creates snapshot V1',
    );

    final initialLifecycleEvents = await service.getCaseTimeline(
      lifecycleCaseId,
    );

    check(
      initialLifecycleEvents.length == 1 &&
          initialLifecycleEvents.first['eventType'] == 'TWIN_INITIALIZED',
      'Automatic initialization event recorded',
    );

    final lifecycleSources = await service.getCaseDataSources(lifecycleCaseId);

    check(lifecycleSources.length == 5, 'Automatic local provenance captured');

    await service.initializeTwin(lifecycleCaseId);

    check(
      await version(lifecycleCaseId) == 1,
      'Repeated initialization preserves snapshot version',
    );

    await checkConsistency(lifecycleCaseId);
    // TEST 20: Archive lifecycle.

    check(
      await helper.archiveCase(lifecycleCaseId) == 1,
      'Case archive successful',
    );

    var lifecycleState = await snapshotState(lifecycleCaseId);

    check(
      lifecycleState['caseInformation']['archivedAt'] != null,
      'Archive timestamp captured in snapshot',
    );

    check(await version(lifecycleCaseId) == 2, 'Archive creates snapshot V2');

    check(
      lifecycleState['caseInformation']['status'] == 'Ongoing',
      'Archive preserves original legal status',
    );

    check(
      (await service.getCaseTimeline(lifecycleCaseId))
          .any((event) => event['eventType'] == 'CASE_ARCHIVED'),
      'Archive lifecycle event recorded',
    );

    check(
      !(await helper.getActiveCases()).any(
        (row) => row['id'] == lifecycleCaseId,
      ),
      'Archived case excluded from active cases',
    );

    check(
      (await helper.getArchivedCases()).any(
        (row) => row['id'] == lifecycleCaseId,
      ),
      'Archived case appears in archive list',
    );

    check(
      await helper.archiveCase(lifecycleCaseId) == 0 &&
          await version(lifecycleCaseId) == 2,
      'Duplicate archive prevented',
    );

    // TEST 21: Restore lifecycle.

    check(
      await helper.restoreCase(lifecycleCaseId) == 1,
      'Case restoration successful',
    );

    lifecycleState = await snapshotState(lifecycleCaseId);

    check(
      lifecycleState['caseInformation']['archivedAt'] == null,
      'Restoration clears archive timestamp',
    );

    check(
      await version(lifecycleCaseId) == 3,
      'Restoration creates snapshot V3',
    );

    check(
      (await service.getCaseTimeline(lifecycleCaseId))
          .any((event) => event['eventType'] == 'CASE_RESTORED'),
      'Restore lifecycle event recorded',
    );

    check(
      (await helper.getActiveCases()).any(
        (row) => row['id'] == lifecycleCaseId,
      ),
      'Restored case returns to active cases',
    );

    check(
      !(await helper.getArchivedCases()).any(
        (row) => row['id'] == lifecycleCaseId,
      ),
      'Restored case removed from archive list',
    );

    check(
      await helper.restoreCase(lifecycleCaseId) == 0 &&
          await version(lifecycleCaseId) == 3,
      'Duplicate restoration prevented',
    );

    await checkConsistency(lifecycleCaseId);
    // TEST 22: Linked records preservation.

    Future<String> linkedRecords(int caseId) async {
      final records = <String, dynamic>{};

      for (final table in ['documents', 'tasks', 'fees']) {
        records[table] = await db.query(
          table,
          where: 'caseId = ?',
          whereArgs: [caseId],
          orderBy: 'id ASC',
        );
      }

      records['payments'] = await db.rawQuery(
        '''
    SELECT payments.*
    FROM payments
    INNER JOIN fees ON payments.feeId = fees.id
    WHERE fees.caseId = ?
    ORDER BY payments.id ASC
    ''',
        [caseId],
      );

      return jsonEncode(records);
    }

    final preservationDocumentId = await helper.insertDocument({
      'caseId': caseA,
      'name': 'Synthetic Preservation Document',
      'filePath': '/synthetic/preservation-test.pdf',
      'category': 'Other',
      'addedAt': now,
    });

    final preservationTaskId = await helper.insertTask({
      'caseId': caseA,
      'title': 'Synthetic Preservation Task',
      'description': 'Lifecycle preservation test',
      'dueDate': '25/12/2026',
      'priority': 'Medium',
      'status': 'Pending',
      'createdAt': now,
    });

    check(
      preservationDocumentId > 0 && preservationTaskId > 0,
      'Preservation test includes document and task records',
    );
    final recordsBeforeArchive = await linkedRecords(caseA);
    final stateBeforeArchive = await service.buildCaseState(caseA);
    final versionBeforeArchive = await version(caseA);

    check(
      stateBeforeArchive['financialInformation']['totalFees'] > 0 &&
          stateBeforeArchive['financialInformation']['totalReceived'] > 0,
      'Preservation test contains financial records',
    );

    check(
      await helper.archiveCase(caseA) == 1,
      'Case with linked records archived',
    );

    check(
      await linkedRecords(caseA) == recordsBeforeArchive,
      'Archive preserves all linked database records',
    );

    check(
      await version(caseA) == versionBeforeArchive + 1,
      'Archive creates exactly one new snapshot',
    );

    check(
      await helper.restoreCase(caseA) == 1,
      'Case with linked records restored',
    );

    check(
      await linkedRecords(caseA) == recordsBeforeArchive,
      'Restoration preserves all linked database records',
    );

    check(
      jsonEncode(await service.buildCaseState(caseA)) ==
          jsonEncode(stateBeforeArchive),
      'Restoration preserves original case state',
    );

    check(
      await version(caseA) == versionBeforeArchive + 2,
      'Complete lifecycle creates exactly two snapshots',
    );

    await checkConsistency(caseA);
    // TEST 23: Permanent deletion protection.

    final stateBeforeDeletion = await service.buildCaseState(lifecycleCaseId);

    final versionBeforeDeletion = await version(lifecycleCaseId);

    bool deletionBlocked = false;

    try {
      await helper.deleteCase(lifecycleCaseId);
    } on StateError catch (error) {
      deletionBlocked = error.message == 'Permanent case deletion is disabled. Please archive the case instead.';
    }

    check(deletionBlocked, 'Permanent case deletion blocked');

    final remainingLifecycleCase = await db.query(
      'cases',
      where: 'id = ?',
      whereArgs: [lifecycleCaseId],
    );

    check(
      remainingLifecycleCase.length == 1,
      'Protected case remains in database',
    );

    check(
      await version(lifecycleCaseId) == versionBeforeDeletion,
      'Rejected deletion preserves snapshot version',
    );

    check(
      jsonEncode(await service.buildCaseState(lifecycleCaseId)) ==
          jsonEncode(stateBeforeDeletion),
      'Rejected deletion preserves complete case state',
    );

    await checkConsistency(lifecycleCaseId);
    // TEST 24: Archive transaction rollback.

    final rollbackTwins = await db.query(
      'judicial_twins',
      where: 'caseId = ?',
      whereArgs: [lifecycleCaseId],
    );

    final rollbackTwinId = rollbackTwins.single['id'] as int;

    final lifecycleCorrectVersion = await version(lifecycleCaseId);

    final beforeFailedArchive = await service.buildCaseState(lifecycleCaseId);

    final eventsBeforeFailedArchive = await service.getCaseTimeline(
      lifecycleCaseId,
    );

    final sourcesBeforeFailedArchive = await service.getCaseDataSources(
      lifecycleCaseId,
    );

    await db.update(
      'judicial_twins',
      {'twinVersion': lifecycleCorrectVersion + 100},
      where: 'id = ?',
      whereArgs: [rollbackTwinId],
    );

    bool archiveFailureRejected = false;

    try {
      await helper.archiveCase(lifecycleCaseId);
    } on StateError catch (error) {
      debugPrint('ARCHIVE ROLLBACK ERROR: $error');

      archiveFailureRejected = error.message == 'Twin version mismatch';
    } finally {
      await db.update(
        'judicial_twins',
        {'twinVersion': lifecycleCorrectVersion},
        where: 'id = ?',
        whereArgs: [rollbackTwinId],
      );
    }

    check(
      archiveFailureRejected,
      'Synchronization failure rejects archive operation',
    );

    check(
      jsonEncode(await service.buildCaseState(lifecycleCaseId)) ==
          jsonEncode(beforeFailedArchive),
      'Failed archive preserves original case state',
    );

    check(
      await version(lifecycleCaseId) == lifecycleCorrectVersion,
      'Failed archive preserves snapshot version',
    );

    check(
      jsonEncode(await service.getCaseTimeline(lifecycleCaseId)) ==
          jsonEncode(eventsBeforeFailedArchive),
      'Failed archive creates no partial timeline events',
    );

    check(
      jsonEncode(await service.getCaseDataSources(lifecycleCaseId)) ==
          jsonEncode(sourcesBeforeFailedArchive),
      'Failed archive preserves provenance records',
    );

    check(
      (await helper.getActiveCases()).any(
        (row) => row['id'] == lifecycleCaseId,
      ),
      'Failed archive leaves case active',
    );

    await checkConsistency(lifecycleCaseId);
    // TEST 25: Restoration transaction rollback.

    check(
      await helper.archiveCase(lifecycleCaseId) == 1,
      'Synthetic case archived for restoration rollback test',
    );

    final restoreCorrectVersion = await version(lifecycleCaseId);

    final beforeFailedRestore = await service.buildCaseState(lifecycleCaseId);

    final eventsBeforeFailedRestore = await service.getCaseTimeline(
      lifecycleCaseId,
    );

    final sourcesBeforeFailedRestore = await service.getCaseDataSources(
      lifecycleCaseId,
    );

    await db.update(
      'judicial_twins',
      {'twinVersion': restoreCorrectVersion + 100},
      where: 'id = ?',
      whereArgs: [rollbackTwinId],
    );

    bool restoreFailureRejected = false;

    try {
      await helper.restoreCase(lifecycleCaseId);
    } on StateError catch (error) {
      debugPrint('RESTORE ROLLBACK ERROR: $error');

      restoreFailureRejected = error.message == 'Twin version mismatch';
    } finally {
      await db.update(
        'judicial_twins',
        {'twinVersion': restoreCorrectVersion},
        where: 'id = ?',
        whereArgs: [rollbackTwinId],
      );
    }

    check(
      restoreFailureRejected,
      'Synchronization failure rejects restoration',
    );

    check(
      jsonEncode(await service.buildCaseState(lifecycleCaseId)) ==
          jsonEncode(beforeFailedRestore),
      'Failed restoration preserves archived case state',
    );

    check(
      await version(lifecycleCaseId) == restoreCorrectVersion,
      'Failed restoration preserves snapshot version',
    );

    check(
      jsonEncode(await service.getCaseTimeline(lifecycleCaseId)) ==
          jsonEncode(eventsBeforeFailedRestore),
      'Failed restoration creates no partial timeline events',
    );

    check(
      jsonEncode(await service.getCaseDataSources(lifecycleCaseId)) ==
          jsonEncode(sourcesBeforeFailedRestore),
      'Failed restoration preserves provenance records',
    );

    check(
      (await helper.getArchivedCases()).any(
        (row) => row['id'] == lifecycleCaseId,
      ),
      'Failed restoration leaves case archived',
    );

    check(
      await helper.restoreCase(lifecycleCaseId) == 1,
      'Restoration succeeds after synchronization repair',
    );

    check(
      await version(lifecycleCaseId) == restoreCorrectVersion + 1,
      'Successful restoration creates exactly one snapshot',
    );

    await checkConsistency(lifecycleCaseId);
    // TEST 26: Legacy case lifecycle compatibility.

    final legacyCaseId = await db.insert('cases', {
      'caseNumber': 'TEST-LEGACY-$stamp',
      'clientName': 'Synthetic Integration Client $stamp',
      'courtName': 'Synthetic Test Court',
      'hearingDate': '22/12/2026',
      'status': 'Ongoing',
      'clientId': clientId,
    });

    caseIds.add(legacyCaseId);

    final legacyTwinsBefore = await db.query(
      'judicial_twins',
      where: 'caseId = ?',
      whereArgs: [legacyCaseId],
    );

    check(
      legacyTwinsBefore.isEmpty,
      'Legacy case initially has no judicial twin',
    );

    check(
      await helper.archiveCase(legacyCaseId) == 1,
      'Legacy case archived successfully',
    );

    final legacyTwinsAfter = await db.query(
      'judicial_twins',
      where: 'caseId = ?',
      whereArgs: [legacyCaseId],
    );

    check(
      legacyTwinsAfter.length == 1,
      'Archiving legacy case automatically initializes twin',
    );

    check(
      await version(legacyCaseId) == 2,
      'Legacy archive creates snapshot V2',
    );

    final legacyTimeline = await service.getCaseTimeline(legacyCaseId);

    check(
      legacyTimeline.any((event) => event['eventType'] == 'TWIN_INITIALIZED') &&
          legacyTimeline.any((event) => event['eventType'] == 'CASE_ARCHIVED'),
      'Legacy initialization and archive events recorded',
    );

    check(
      await helper.restoreCase(legacyCaseId) == 1,
      'Legacy case restored successfully',
    );

    check(
      await version(legacyCaseId) == 3,
      'Legacy restoration creates snapshot V3',
    );

    await checkConsistency(legacyCaseId);
    // TEST 27: Database schema verification.

    final schemaVersionResult = await db.rawQuery('PRAGMA user_version');

    final schemaVersion = schemaVersionResult.single.values.first as int;

    check(schemaVersion == 13, 'Database schema version is V13');

    final caseColumns = await db.rawQuery('PRAGMA table_info(cases)');

    check(
      caseColumns.any((column) => column['name'] == 'archivedAt'),
      'Case archive column exists',
    );

    final foreignKeySettings = await db.rawQuery('PRAGMA foreign_keys');

    check(
      foreignKeySettings.single.values.first == 1,
      'Foreign key enforcement is enabled',
    );
    // TEST 18: Final consistency.

    await checkConsistency(caseA);
    await checkConsistency(caseB);

    final integrity = await db.rawQuery('PRAGMA integrity_check');

    check(
      integrity.length == 1 && integrity.first.values.first == 'ok',
      'Database integrity check',
    );

    final foreignKeys = await db.rawQuery('PRAGMA foreign_key_check');

    check(foreignKeys.isEmpty, 'No foreign key violations');

    debugPrint('===== ALL INTEGRATION CHECKS PASSED =====');
  } finally {
    // Remove only records created by this test.

    debugPrint('===== SYNTHETIC DATA CLEANUP =====');

    await db.transaction((txn) async {
      for (final documentId in unlinkedDocumentIds) {
        await txn.delete('documents', where: 'id = ?', whereArgs: [documentId]);
      }

      for (final caseId in caseIds) {
        final twins = await txn.query(
          'judicial_twins',
          where: 'caseId = ?',
          whereArgs: [caseId],
        );

        for (final twin in twins) {
          final twinId = twin['id'] as int;

          for (final table in [
            'judicial_reconciliations',
            'judicial_state_snapshots',
            'judicial_events',
            'judicial_data_sources',
          ]) {
            await txn.delete(table, where: 'twinId = ?', whereArgs: [twinId]);
          }

          await txn.delete(
            'judicial_twins',
            where: 'id = ?',
            whereArgs: [twinId],
          );
        }

        await txn.delete(
          'payments',
          where: '''
            feeId IN (
              SELECT id FROM fees WHERE caseId = ?
            )
          ''',
          whereArgs: [caseId],
        );

        for (final table in ['fees', 'tasks', 'documents']) {
          await txn.delete(table, where: 'caseId = ?', whereArgs: [caseId]);
        }

        await txn.delete('cases', where: 'id = ?', whereArgs: [caseId]);
      }

      for (final clientId in clientIds) {
        await txn.delete('clients', where: 'id = ?', whereArgs: [clientId]);
      }
    });

    for (final caseId in caseIds) {
      final remaining = await db.query(
        'cases',
        where: 'id = ?',
        whereArgs: [caseId],
      );

      check(remaining.isEmpty, 'Synthetic case $caseId removed');
    }

    final integrity = await db.rawQuery('PRAGMA integrity_check');

    final foreignKeys = await db.rawQuery('PRAGMA foreign_key_check');

    check(
      integrity.length == 1 && integrity.first.values.first == 'ok',
      'Post-cleanup database integrity',
    );

    check(foreignKeys.isEmpty, 'Post-cleanup foreign key integrity');

    debugPrint('===== CLEANUP FINISHED =====');
  }
}
