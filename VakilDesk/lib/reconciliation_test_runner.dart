import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';
import 'judicial_twin_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await runReconciliationTests();

  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(child: Text('Reconciliation test runner finished')),
      ),
    ),
  );
}

Future<void> runReconciliationTests() async {
  final db = await DatabaseHelper.instance.database;
  final service = JudicialTwinService.instance;

  int? testCaseId;
  int? secondTestCaseId;

  debugPrint('===== SAFE RECONCILIATION TEST =====');

  try {
    testCaseId = await db.insert('cases', {
      'caseNumber': 'TEST-RECON-${DateTime.now().millisecondsSinceEpoch}',
      'clientName': 'Synthetic Reconciliation Client',
      'courtName': 'Synthetic Test Court',
      'hearingDate': '28/12/2026',
      'status': 'Ongoing',
    });

    debugPrint('Synthetic case ID: $testCaseId');

    final twinId = await service.initializeTwin(testCaseId);

    debugPrint('Synthetic twin ID: $twinId');

    final captured = await service.captureLocalProvenance(testCaseId);

    debugPrint('Local sources captured: $captured');

    final sourceId = await service.registerDataSource(
      caseId: testCaseId,
      sourceType: 'Document',
      sourceName: 'Synthetic Approval Test',
      fieldName: 'nextHearingDate',
      fieldValue: '30/12/2026',
      sourceReference: 'TEST-APPROVAL-001',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: sourceId,
      status: 'Verified',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    final requestId = await service.createReconciliationRequest(
      caseId: testCaseId,
      selectedSourceId: sourceId,
    );

    await service.approveReconciliation(
      caseId: testCaseId,
      reconciliationId: requestId,
      reason: 'Synthetic approval verification',
      reviewedBy: 'Synthetic Test Reviewer',
    );

    final state = await service.buildCaseState(testCaseId);

    final hearingDate = state['hearingInformation']['nextHearingDate'];

    final history = await service.getReconciliationHistory(testCaseId);

    final timeline = await service.getCaseTimeline(testCaseId);

    final snapshot = await service.getLatestSnapshot(testCaseId);

    debugPrint('===== APPROVAL RESULTS =====');
    debugPrint('Updated hearing date: $hearingDate');
    debugPrint('Decision: ${history.first['decisionStatus']}');
    debugPrint('Applied timestamp: ${history.first['appliedAt'] != null}');
    debugPrint('Timeline events: ${timeline.length}');
    debugPrint('Latest event: ${timeline.last['eventType']}');
    debugPrint('Snapshot version: ${snapshot?['stateVersion']}');

    if (hearingDate != '30/12/2026' ||
        history.first['decisionStatus'] != 'Approved' ||
        history.first['appliedAt'] == null ||
        timeline.length != 2 ||
        timeline.last['eventType'] != 'HEARING_RECONCILED' ||
        snapshot?['stateVersion'] != 2) {
      throw StateError('Approval test failed.');
    }

    debugPrint('Successful approval test: PASS');

    bool duplicateApprovalBlocked = false;

    try {
      await service.approveReconciliation(
        caseId: testCaseId,
        reconciliationId: requestId,
        reason: 'Duplicate approval attempt',
        reviewedBy: 'Synthetic Test Reviewer',
      );
    } on StateError {
      duplicateApprovalBlocked = true;
    }

    if (!duplicateApprovalBlocked) {
      throw StateError('Duplicate approval was not blocked.');
    }

    final duplicateTimeline = await service.getCaseTimeline(testCaseId);

    final duplicateSnapshot = await service.getLatestSnapshot(testCaseId);

    if (duplicateTimeline.length != 2 ||
        duplicateSnapshot?['stateVersion'] != 2) {
      throw StateError('Duplicate approval modified judicial history.');
    }

    debugPrint('Duplicate approval blocked: true');
    debugPrint('Timeline unchanged: true');
    debugPrint('Snapshot version unchanged: true');
    debugPrint('Duplicate approval test: PASS');

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: sourceId,
      status: 'Unverified',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    debugPrint('Previous test evidence isolated.');

    final invalidSourceId = await service.registerDataSource(
      caseId: testCaseId,
      sourceType: 'Document',
      sourceName: 'Synthetic Invalid Date Test',
      fieldName: 'nextHearingDate',
      fieldValue: '31/02/2026',
      sourceReference: 'TEST-INVALID-001',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: invalidSourceId,
      status: 'Verified',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    bool invalidRequestBlocked = false;

    try {
      await service.createReconciliationRequest(
        caseId: testCaseId,
        selectedSourceId: invalidSourceId,
      );
    } on StateError catch (error) {
      invalidRequestBlocked =
          error.message == 'No eligible correction recommendation found.';
    }

    if (!invalidRequestBlocked) {
      throw StateError('Invalid request creation was not blocked.');
    }

    debugPrint('Invalid request creation test: PASS');

    final invalidRequestId = await db.insert('judicial_reconciliations', {
      'twinId': twinId,
      'fieldName': 'nextHearingDate',
      'previousValue': '30/12/2026',
      'proposedValue': '31/02/2026',
      'selectedSourceId': invalidSourceId,
      'decisionStatus': 'Pending',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });

    bool invalidDateBlocked = false;

    try {
      await service.approveReconciliation(
        caseId: testCaseId,
        reconciliationId: invalidRequestId,
        reason: 'Invalid date safety test',
        reviewedBy: 'Synthetic Test Reviewer',
      );
    } on StateError catch (error) {
      invalidDateBlocked = error.message == 'Invalid proposed hearing date.';
    }

    final invalidState = await service.buildCaseState(testCaseId);

    final invalidSnapshot = await service.getLatestSnapshot(testCaseId);

    if (!invalidDateBlocked ||
        invalidState['hearingInformation']['nextHearingDate'] != '30/12/2026' ||
        invalidSnapshot?['stateVersion'] != 2) {
      throw StateError('Invalid date safety test failed.');
    }

    debugPrint('Invalid hearing date blocked: true');
    debugPrint('Existing hearing date preserved: true');
    debugPrint('Snapshot version unchanged: true');
    debugPrint('Invalid hearing date test: PASS');

    await service.recordReconciliationDecision(
      caseId: testCaseId,
      reconciliationId: invalidRequestId,
      decision: 'Rejected',
      reason: 'Invalid synthetic hearing date',
      reviewedBy: 'Synthetic Test Reviewer',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: invalidSourceId,
      status: 'Disputed',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    final outdatedSourceId = await service.registerDataSource(
      caseId: testCaseId,
      sourceType: 'Document',
      sourceName: 'Synthetic Outdated Source Test',
      fieldName: 'nextHearingDate',
      fieldValue: '05/01/2027',
      sourceReference: 'TEST-OUTDATED-001',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: outdatedSourceId,
      status: 'Verified',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    final outdatedRequestId = await service.createReconciliationRequest(
      caseId: testCaseId,
      selectedSourceId: outdatedSourceId,
    );

    final newerSourceId = await service.registerDataSource(
      caseId: testCaseId,
      sourceType: 'Document',
      sourceName: 'Synthetic Outdated Source Test',
      fieldName: 'nextHearingDate',
      fieldValue: '07/01/2027',
      sourceReference: 'TEST-OUTDATED-001',
    );

    bool outdatedSourceBlocked = false;

    try {
      await service.approveReconciliation(
        caseId: testCaseId,
        reconciliationId: outdatedRequestId,
        reason: 'Outdated source safety test',
        reviewedBy: 'Synthetic Test Reviewer',
      );
    } on StateError catch (error) {
      outdatedSourceBlocked =
          error.message == 'Supporting source is missing or outdated.';
    }

    final outdatedState = await service.buildCaseState(testCaseId);

    final outdatedSnapshot = await service.getLatestSnapshot(testCaseId);

    if (!outdatedSourceBlocked ||
        outdatedState['hearingInformation']['nextHearingDate'] !=
            '30/12/2026' ||
        outdatedSnapshot?['stateVersion'] != 2) {
      throw StateError('Outdated source safety test failed.');
    }

    debugPrint('Outdated source blocked: true');
    debugPrint('Existing hearing date preserved: true');
    debugPrint('Snapshot version unchanged: true');
    debugPrint('Outdated source test: PASS');

    await service.recordReconciliationDecision(
      caseId: testCaseId,
      reconciliationId: outdatedRequestId,
      decision: 'Rejected',
      reason: 'Supporting source superseded',
      reviewedBy: 'Synthetic Test Reviewer',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: newerSourceId,
      status: 'Disputed',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    final conflictSourceId = await service.registerDataSource(
      caseId: testCaseId,
      sourceType: 'Document',
      sourceName: 'Synthetic Conflict Source A',
      fieldName: 'nextHearingDate',
      fieldValue: '10/01/2027',
      sourceReference: 'TEST-CONFLICT-001',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: conflictSourceId,
      status: 'Verified',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    final conflictRequestId = await service.createReconciliationRequest(
      caseId: testCaseId,
      selectedSourceId: conflictSourceId,
    );

    final secondConflictSourceId = await service.registerDataSource(
      caseId: testCaseId,
      sourceType: 'Document',
      sourceName: 'Synthetic Conflict Source B',
      fieldName: 'nextHearingDate',
      fieldValue: '12/01/2027',
      sourceReference: 'TEST-CONFLICT-002',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: secondConflictSourceId,
      status: 'Verified',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    final conflictRecommendations = await service.generateRecommendations(
      testCaseId,
    );

    final hearingRecommendation = conflictRecommendations.firstWhere(
      (item) => item['fieldName'] == 'nextHearingDate',
    );

    if (hearingRecommendation['recommendationType'] != 'ManualInvestigation' ||
        hearingRecommendation['proposedValue'] != null ||
        hearingRecommendation['selectedSourceId'] != null ||
        hearingRecommendation['automaticUpdateAllowed'] != false) {
      throw StateError('Conflicting recommendation safety test failed.');
    }

    debugPrint('Conflicting recommendation test: PASS');

    bool conflictingEvidenceBlocked = false;

    try {
      await service.approveReconciliation(
        caseId: testCaseId,
        reconciliationId: conflictRequestId,
        reason: 'Conflicting evidence safety test',
        reviewedBy: 'Synthetic Test Reviewer',
      );
    } on StateError catch (error) {
      conflictingEvidenceBlocked =
          error.message ==
          'Reviewed sources disagree. Further review required.';
    }

    final conflictState = await service.buildCaseState(testCaseId);

    final conflictSnapshot = await service.getLatestSnapshot(testCaseId);

    if (!conflictingEvidenceBlocked ||
        conflictState['hearingInformation']['nextHearingDate'] !=
            '30/12/2026' ||
        conflictSnapshot?['stateVersion'] != 2) {
      throw StateError('Conflicting evidence test failed.');
    }

    debugPrint('Conflicting reviewed evidence blocked: true');
    debugPrint('Existing hearing date preserved: true');
    debugPrint('Snapshot version unchanged: true');
    debugPrint('Conflicting evidence test: PASS');

    await service.recordReconciliationDecision(
      caseId: testCaseId,
      reconciliationId: conflictRequestId,
      decision: 'Rejected',
      reason: 'Reviewed evidence disagrees',
      reviewedBy: 'Synthetic Test Reviewer',
    );

    for (final id in [conflictSourceId, secondConflictSourceId]) {
      await service.updateSourceVerification(
        caseId: testCaseId,
        sourceId: id,
        status: 'Disputed',
        verifiedBy: 'Synthetic Test Reviewer',
      );
    }

    final staleSourceId = await service.registerDataSource(
      caseId: testCaseId,
      sourceType: 'Document',
      sourceName: 'Synthetic Stale State Test',
      fieldName: 'nextHearingDate',
      fieldValue: '15/01/2027',
      sourceReference: 'TEST-STALE-001',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: staleSourceId,
      status: 'Verified',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    final staleRequestId = await service.createReconciliationRequest(
      caseId: testCaseId,
      selectedSourceId: staleSourceId,
    );

    await db.update(
      'cases',
      {'hearingDate': '20/01/2027'},
      where: 'id = ?',
      whereArgs: [testCaseId],
    );

    bool staleStateBlocked = false;

    try {
      await service.approveReconciliation(
        caseId: testCaseId,
        reconciliationId: staleRequestId,
        reason: 'Stale case state safety test',
        reviewedBy: 'Synthetic Test Reviewer',
      );
    } on StateError catch (error) {
      staleStateBlocked =
          error.message == 'Case state has changed. Refresh recommendations.';
    }

    final staleState = await service.buildCaseState(testCaseId);

    final staleSnapshot = await service.getLatestSnapshot(testCaseId);

    if (!staleStateBlocked ||
        staleState['hearingInformation']['nextHearingDate'] != '20/01/2027' ||
        staleSnapshot?['stateVersion'] != 2) {
      throw StateError('Stale case state test failed.');
    }

    debugPrint('Stale recommendation blocked: true');
    debugPrint('Newer hearing date preserved: true');
    debugPrint('Snapshot version unchanged: true');
    debugPrint('Stale case state test: PASS');

    await service.recordReconciliationDecision(
      caseId: testCaseId,
      reconciliationId: staleRequestId,
      decision: 'Rejected',
      reason: 'Case state changed after recommendation',
      reviewedBy: 'Synthetic Test Reviewer',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: staleSourceId,
      status: 'Disputed',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    await db.update(
      'cases',
      {'hearingDate': '30/12/2026'},
      where: 'id = ?',
      whereArgs: [testCaseId],
    );

    final crossCaseSourceId = await service.registerDataSource(
      caseId: testCaseId,
      sourceType: 'Document',
      sourceName: 'Synthetic Cross Case Test',
      fieldName: 'nextHearingDate',
      fieldValue: '25/01/2027',
      sourceReference: 'TEST-CROSS-001',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: crossCaseSourceId,
      status: 'Verified',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    final crossCaseRequestId = await service.createReconciliationRequest(
      caseId: testCaseId,
      selectedSourceId: crossCaseSourceId,
    );

    secondTestCaseId = await db.insert('cases', {
      'caseNumber':
          'TEST-RECON-SECOND-${DateTime.now().millisecondsSinceEpoch}',
      'clientName': 'Second Synthetic Client',
      'courtName': 'Synthetic Test Court',
      'hearingDate': '18/02/2027',
      'status': 'Ongoing',
    });

    debugPrint('Second synthetic case ID: $secondTestCaseId');

    bool crossCaseApprovalBlocked = false;

    try {
      await service.approveReconciliation(
        caseId: secondTestCaseId,
        reconciliationId: crossCaseRequestId,
        reason: 'Cross-case safety test',
        reviewedBy: 'Synthetic Test Reviewer',
      );
    } on StateError catch (error) {
      crossCaseApprovalBlocked =
          error.message == 'Reconciliation request not found for this case.';
    }

    final secondCaseState = await service.buildCaseState(secondTestCaseId);

    if (secondCaseState['hearingInformation']['nextHearingDate'] !=
        '18/02/2027') {
      throw StateError('Second case information was modified.');
    }

    debugPrint('Second case hearing date preserved: true');

    final crossCaseState = await service.buildCaseState(testCaseId);

    final crossCaseSnapshot = await service.getLatestSnapshot(testCaseId);

    final crossCaseHistory = await service.getReconciliationHistory(testCaseId);

    final crossCaseRequest = crossCaseHistory.firstWhere(
      (item) => item['id'] == crossCaseRequestId,
    );

    if (!crossCaseApprovalBlocked ||
        crossCaseState['hearingInformation']['nextHearingDate'] !=
            '30/12/2026' ||
        crossCaseSnapshot?['stateVersion'] != 2 ||
        crossCaseRequest['decisionStatus'] != 'Pending') {
      throw StateError('Cross-case safety test failed.');
    }

    debugPrint('Incorrect case approval blocked: true');
    debugPrint('Existing hearing date preserved: true');
    debugPrint('Request remains pending: true');
    debugPrint('Cross-case safety test: PASS');

    await service.recordReconciliationDecision(
      caseId: testCaseId,
      reconciliationId: crossCaseRequestId,
      decision: 'Rejected',
      reason: 'Synthetic cross-case test completed',
      reviewedBy: 'Synthetic Test Reviewer',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: crossCaseSourceId,
      status: 'Disputed',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    final rollbackSourceId = await service.registerDataSource(
      caseId: testCaseId,
      sourceType: 'Document',
      sourceName: 'Synthetic Rollback Test',
      fieldName: 'nextHearingDate',
      fieldValue: '28/01/2027',
      sourceReference: 'TEST-ROLLBACK-001',
    );

    await service.updateSourceVerification(
      caseId: testCaseId,
      sourceId: rollbackSourceId,
      status: 'Verified',
      verifiedBy: 'Synthetic Test Reviewer',
    );

    final rollbackRequestId = await service.createReconciliationRequest(
      caseId: testCaseId,
      selectedSourceId: rollbackSourceId,
    );

    await db.update(
      'judicial_twins',
      {'twinVersion': 3},
      where: 'id = ?',
      whereArgs: [twinId],
    );

    bool rollbackFailureDetected = false;

    try {
      await service.approveReconciliation(
        caseId: testCaseId,
        reconciliationId: rollbackRequestId,
        reason: 'Synthetic rollback verification',
        reviewedBy: 'Synthetic Test Reviewer',
      );
    } catch (error) {
      rollbackFailureDetected = error.toString().contains(
        'Unable to update Judicial Twin.',
      );
    } finally {
      await db.update(
        'judicial_twins',
        {'twinVersion': 2},
        where: 'id = ?',
        whereArgs: [twinId],
      );
    }

    final rollbackState = await service.buildCaseState(testCaseId);

    final rollbackTimeline = await service.getCaseTimeline(testCaseId);

    final rollbackSnapshot = await service.getLatestSnapshot(testCaseId);

    final rollbackHistory = await service.getReconciliationHistory(testCaseId);

    final rollbackRequest = rollbackHistory.firstWhere(
      (item) => item['id'] == rollbackRequestId,
    );

    if (!rollbackFailureDetected ||
        rollbackState['hearingInformation']['nextHearingDate'] !=
            '30/12/2026' ||
        rollbackTimeline.length != 2 ||
        rollbackSnapshot?['stateVersion'] != 2 ||
        rollbackRequest['decisionStatus'] != 'Pending' ||
        rollbackRequest['appliedAt'] != null) {
      throw StateError('Transaction rollback test failed.');
    }

    debugPrint('Simulated database failure detected: true');
    debugPrint('Hearing date rolled back: true');
    debugPrint('Judicial event rolled back: true');
    debugPrint('Snapshot version preserved: true');
    debugPrint('Request remains pending: true');
    debugPrint('Transaction rollback test: PASS');

    final integrity = await db.rawQuery('PRAGMA integrity_check');

    final foreignKeyViolations = await db.rawQuery('PRAGMA foreign_key_check');

    debugPrint('Database integrity: $integrity');
    debugPrint('Foreign key violations: ${foreignKeyViolations.length}');

    if (integrity.length != 1 ||
        integrity.first['integrity_check'] != 'ok' ||
        foreignKeyViolations.isNotEmpty) {
      throw StateError('Database integrity test failed.');
    }

    debugPrint('Database integrity test: PASS');
    debugPrint('===== ALL SAFETY TESTS PASSED =====');
  } finally {
    if (secondTestCaseId != null) {
      await db.delete('cases', where: 'id = ?', whereArgs: [secondTestCaseId]);

      debugPrint('Second synthetic case removed.');
    }

    if (testCaseId != null) {
      final caseId = testCaseId;

      await db.transaction((txn) async {
        final twins = await txn.query(
          'judicial_twins',
          where: 'caseId = ?',
          whereArgs: [caseId],
        );

        for (final twin in twins) {
          final twinId = twin['id'];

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

        await txn.delete('cases', where: 'id = ?', whereArgs: [caseId]);
      });

      debugPrint('Synthetic test data removed.');
    }
  }

  final finalIntegrity = await db.rawQuery('PRAGMA integrity_check');

  final finalForeignKeys = await db.rawQuery('PRAGMA foreign_key_check');

  final remainingTestCases = await db.query(
    'cases',
    where: 'caseNumber LIKE ?',
    whereArgs: ['TEST-RECON-%'],
  );

  debugPrint('===== POST-CLEANUP VERIFICATION =====');
  debugPrint('Database integrity: $finalIntegrity');
  debugPrint('Foreign key violations: ${finalForeignKeys.length}');
  debugPrint('Remaining synthetic cases: ${remainingTestCases.length}');

  if (finalIntegrity.length != 1 ||
      finalIntegrity.first['integrity_check'] != 'ok' ||
      finalForeignKeys.isNotEmpty ||
      remainingTestCases.isNotEmpty) {
    throw StateError('Post-cleanup verification failed.');
  }

  debugPrint('Post-cleanup verification: PASS');

  debugPrint('===== TEST COMPLETE =====');
}
