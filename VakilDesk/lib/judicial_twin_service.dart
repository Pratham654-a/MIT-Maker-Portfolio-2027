import 'fee_balance.dart';
import 'app_config.dart';
import 'ecourts/services/case_directory.dart';
import 'ecourts/policies/hearing_aware_refresh_policy.dart';
import 'ecourts/models/judicial_case_record.dart';

import 'package:flutter/foundation.dart' show mapEquals, listEquals;

import 'database_helper.dart';
import 'judicial_sync_service.dart';

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

part 'judicial_workspace.dart';

class JudicialTwinService {
  JudicialTwinService._();

  static final JudicialTwinService instance = JudicialTwinService._();

  Future<Map<String, dynamic>> buildCaseState(int caseId) async {
    final db = await DatabaseHelper.instance.database;

    return await db.transaction((txn) => _buildCaseState(txn, caseId));
  }

  Future<Map<String, dynamic>> _buildCaseState(
    DatabaseExecutor txn,
    int caseId,
  ) async {
    final cases = await txn.query(
      'cases',
      where: 'id = ?',
      whereArgs: [caseId],
      limit: 1,
    );

    if (cases.isEmpty) {
      throw StateError('Case not found: $caseId');
    }

    final caseData = cases.first;
    final clientId = caseData['clientId'];

    Map<String, dynamic>? clientInformation;

    if (clientId != null) {
      final clients = await txn.query(
        'clients',
        columns: ['id', 'name'],
        where: 'id = ?',
        whereArgs: [clientId],
        limit: 1,
      );

      if (clients.isNotEmpty) {
        final client = clients.first;

        clientInformation = {'clientId': client['id'], 'name': client['name']};
      }
    }
    final documents = await txn.query(
      'documents',
      columns: ['id', 'name', 'category', 'addedAt'],
      where: 'caseId = ?',
      whereArgs: [caseId],
      orderBy: 'id ASC',
    );

    final documentInformation = documents.map((document) {
      return <String, dynamic>{
        'documentId': document['id'],
        'name': document['name'],
        'category': document['category'],
        'addedAt': document['addedAt'],
      };
    }).toList();
    final diaryTable = await txn.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'diary_entries' LIMIT 1",
    );
    final diaryEntries = diaryTable.isEmpty
        ? <Map<String, Object?>>[]
        : await txn.query(
            'diary_entries',
            columns: ['id', 'hearingDate', 'notes', 'taskId', 'createdAt'],
            where: 'caseId = ?',
            whereArgs: [caseId],
            orderBy: 'id ASC',
          );
    final diaryInformation = diaryEntries.map((entry) {
      return <String, dynamic>{
        'diaryEntryId': entry['id'],
        'hearingDate': entry['hearingDate'],
        'notes': entry['notes'],
        'taskId': entry['taskId'],
        'createdAt': entry['createdAt'],
      };
    }).toList();
    final tasks = await txn.query(
      'tasks',
      where: 'caseId = ?',
      whereArgs: [caseId],
      orderBy: 'id ASC',
    );

    final taskInformation = tasks.map((task) {
      return <String, dynamic>{
        'taskId': task['id'],
        'title': task['title'],
        'dueDate': task['dueDate'],
        'priority': task['priority'],
        'status': task['status'],
        'createdAt': task['createdAt'],
        'completedAt': task['completedAt'],
      };
    }).toList();

    final pendingTasks = tasks
        .where((task) => task['status'] == 'Pending')
        .length;

    final completedTasks = tasks
        .where((task) => task['status'] == 'Completed')
        .length;
    final financialRecords = await txn.rawQuery(
      '''
  SELECT
    COUNT(fees.id) AS totalFeeRecords,
    ${FeeBalance.sqlTotals}
  FROM fees
  LEFT JOIN (
    SELECT feeId, SUM(amount) AS paidAmount
    FROM payments
    GROUP BY feeId
  ) AS paymentTotals
    ON paymentTotals.feeId = fees.id
  WHERE fees.caseId = ?
''',
      [caseId],
    );

    final financialData = financialRecords.first;

    final totalFeeRecords = (financialData['totalFeeRecords'] as num).toInt();

    final totalFees = (financialData['totalFees'] as num).toInt();

    final totalReceived = (financialData['totalReceived'] as num).toInt();

    final totalOutstanding = financialData['totalOutstanding'] as int;

    final collectionRate = totalFees > 0
        ? (totalReceived / totalFees) * 100
        : 0.0;
    final state = <String, dynamic>{
      'schemaVersion': 2,
      'caseId': caseId,
      'caseInformation': {
        'caseNumber': caseData['caseNumber'],
        'clientId': caseData['clientId'],
        'clientName': caseData['clientName'],
        'courtName': caseData['courtName'],
        'caseType': caseData['caseType'],
        'caseYear': caseData['caseYear'],
        'cnrNumber': caseData['cnrNumber'],
        'status': caseData['status'],
        'archivedAt': caseData['archivedAt'],
      },
      'hearingInformation': {'nextHearingDate': caseData['hearingDate']},
      'clientInformation': clientInformation,
      'documentInformation': {
        'totalDocuments': documentInformation.length,
        'documents': documentInformation,
      },
      'taskInformation': {
        'totalTasks': taskInformation.length,
        'pendingTasks': pendingTasks,
        'completedTasks': completedTasks,
        'tasks': taskInformation,
      },
      'diaryInformation': {
        'totalEntries': diaryInformation.length,
        'entries': diaryInformation,
      },
      'financialInformation': {
        'currency': 'INR',
        'amountUnit': 'paise',
        'totalFeeRecords': totalFeeRecords,
        'totalFees': totalFees,
        'totalReceived': totalReceived,
        'totalOutstanding': totalOutstanding,
        'totalOverpayments': financialData['totalOverpayments'],
        'netBalance': financialData['netBalance'],
        'collectionRate': collectionRate,
      },
    };

    _validateState(state);

    return state;
  }

  Future<int> initializeTwin(int caseId) async {
    final db = await DatabaseHelper.instance.database;

    return await db.transaction(
      (txn) => initializeTwinInTransaction(txn, caseId),
    );
  }

  Future<int> initializeTwinInTransaction(
    DatabaseExecutor txn,
    int caseId,
  ) async {
    final existingTwins = await txn.query(
      'judicial_twins',
      where: 'caseId = ?',
      whereArgs: [caseId],
      limit: 1,
    );

    if (existingTwins.isNotEmpty) {
      return existingTwins.first['id'] as int;
    }

    final state = await _buildCaseState(txn, caseId);
    final stateJson = jsonEncode(state);
    final now = DateTime.now().toUtc().toIso8601String();

    final twinId = await txn.insert('judicial_twins', {
      'caseId': caseId,
      'twinVersion': 1,
      'syncStatus': 'LocalOnly',
      'createdAt': now,
      'updatedAt': now,
    });

    final eventId = await txn.insert('judicial_events', {
      'twinId': twinId,
      'eventType': 'TWIN_INITIALIZED',
      'title': 'Judicial Digital Twin initialized',
      'description': 'Initial state captured from existing local records.',
      'sourceType': 'Local',
      'eventTime': now,
      'recordedAt': now,
      'verificationStatus': 'Unverified',
    });

    await txn.insert('judicial_state_snapshots', {
      'twinId': twinId,
      'stateVersion': 1,
      'stateData': stateJson,
      'changeSummary': 'Initial case state captured',
      'sourceType': 'Local',
      'triggerEventId': eventId,
      'createdAt': now,
    });

    return twinId;
  }

  Future<List<Map<String, dynamic>>> getCaseTimeline(int caseId) async {
    final db = await DatabaseHelper.instance.database;

    return await db.rawQuery(
      '''
    SELECT
      e.id,
      e.twinId,
      e.eventType,
      e.title,
      e.description,
      e.previousState,
      e.newState,
      e.sourceType,
      e.sourceReference,
      e.eventTime,
      e.recordedAt,
      e.verificationStatus
    FROM judicial_events e
    INNER JOIN judicial_twins t
      ON e.twinId = t.id
    WHERE t.caseId = ?
    ORDER BY e.eventTime ASC, e.id ASC
    ''',
      [caseId],
    );
  }

  Future<List<Map<String, dynamic>>> getCaseSnapshots(int caseId) async {
    final db = await DatabaseHelper.instance.database;

    return await db.rawQuery(
      '''
      SELECT
        s.id,
        s.twinId,
        s.stateVersion,
        s.stateData,
        s.changeSummary,
        s.sourceType,
        s.triggerEventId,
        s.createdAt
      FROM judicial_state_snapshots s
      INNER JOIN judicial_twins t
        ON s.twinId = t.id
      WHERE t.caseId = ?
      ORDER BY s.stateVersion DESC
      ''',
      [caseId],
    );
  }

  Future<Map<String, dynamic>?> getLatestSnapshot(int caseId) async {
    final db = await DatabaseHelper.instance.database;

    final snapshots = await db.rawQuery(
      '''
    SELECT s.*
    FROM judicial_state_snapshots s
    INNER JOIN judicial_twins t
      ON s.twinId = t.id
    WHERE t.caseId = ?
    ORDER BY s.stateVersion DESC
    LIMIT 1
    ''',
      [caseId],
    );

    if (snapshots.isEmpty) {
      return null;
    }

    return Map<String, dynamic>.from(snapshots.first);
  }

  static const _optionalCaseFields = ['caseType', 'caseYear', 'cnrNumber'];

  // Compare live state against a V1 snapshot without rewriting history.
  // Only absent, empty V13 additions can be ignored. Keep real differences
  // visible to both the event timeline and the stale-approval guard.
  Map<String, dynamic> _forSnapshotComparison(
    Map<String, dynamic> previous,
    Map<String, dynamic> current,
  ) {
    if (previous['schemaVersion'] != 1 || current['schemaVersion'] != 2) {
      return current;
    }
    final result = Map.of(current)..['schemaVersion'] = 1;
    final oldCase = previous['caseInformation'];
    final liveCase = current['caseInformation'];
    if (oldCase is Map && liveCase is Map) {
      final projected = Map.of(liveCase);
      for (final field in _optionalCaseFields) {
        if (liveCase[field] == null && !oldCase.containsKey(field)) {
          projected.remove(field);
        }
      }
      result['caseInformation'] = projected;
    }
    final diary = current['diaryInformation'];
    if (!previous.containsKey('diaryInformation') &&
        diary is Map &&
        diary['totalEntries'] == 0 &&
        (diary['entries'] as List).isEmpty) {
      result.remove('diaryInformation');
    }
    return result;
  }

  List<Map<String, dynamic>> _detectStateChanges(
    Map<String, dynamic> previousState,
    Map<String, dynamic> currentState,
  ) {
    final changes = <Map<String, dynamic>>[];

    final sections = <String, String>{
      'caseInformation': 'CASE_UPDATED',
      'hearingInformation': 'HEARING_UPDATED',
      'clientInformation': 'CLIENT_UPDATED',
      'documentInformation': 'DOCUMENTS_UPDATED',
      'taskInformation': 'TASKS_UPDATED',
      'diaryInformation': 'DIARY_ENTRIES_UPDATED',
      'financialInformation': 'FINANCES_UPDATED',
    };

    final comparable = _forSnapshotComparison(previousState, currentState);
    for (final entry in sections.entries) {
      final previous = previousState[entry.key];
      final current = currentState[entry.key];

      // Avoid a synthetic finance event when only the snapshot format changed.
      if (entry.key == 'financialInformation' &&
          previous is Map &&
          current is Map &&
          !previous.containsKey('totalOverpayments')) {
        final legacy = Map.of(current)
          ..remove('totalOverpayments')
          ..remove('netBalance');
        legacy['totalOutstanding'] = current['netBalance'];
        if (jsonEncode(previous) == jsonEncode(legacy)) continue;
      }
      if (jsonEncode(previous) != jsonEncode(comparable[entry.key])) {
        var eventType = entry.value;

        if (entry.key == 'caseInformation' &&
            previous is Map &&
            current is Map) {
          final wasArchived = previous['archivedAt'] != null;
          final isArchived = current['archivedAt'] != null;

          if (!wasArchived && isArchived) {
            eventType = 'CASE_ARCHIVED';
          } else if (wasArchived && !isArchived) {
            eventType = 'CASE_RESTORED';
          }
        }

        changes.add({
          'section': entry.key,
          'eventType': eventType,
          'previousState': previous,
          'newState': current,
        });
      }
    }

    return changes;
  }

  Future<int> _recordStateChange(
    DatabaseExecutor txn,
    int twinId,
    Map<String, dynamic> change,
    String timestamp,
  ) async {
    final eventType = change['eventType'] as String;

    final titles = <String, String>{
      'CASE_UPDATED': 'Case details updated',
      'CASE_ARCHIVED': 'Case archived',
      'CASE_RESTORED': 'Case restored',
      'HEARING_UPDATED': 'Hearing information updated',
      'CLIENT_UPDATED': 'Client information updated',
      'DOCUMENTS_UPDATED': 'Case documents updated',
      'TASKS_UPDATED': 'Case tasks updated',
      'DIARY_ENTRIES_UPDATED': 'Approved diary information updated',
      'FINANCES_UPDATED': 'Financial information updated',
    };

    return await txn.insert('judicial_events', {
      'twinId': twinId,
      'eventType': eventType,
      'title': titles[eventType] ?? 'Case state updated',
      'description': 'Change detected in ${change['section']}',
      'previousState': jsonEncode(change['previousState']),
      'newState': jsonEncode(change['newState']),
      'sourceType': 'Local',
      'eventTime': timestamp,
      'recordedAt': timestamp,
      'verificationStatus': 'Unverified',
    });
  }

  Future<int> refreshTwinState(int caseId) async {
    final db = await DatabaseHelper.instance.database;

    return await db.transaction(
      (txn) => refreshTwinStateInTransaction(txn, caseId),
    );
  }

  Future<int> refreshTwinStateInTransaction(
    DatabaseExecutor txn,
    int caseId,
  ) async {
    final twinId = await initializeTwinInTransaction(txn, caseId);

    final snapshots = await txn.query(
      'judicial_state_snapshots',
      where: 'twinId = ?',
      whereArgs: [twinId],
      orderBy: 'stateVersion DESC',
      limit: 1,
    );

    if (snapshots.isEmpty) {
      throw StateError('No previous snapshot found');
    }

    final latestSnapshot = snapshots.first;

    final previousState = jsonDecode(
      latestSnapshot['stateData'] as String,
    ) as Map<String, dynamic>;

    final currentState = await _buildCaseState(txn, caseId);

    final changes = _detectStateChanges(previousState, currentState);

    if (changes.isEmpty) {
      return 0;
    }

    final now = DateTime.now().toUtc().toIso8601String();

    final nextVersion = (latestSnapshot['stateVersion'] as int) + 1;

    int? lastEventId;

    for (final change in changes) {
      lastEventId = await _recordStateChange(txn, twinId, change, now);
    }

    await txn.insert('judicial_state_snapshots', {
      'twinId': twinId,
      'stateVersion': nextVersion,
      'stateData': jsonEncode(currentState),
      'changeSummary': '${changes.length} state section(s) updated',
      'sourceType': 'Local',
      'triggerEventId': lastEventId,
      'createdAt': now,
    });

    final updated = await txn.update(
      'judicial_twins',
      {'twinVersion': nextVersion, 'updatedAt': now},
      where: 'id = ? AND twinVersion = ?',
      whereArgs: [twinId, latestSnapshot['stateVersion']],
    );

    if (updated != 1) {
      throw StateError('Twin version mismatch');
    }

    return changes.length;
  }

  static const _activeEvidence =
      '''
    (s.sourceType != '$syncSource' OR s.sourceReference = (
      SELECT e.sourceReference FROM judicial_events e
      WHERE e.twinId = s.twinId AND e.eventType = '$syncEvent'
      ORDER BY e.id DESC LIMIT 1
    ))
  ''';

  Future<List<Map<String, dynamic>>> getCaseDataSources(
    int caseId, {
    bool activeOnly = false,
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await DatabaseHelper.instance.database;

    final sources = await db.rawQuery(
      '''
    SELECT
      s.id,
      s.twinId,
      s.sourceType,
      s.sourceName,
      s.sourceReference,
      s.fieldName,
      s.fieldValue,
      s.verificationStatus,
      s.observedAt,
      s.recordedAt,
      s.verifiedAt,
      s.verifiedBy
    FROM judicial_data_sources s
    INNER JOIN judicial_twins t
      ON s.twinId = t.id
    WHERE t.caseId = ?
    ${activeOnly ? 'AND $_activeEvidence' : ''}
    ORDER BY s.recordedAt DESC, s.id DESC
    ''',
      [caseId],
    );
    if (!activeOnly) return sources;

    // Only the latest local CNR observation can represent the current case.
    // A legacy writer may have cleared the field without recording a null.
    bool localCnr(Map<String, Object?> row) =>
        row['fieldName'] == 'cnrNumber' &&
        row['sourceType'] == 'Local' &&
        row['sourceName'] == 'Local case database' &&
        row['sourceReference'] == 'cases/$caseId';

    final observations = sources.where(localCnr);
    if (observations.isEmpty) return sources;
    final latest = observations.reduce(
      (a, b) => (a['id'] as int) > (b['id'] as int) ? a : b,
    );
    final row = (await db.query(
      'cases',
      where: 'id = ?',
      whereArgs: [caseId],
      limit: 1,
    )).single;
    final current = comparisonValue(
      'cnrNumber',
      row['cnrNumber'] as String? ?? '',
    );
    final observed = comparisonValue(
      'cnrNumber',
      latest['fieldValue'] as String? ?? '',
    );
    return sources.where((source) {
      if (!localCnr(source)) return true;
      return source['id'] == latest['id'] &&
          current.isNotEmpty &&
          observed == current;
    }).toList();
  }

  Future<int> registerDataSource({
    required int caseId,
    required String sourceType,
    required String sourceName,
    required String fieldName,
    required String? fieldValue,
    String? sourceReference,
    DateTime? observedAt,
  }) async {
    if (sourceType.trim().isEmpty ||
        sourceName.trim().isEmpty ||
        fieldName.trim().isEmpty) {
      throw ArgumentError('Source details cannot be empty');
    }

    final twinId = await initializeTwin(caseId);

    final db = await DatabaseHelper.instance.database;

    final now = DateTime.now().toUtc().toIso8601String();

    return await db.insert('judicial_data_sources', {
      'twinId': twinId,
      'sourceType': sourceType.trim(),
      'sourceName': sourceName.trim(),
      'sourceReference': sourceReference,
      'fieldName': fieldName.trim(),
      'fieldValue': fieldValue,
      'verificationStatus': 'Unverified',
      'observedAt': observedAt?.toUtc().toIso8601String(),
      'recordedAt': now,
    });
  }

  Future<int> captureLocalProvenance(int caseId) async {
    final db = await DatabaseHelper.instance.database;

    return await db.transaction(
      (txn) => captureLocalProvenanceInTransaction(txn, caseId),
    );
  }

  Future<int> captureLocalProvenanceInTransaction(
    DatabaseExecutor txn,
    int caseId,
  ) async {
    final twinId = await initializeTwinInTransaction(txn, caseId);

    final state = await _buildCaseState(txn, caseId);

    final caseInfo = state['caseInformation'] as Map<String, dynamic>;

    final hearingInfo = state['hearingInformation'] as Map<String, dynamic>;

    final fields = <String, dynamic>{
      'caseNumber': caseInfo['caseNumber'],
      'clientName': caseInfo['clientName'],
      'courtName': caseInfo['courtName'],
      'status': caseInfo['status'],
      'nextHearingDate': hearingInfo['nextHearingDate'],
      for (final field in _optionalCaseFields) field: caseInfo[field],
    };

    final now = DateTime.now().toUtc().toIso8601String();

    int insertedCount = 0;

    for (final field in fields.entries) {
      final optional = _optionalCaseFields.contains(field.key);
      final raw = field.value?.toString();
      final value = optional && (raw == null || raw.trim().isEmpty)
          ? null
          : raw;

      final existing = await txn.query(
        'judicial_data_sources',
        where: '''
          twinId = ? AND
          sourceType = ? AND
          sourceName = ? AND
          sourceReference = ? AND
          fieldName = ?
        ''',
        whereArgs: [
          twinId,
          'Local',
          'Local case database',
          'cases/$caseId',
          field.key,
        ],
        orderBy: 'id DESC',
        limit: 1,
      );

      // Skip absent metadata until first populated. A later clear supersedes
      // the last observation exactly once, without deleting historical evidence.
      if (optional && value == null && existing.isEmpty) continue;
      if (existing.isNotEmpty && existing.first['fieldValue'] == value) {
        continue;
      }

      await txn.insert('judicial_data_sources', {
        'twinId': twinId,
        'sourceType': 'Local',
        'sourceName': 'Local case database',
        'sourceReference': 'cases/$caseId',
        'fieldName': field.key,
        'fieldValue': value,
        'verificationStatus': 'Unverified',
        'observedAt': now,
        'recordedAt': now,
      });

      insertedCount++;
    }

    return insertedCount;
  }

  Future<void> updateSourceVerification({
    required int caseId,
    required int sourceId,
    required String status,
    required String verifiedBy,
  }) async {
    const allowedStatuses = {'Unverified', 'Verified', 'Disputed'};

    if (!allowedStatuses.contains(status)) {
      throw ArgumentError('Invalid verification status');
    }

    if (verifiedBy.trim().isEmpty) {
      throw ArgumentError('Reviewer identity is required');
    }

    final db = await DatabaseHelper.instance.database;

    final now = DateTime.now().toUtc().toIso8601String();

    final updated = await db.update(
      'judicial_data_sources',
      {
        'verificationStatus': status,
        'verifiedAt': status == 'Unverified' ? null : now,
        'verifiedBy': status == 'Unverified' ? null : verifiedBy.trim(),
      },
      where: '''
      id = ? AND twinId IN (
        SELECT id FROM judicial_twins
        WHERE caseId = ?
      )
    ''',
      whereArgs: [sourceId, caseId],
    );

    if (updated != 1) {
      throw StateError('Data source not found for this case');
    }
  }

  Future<List<Map<String, dynamic>>> detectSourceConflicts(
    int caseId, {
    DatabaseExecutor? executor,
  }) async {
    final sources = await getCaseDataSources(
      caseId,
      activeOnly: true,
      executor: executor,
    );

    final latestSources = <String, Map<String, dynamic>>{};

    for (final source in sources) {
      final key = jsonEncode([
        source['fieldName'],
        source['sourceType'],
        source['sourceName'],
        source['sourceReference'],
      ]);

      latestSources.putIfAbsent(key, () => source);
    }

    final grouped = <String, List<Map<String, dynamic>>>{};

    for (final source in latestSources.values) {
      final fieldName = source['fieldName'] as String;

      grouped.putIfAbsent(fieldName, () => []).add(source);
    }

    final conflicts = <Map<String, dynamic>>[];

    for (final entry in grouped.entries) {
      final values = entry.value
          .map((source) => source['fieldValue'])
          .whereType<String>()
          .where((value) => value.trim().isNotEmpty)
          .map((value) => comparisonValue(entry.key, value))
          .toSet();

      if (values.length > 1) {
        conflicts.add({
          'fieldName': entry.key,
          'conflictingValues': values.toList(),
          'sources': entry.value,
          'status': 'Conflict',
        });
      }
    }

    return conflicts;
  }

  Map<String, dynamic> assessSourceReliability(Map<String, dynamic> source) {
    final verificationStatus =
        source['verificationStatus']?.toString() ?? 'Unverified';

    final sourceType = source['sourceType']?.toString() ?? 'Unknown';

    final sourceName = source['sourceName']?.toString() ?? 'Unknown';

    final hasReference =
        source['sourceReference']?.toString().trim().isNotEmpty ?? false;

    final hasReviewer =
        source['verifiedBy']?.toString().trim().isNotEmpty ?? false;

    final hasVerificationTime =
        DateTime.tryParse(source['verifiedAt']?.toString() ?? '') != null;

    String reliabilityLevel;
    String reason;

    if (verificationStatus == 'Disputed') {
      reliabilityLevel = 'Disputed';
      reason = 'Source requires further investigation.';
    } else if (verificationStatus == 'Verified' &&
        hasReviewer &&
        hasVerificationTime) {
      reliabilityLevel = 'LocallyReviewed';
      reason = 'Source has a recorded manual review.';
    } else {
      reliabilityLevel = 'Unconfirmed';
      reason = 'Source requires verification.';
    }

    return {
      'sourceId': source['id'],
      'sourceType': sourceType,
      'sourceName': sourceName,
      'verificationStatus': verificationStatus,
      'reliabilityLevel': reliabilityLevel,
      'hasReference': hasReference,
      'hasReviewer': hasReviewer,
      'hasVerificationTime': hasVerificationTime,
      'authorityConfirmed': false,
      'eligibleForReview': verificationStatus != 'Disputed',
      'requiresHumanReview': true,
      'reason': reason,
    };
  }

  Future<List<Map<String, dynamic>>> compareConflictingSources(
    int caseId,
  ) async {
    final conflicts = await detectSourceConflicts(caseId);

    final comparisons = <Map<String, dynamic>>[];

    for (final conflict in conflicts) {
      final sources = conflict['sources'] as List<Map<String, dynamic>>;

      final evaluatedSources = <Map<String, dynamic>>[];

      int reviewedCount = 0;
      int unconfirmedCount = 0;
      int disputedCount = 0;

      for (final source in sources) {
        final assessment = assessSourceReliability(source);

        switch (assessment['reliabilityLevel']) {
          case 'LocallyReviewed':
            reviewedCount++;
            break;
          case 'Disputed':
            disputedCount++;
            break;
          default:
            unconfirmedCount++;
        }

        evaluatedSources.add({...source, 'reliabilityAssessment': assessment});
      }

      comparisons.add({
        'caseId': caseId,
        'fieldName': conflict['fieldName'],
        'conflictingValues': conflict['conflictingValues'],
        'totalSources': sources.length,
        'reviewedSources': reviewedCount,
        'unconfirmedSources': unconfirmedCount,
        'disputedSources': disputedCount,
        'sources': evaluatedSources,
        'status': 'RequiresReview',
        'requiresHumanReview': true,
        'automaticResolutionAllowed': false,
      });
    }

    return comparisons;
  }

  Future<List<Map<String, dynamic>>> generateRecommendations(int caseId) async {
    final conflicts = await compareConflictingSources(caseId);
    final state = await buildCaseState(caseId);

    final recommendations = <Map<String, dynamic>>[];

    for (final conflict in conflicts) {
      final fieldName = conflict['fieldName'] as String;

      final sources = conflict['sources'] as List<Map<String, dynamic>>;

      final supportedField = fieldName == 'nextHearingDate';

      final currentValue = supportedField
          ? state['hearingInformation']['nextHearingDate']
          : null;

      final reviewedSources = sources.where((source) {
        final assessment =
            source['reliabilityAssessment'] as Map<String, dynamic>;

        return assessment['reliabilityLevel'] == 'LocallyReviewed';
      }).toList();

      final hasInvalidReviewedDate =
          supportedField &&
          reviewedSources.any((source) {
            final value = source['fieldValue'];

            return value is! String || !_isValidHearingDate(value);
          });

      final candidateValues = reviewedSources
          .map((source) => source['fieldValue'])
          .toSet();

      final candidates = reviewedSources.where((source) {
        final value = source['fieldValue'];

        return value is String &&
            _isValidHearingDate(value) &&
            value != currentValue;
      }).toList();

      String recommendationType = 'ManualInvestigation';

      String reason = 'Conflicting information requires manual investigation.';

      dynamic proposedValue;
      int? selectedSourceId;

      if (!supportedField) {
        reason = 'This field is not supported for reconciliation updates.';
      } else if (hasInvalidReviewedDate) {
        reason = 'Reviewed evidence contains an invalid hearing date.';
      } else if (candidateValues.length > 1) {
        reason = 'Multiple reviewed sources disagree. Further investigation is required.';
      } else if (candidateValues.length == 1 && candidates.isNotEmpty) {
        proposedValue = candidates.first['fieldValue'];
        selectedSourceId = candidates.first['id'] as int;

        recommendationType = 'ReviewProposedCorrection';

        reason = 'Consistent locally reviewed evidence supports an alternative hearing date. Verify the supporting evidence before approval.';
      } else {
        reason = 'No eligible alternative hearing date found. Manual investigation is required.';
      }

      recommendations.add({
        'caseId': caseId,
        'fieldName': fieldName,
        'currentValue': currentValue,
        'proposedValue': proposedValue,
        'selectedSourceId': selectedSourceId,
        'recommendationType': recommendationType,
        'reason': reason,
        'supportedField': supportedField,
        'requiresHumanApproval': true,
        'authorityConfirmed': false,
        'automaticUpdateAllowed': false,
        'status': 'PendingReview',
        'supportingSources': sources,
      });
    }

    return recommendations;
  }

  Future<int> createReconciliationRequest({
    required int caseId,
    required int selectedSourceId,
  }) async {
    final recommendations = await generateRecommendations(caseId);

    final matches = recommendations
        .where(
          (item) =>
              item['selectedSourceId'] == selectedSourceId &&
              item['recommendationType'] == 'ReviewProposedCorrection',
        )
        .toList();

    if (matches.length != 1) {
      throw StateError('No eligible correction recommendation found.');
    }

    final recommendation = matches.first;

    final twinId = await initializeTwin(caseId);
    final db = await DatabaseHelper.instance.database;

    return await db.transaction((txn) async {
      final sources = await txn.query(
        'judicial_data_sources',
        where: 'id = ? AND twinId = ? AND fieldName = ?',
        whereArgs: [selectedSourceId, twinId, recommendation['fieldName']],
      );

      if (sources.length != 1) {
        throw StateError('Invalid reconciliation source.');
      }

      final source = sources.first;
      final assessment = assessSourceReliability(source);

      if (assessment['reliabilityLevel'] != 'LocallyReviewed' ||
          source['fieldValue'] != recommendation['proposedValue']) {
        throw StateError('Source is no longer eligible for reconciliation.');
      }

      final state = await _buildCaseState(txn, caseId);

      final currentValue = state['hearingInformation']['nextHearingDate'];

      if (currentValue != recommendation['currentValue']) {
        throw StateError('Case state has changed. Refresh recommendations.');
      }

      await _validateReconciliationSource(txn, twinId, {
        'fieldName': recommendation['fieldName'],
        'proposedValue': recommendation['proposedValue'],
        'selectedSourceId': selectedSourceId,
      });

      final existing = await txn.query(
        'judicial_reconciliations',
        where: '''
          twinId = ?
          AND fieldName = ?
          AND selectedSourceId = ?
          AND previousValue IS ?
          AND proposedValue IS ?
          AND decisionStatus = ?
        ''',
        whereArgs: [
          twinId,
          recommendation['fieldName'],
          selectedSourceId,
          currentValue,
          recommendation['proposedValue'],
          'Pending',
        ],
        limit: 1,
      );

      if (existing.isNotEmpty) {
        return existing.first['id'] as int;
      }

      return await txn.insert('judicial_reconciliations', {
        'twinId': twinId,
        'fieldName': recommendation['fieldName'],
        'previousValue': currentValue,
        'proposedValue': recommendation['proposedValue'],
        'selectedSourceId': selectedSourceId,
        'decisionStatus': 'Pending',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      });
    });
  }

  Future<void> recordReconciliationDecision({
    required int caseId,
    required int reconciliationId,
    required String decision,
    required String reason,
    required String reviewedBy,
  }) async {
    const allowedDecisions = {'Rejected', 'Deferred'};

    if (!allowedDecisions.contains(decision)) {
      throw ArgumentError(
        'Only rejection and deferment are currently enabled.',
      );
    }

    if (reason.trim().isEmpty) {
      throw ArgumentError('Decision reason is required.');
    }

    if (reviewedBy.trim().isEmpty) {
      throw ArgumentError('Reviewer identity is required.');
    }

    final db = await DatabaseHelper.instance.database;

    await db.transaction((txn) async {
      final requests = await txn.rawQuery(
        '''
        SELECT r.*
        FROM judicial_reconciliations r
        INNER JOIN judicial_twins t
          ON r.twinId = t.id
        WHERE r.id = ? AND t.caseId = ?
        ''',
        [reconciliationId, caseId],
      );

      if (requests.length != 1) {
        throw StateError('Reconciliation request not found for this case.');
      }

      final request = requests.first;

      if (request['decisionStatus'] != 'Pending') {
        throw StateError('Only pending requests can be reviewed.');
      }

      final now = DateTime.now().toUtc().toIso8601String();

      final updated = await txn.update(
        'judicial_reconciliations',
        {
          'decisionStatus': decision,
          'decisionReason': reason.trim(),
          'reviewedBy': reviewedBy.trim(),
          'reviewedAt': now,
        },
        where: 'id = ? AND decisionStatus = ?',
        whereArgs: [reconciliationId, 'Pending'],
      );

      if (updated != 1) {
        throw StateError('Unable to record reconciliation decision.');
      }
    });
  }

  Future<List<Map<String, dynamic>>> getReconciliationHistory(
    int caseId,
  ) async {
    final db = await DatabaseHelper.instance.database;

    return await db.rawQuery(
      '''
      SELECT
        r.id,
        r.twinId,
        t.caseId,
        r.fieldName,
        r.previousValue,
        r.proposedValue,
        r.selectedSourceId,
        r.decisionStatus,
        r.decisionReason,
        r.reviewedBy,
        r.createdAt,
        r.reviewedAt,
        r.appliedAt,
        s.sourceType,
        s.sourceName,
        s.sourceReference,
        s.verificationStatus AS sourceVerificationStatus
      FROM judicial_reconciliations r
      INNER JOIN judicial_twins t
        ON r.twinId = t.id
      LEFT JOIN judicial_data_sources s
        ON r.selectedSourceId = s.id
        AND r.twinId = s.twinId
        AND r.fieldName = s.fieldName
      WHERE t.caseId = ?
      ORDER BY r.createdAt DESC, r.id DESC
      ''',
      [caseId],
    );
  }

  Future<void> approveReconciliation({
    required int caseId,
    required int reconciliationId,
    required String reason,
    required String reviewedBy,
    Database? database,
  }) async {
    if (reason.trim().isEmpty) {
      throw ArgumentError('Approval reason is required.');
    }

    if (reviewedBy.trim().isEmpty) {
      throw ArgumentError('Reviewer identity is required.');
    }

    final db = database ?? await DatabaseHelper.instance.database;

    await db.transaction((txn) async {
      final approval = await _prepareReconciliationApproval(
        txn,
        caseId,
        reconciliationId,
      );

      final request = approval['request'] as Map<String, dynamic>;

      final twinId = approval['twinId'] as int;

      final currentState = approval['currentState'] as Map<String, dynamic>;

      final latestSnapshot = approval['latestSnapshot'] as Map<String, dynamic>;

      await _applyApprovedReconciliation(
        txn: txn,
        caseId: caseId,
        twinId: twinId,
        reconciliationId: reconciliationId,
        request: request,
        currentState: currentState,
        latestSnapshot: latestSnapshot,
        reason: reason.trim(),
        reviewedBy: reviewedBy.trim(),
      );
    });
  }

  Future<void> _applyApprovedReconciliation({
    required DatabaseExecutor txn,
    required int caseId,
    required int twinId,
    required int reconciliationId,
    required Map<String, dynamic> request,
    required Map<String, dynamic> currentState,
    required Map<String, dynamic> latestSnapshot,
    required String reason,
    required String reviewedBy,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();

    final proposedValue = request['proposedValue'] as String;

    final nextVersion = (latestSnapshot['stateVersion'] as int) + 1;

    final updatedCases = await txn.update(
      'cases',
      {'hearingDate': proposedValue},
      where: 'id = ? AND hearingDate IS ?',
      whereArgs: [caseId, request['previousValue']],
    );

    if (updatedCases != 1) {
      throw StateError('Unable to update case hearing date.');
    }

    final newState = await _buildCaseState(txn, caseId);

    final eventId = await txn.insert('judicial_events', {
      'twinId': twinId,
      'eventType': 'HEARING_RECONCILED',
      'title': 'Hearing date correction approved',
      'description': reason,
      'previousState': jsonEncode(currentState['hearingInformation']),
      'newState': jsonEncode(newState['hearingInformation']),
      'sourceType': 'Reconciliation',
      'sourceReference': 'reconciliations/$reconciliationId',
      'eventTime': now,
      'recordedAt': now,
      'verificationStatus': 'Unverified',
    });

    await txn.insert('judicial_state_snapshots', {
      'twinId': twinId,
      'stateVersion': nextVersion,
      'stateData': jsonEncode(newState),
      'changeSummary': 'Approved hearing date correction',
      'sourceType': 'Reconciliation',
      'triggerEventId': eventId,
      'createdAt': now,
    });

    final updatedTwins = await txn.update(
      'judicial_twins',
      {'twinVersion': nextVersion, 'updatedAt': now},
      where: 'id = ? AND twinVersion = ?',
      whereArgs: [twinId, latestSnapshot['stateVersion']],
    );

    if (updatedTwins != 1) {
      throw StateError('Unable to update Judicial Twin.');
    }

    await txn.insert('judicial_data_sources', {
      'twinId': twinId,
      'sourceType': 'Local',
      'sourceName': 'Local case database',
      'sourceReference': 'cases/$caseId',
      'fieldName': 'nextHearingDate',
      'fieldValue': proposedValue,
      'verificationStatus': 'Unverified',
      'observedAt': now,
      'recordedAt': now,
    });

    final updatedRequests = await txn.update(
      'judicial_reconciliations',
      {
        'decisionStatus': 'Approved',
        'decisionReason': reason,
        'reviewedBy': reviewedBy,
        'reviewedAt': now,
        'appliedAt': now,
      },
      where: '''
        id = ? AND twinId = ? AND decisionStatus = ?
      ''',
      whereArgs: [reconciliationId, twinId, 'Pending'],
    );

    if (updatedRequests != 1) {
      throw StateError('Unable to record reconciliation approval.');
    }
  }

  Future<Map<String, dynamic>> _prepareReconciliationApproval(
    DatabaseExecutor txn,
    int caseId,
    int reconciliationId, {
    bool directoryReview = false,
  }) async {
    final requests = await txn.rawQuery(
      '''
      SELECT r.*
      FROM judicial_reconciliations r
      INNER JOIN judicial_twins t
        ON r.twinId = t.id
      WHERE r.id = ? AND t.caseId = ?
      ''',
      [reconciliationId, caseId],
    );

    if (requests.length != 1) {
      throw StateError('Reconciliation request not found for this case.');
    }

    final request = requests.first;
    final twinId = request['twinId'] as int;

    final currentState = await _validateReconciliationState(
      txn,
      caseId,
      request,
    );

    await _validateReconciliationSource(
      txn,
      twinId,
      request,
      directoryReview: directoryReview,
    );

    final snapshots = await txn.query(
      'judicial_state_snapshots',
      where: 'twinId = ?',
      whereArgs: [twinId],
      orderBy: 'stateVersion DESC',
      limit: 1,
    );

    if (snapshots.isEmpty) {
      throw StateError('No existing state snapshot found.');
    }

    final snapshot = snapshots.first;

    final snapshotState =
        jsonDecode(snapshot['stateData'] as String) as Map<String, dynamic>;
    final comparable = _forSnapshotComparison(snapshotState, currentState);

    if (jsonEncode(snapshotState) != jsonEncode(comparable)) {
      throw StateError(
        'Judicial Twin state is outdated. Refresh before approval.',
      );
    }

    return {
      'request': request,
      'twinId': twinId,
      'currentState': currentState,
      'latestSnapshot': snapshot,
    };
  }

  Future<Map<String, dynamic>> _validateReconciliationState(
    DatabaseExecutor txn,
    int caseId,
    Map<String, dynamic> request,
  ) async {
    if (request['decisionStatus'] != 'Pending') {
      throw StateError('Only pending requests can be approved.');
    }

    final state = await _buildCaseState(txn, caseId);

    final hearingInfo = state['hearingInformation'] as Map<String, dynamic>;

    final currentValue = hearingInfo['nextHearingDate'];

    if (currentValue != request['previousValue']) {
      throw StateError('Case state has changed. Refresh recommendations.');
    }

    if (currentValue == request['proposedValue']) {
      throw StateError('The proposed hearing date is already applied.');
    }

    return state;
  }

  Future<void> _validateReconciliationSource(
    DatabaseExecutor txn,
    int twinId,
    Map<String, dynamic> request, {
    bool directoryReview = false,
  }) async {
    final fieldName = request['fieldName'];
    final proposedValue = request['proposedValue'];
    final selectedSourceId = request['selectedSourceId'];

    if (fieldName != 'nextHearingDate') {
      throw StateError('Unsupported reconciliation field.');
    }

    if (proposedValue is! String || !_isValidHearingDate(proposedValue)) {
      throw StateError('Invalid proposed hearing date.');
    }

    if (selectedSourceId is! int) {
      throw StateError('Supporting source is required.');
    }

    final sources = await _latestSourcesForField(
      txn,
      twinId,
      fieldName as String,
    );

    final matches = sources
        .where((source) => source['id'] == selectedSourceId)
        .toList();

    if (matches.length != 1) {
      throw StateError('Supporting source is missing or outdated.');
    }

    final selectedSource = matches.first;
    if (selectedSource['sourceName'] == SyntheticDirectory.name &&
        !directoryReview) {
      throw StateError('Review this source in the synthetic workspace.');
    }

    final assessment = assessSourceReliability(selectedSource);

    if (assessment['reliabilityLevel'] != 'LocallyReviewed') {
      throw StateError('Supporting source requires verification.');
    }

    if (selectedSource['fieldValue'] != proposedValue) {
      throw StateError('Supporting evidence has changed.');
    }

    final reviewedValues = <String>{};

    for (final source in sources) {
      final reliability = assessSourceReliability(source);

      if (reliability['reliabilityLevel'] == 'LocallyReviewed') {
        final value = source['fieldValue'];

        if (value is! String || !_isValidHearingDate(value)) {
          throw StateError('Reviewed evidence contains an invalid date.');
        }

        reviewedValues.add(value);
      }
    }

    if (reviewedValues.length != 1 || !reviewedValues.contains(proposedValue)) {
      throw StateError('Reviewed sources disagree. Further review required.');
    }
  }

  Future<List<Map<String, dynamic>>> _latestSourcesForField(
    DatabaseExecutor txn,
    int twinId,
    String fieldName,
  ) async {
    final sources = await txn.rawQuery(
      '''
      SELECT s.* FROM judicial_data_sources s
      WHERE s.twinId = ? AND s.fieldName = ? AND $_activeEvidence
      ORDER BY s.recordedAt DESC, s.id DESC
    ''',
      [twinId, fieldName],
    );

    final latestSources = <String, Map<String, dynamic>>{};

    for (final source in sources) {
      final key = jsonEncode([
        source['sourceType'],
        source['sourceName'],
        source['sourceReference'],
      ]);

      latestSources.putIfAbsent(key, () => source);
    }

    return latestSources.values.toList();
  }

  bool _isValidHearingDate(String value) {
    final pattern = RegExp(r'^\d{2}/\d{2}/\d{4}$');

    if (!pattern.hasMatch(value)) {
      return false;
    }

    final parts = value.split('/');

    final day = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final year = int.parse(parts[2]);

    if (year < 1 || year > 9999) {
      return false;
    }

    final date = DateTime.utc(year, month, day);

    return date.year == year && date.month == month && date.day == day;
  }

  void _validateState(Map<String, dynamic> state) {
    final caseId = state['caseId'];

    if (caseId is! int || caseId <= 0) {
      throw StateError('Invalid case identity');
    }

    final caseInfo = state['caseInformation'] as Map<String, dynamic>;

    final caseNumber = caseInfo['caseNumber']?.toString().trim() ?? '';

    if (caseNumber.isEmpty) {
      throw StateError('Case number is missing');
    }

    final documents = state['documentInformation'] as Map<String, dynamic>;

    if (documents['totalDocuments'] !=
        (documents['documents'] as List).length) {
      throw StateError('Document count mismatch');
    }

    final tasks = state['taskInformation'] as Map<String, dynamic>;

    if (tasks['totalTasks'] != (tasks['tasks'] as List).length) {
      throw StateError('Task count mismatch');
    }

    if (tasks['totalTasks'] !=
        (tasks['pendingTasks'] as int) + (tasks['completedTasks'] as int)) {
      throw StateError('Task status count mismatch');
    }

    final diary = state['diaryInformation'] as Map<String, dynamic>;
    if (diary['totalEntries'] != (diary['entries'] as List).length) {
      throw StateError('Diary entry count mismatch');
    }

    final finances = state['financialInformation'] as Map<String, dynamic>;

    final totalFees = finances['totalFees'] as int;
    final totalReceived = finances['totalReceived'] as int;
    final totalOutstanding = finances['totalOutstanding'] as int;

    if (totalFees < 0 || totalReceived < 0) {
      throw StateError('Invalid financial amounts');
    }

    final overpayments = finances['totalOverpayments'] as int;
    if (overpayments < 0 ||
        totalOutstanding < 0 ||
        totalOutstanding - overpayments != totalFees - totalReceived ||
        finances['netBalance'] != totalFees - totalReceived) {
      throw StateError('Financial balance mismatch');
    }
  }
}
