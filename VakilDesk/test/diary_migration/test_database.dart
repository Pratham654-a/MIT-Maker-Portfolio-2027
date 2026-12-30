import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vakildesk/database_helper.dart';

void initializeDiaryTestDatabase() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
}

Future<Database> openSyntheticDatabase(
  Directory directory, {
  int version = 13,
  String fileName = 'synthetic_v13.db',
}) {
  return DatabaseHelper.instance.openMigrationTestDatabase(
    fileName,
    directory: directory.path,
    version: version,
  );
}

Future<int> seedV12Records(Database db) async {
  const now = '2026-12-10T00:00:00.000Z';
  final clientId = await db.insert('clients', {'name': 'Synthetic V12 Client'});
  final caseId = await db.insert('cases', {
    'caseNumber': 'SYN-17/2024',
    'clientName': 'Synthetic V12 Client',
    'courtName': 'Synthetic District Court',
    'hearingDate': '12/12/2026',
    'status': 'Pending',
    'clientId': clientId,
  });
  await db.insert('documents', {
    'caseId': caseId,
    'name': 'Synthetic order',
    'filePath': 'synthetic_order.pdf',
    'category': 'Court Order',
    'addedAt': now,
  });
  final feeId = await db.insert('fees', {
    'caseId': caseId,
    'description': 'Synthetic V12 fee',
    'amount': 12000,
    'createdAt': now,
  });
  await db.insert('payments', {
    'feeId': feeId,
    'amount': 3000,
    'paymentDate': now,
    'paymentMethod': 'Synthetic',
    'notes': 'Synthetic preservation row',
  });
  await db.insert('tasks', {
    'caseId': caseId,
    'title': 'Synthetic V12 task',
    'createdAt': now,
  });
  final twinId = await db.insert('judicial_twins', {
    'caseId': caseId,
    'createdAt': now,
    'updatedAt': now,
  });
  final eventId = await db.insert('judicial_events', {
    'twinId': twinId,
    'eventType': 'SYNTHETIC',
    'title': 'Synthetic V12 event',
    'eventTime': now,
    'recordedAt': now,
  });
  await db.insert('judicial_state_snapshots', {
    'twinId': twinId,
    'stateVersion': 1,
    'stateData': '{}',
    'triggerEventId': eventId,
    'createdAt': now,
  });
  final sourceId = await db.insert('judicial_data_sources', {
    'twinId': twinId,
    'sourceType': 'Local',
    'sourceName': 'Synthetic V12',
    'fieldName': 'caseStatus',
    'recordedAt': now,
  });
  await db.insert('judicial_reconciliations', {
    'twinId': twinId,
    'fieldName': 'caseStatus',
    'selectedSourceId': sourceId,
    'createdAt': now,
  });
  await db.insert('judicial_api_cache', {
    'provider': 'synthetic-v12',
    'externalCaseId': 'SYNTHETIC-17',
    'recordJson': '{"synthetic":true}',
    'cachedAt': now,
    'expiresAt': now,
    'lastAccessedAt': now,
  });
  await db.insert('judicial_api_failures', {
    'provider': 'synthetic-v12',
    'externalCaseId': 'SYNTHETIC-17',
    'consecutiveFailures': 1,
    'failureType': 'notFound',
    'lastFailedAt': now,
    'retryAllowed': 0,
  });
  await db.insert('judicial_api_usage', {
    'provider': 'synthetic-v12',
    'externalCaseId': 'SYNTHETIC-17',
    'requestType': 'syntheticTest',
    'costUnits': 0,
    'requestStatus': 'Success',
    'requestedAt': now,
    'completedAt': now,
  });
  await db.insert('judicial_api_budgets', {
    'provider': 'synthetic-v12',
    'isSimulated': 1,
    'totalUnits': 10,
    'reserveUnits': 2,
  });
  return caseId;
}

Future<Set<String>> databaseTables(Database db) async {
  final rows = await db.rawQuery('''
    SELECT name FROM sqlite_master
    WHERE type = 'table'
      AND name NOT GLOB 'sqlite_*'
      AND name <> 'android_metadata'
  ''');
  return rows.map((row) => row['name'] as String).toSet();
}

Future<Map<String, List<Map<String, Object?>>>> snapshotDatabase(
  Database db,
) async {
  final snapshot = <String, List<Map<String, Object?>>>{};
  for (final table in await databaseTables(db)) {
    snapshot[table] = await db.query(table, orderBy: 'rowid');
  }
  return snapshot;
}

Future<void> expectIntegrity(Database db) async {
  final integrity = await db.rawQuery('PRAGMA integrity_check');
  if (integrity.single.values.single != 'ok') {
    throw StateError('SQLite integrity check failed.');
  }
  if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
    throw StateError('SQLite foreign-key check failed.');
  }
  final foreignKeys = await db.rawQuery('PRAGMA foreign_keys');
  if (foreignKeys.single.values.single != 1) {
    throw StateError('SQLite foreign-key enforcement is disabled.');
  }
}
