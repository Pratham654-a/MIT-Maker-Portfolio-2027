import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'judicial_api_schema.dart';

int passed = 0;

void check(bool condition, String message) {
  if (!condition) {
    throw StateError('FAILED: $message');
  }

  passed++;
  debugPrint('PASS $passed: $message');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  String result;

  try {
    await runMigrationTests();
    result = 'All $passed database checks passed';
  } catch (error, stack) {
    debugPrint('TEST FAILED: $error');
    debugPrintStack(stackTrace: stack);
    result = 'Database tests failed. Check terminal.';
  }

  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        appBar: AppBar(title: const Text('V11 Database Tests')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(result, textAlign: TextAlign.center),
          ),
        ),
      ),
    ),
  );
}

Future<void> expectConstraintFailure(
  Future<void> Function() operation,
  String message,
) async {
  bool rejected = false;

  try {
    await operation();
  } on DatabaseException catch (error) {
    if (!error.toString().toLowerCase().contains('constraint')) {
      rethrow;
    }

    rejected = true;
  }

  check(rejected, message);
}

Future<void> runMigrationTests() async {
  final directory = await getDatabasesPath();
  final stamp = DateTime.now().microsecondsSinceEpoch;

  final freshPath = join(directory, 'test_api_fresh_$stamp.db');

  final migrationPath = join(directory, 'test_api_migration_$stamp.db');

  Database? fresh;
  Database? migrated;

  const now = '2026-12-09T12:00:00.000Z';
  const expiry = '2026-12-10T12:00:00.000Z';

  final cacheRecord = <String, Object?>{
    'provider': 'SyntheticProviderA',
    'externalCaseId': 'TEST-CASE-104-2026',
    'recordJson': '{"caseNumber":"104/2026"}',
    'cachedAt': now,
    'expiresAt': expiry,
    'lastAccessedAt': now,
  };

  try {
    fresh = await openDatabase(
      freshPath,
      version: 11,
      onCreate: (db, version) async {
        await JudicialApiSchema.createTables(db);
      },
    );

    check(await fresh.getVersion() == 11, 'Fresh database version is 11');

    final tables = await fresh.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );

    final names = tables.map((row) => row['name']).toSet();

    for (final table in [
      'judicial_api_cache',
      'judicial_api_failures',
      'judicial_api_usage',
    ]) {
      check(names.contains(table), '$table created successfully');
    }

    final indexes = await fresh.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index'",
    );

    final indexNames = indexes.map((row) => row['name']).toSet();

    for (final index in [
      'idx_judicial_api_cache_expiry',
      'idx_judicial_api_cache_access',
      'idx_judicial_api_failure_retry',
      'idx_judicial_api_usage_requested',
    ]) {
      check(indexNames.contains(index), '$index created successfully');
    }

    await JudicialApiSchema.createTables(fresh);

    check(await fresh.getVersion() == 11, 'Repeated schema creation succeeds');

    await fresh.insert('judicial_api_cache', cacheRecord);

    check(
      (await fresh.query('judicial_api_cache')).length == 1,
      'Cache record inserted',
    );

    await fresh.insert('judicial_api_cache', {
      ...cacheRecord,
      'provider': 'SyntheticProviderB',
    });

    check(
      (await fresh.query('judicial_api_cache')).length == 2,
      'Provider-specific cache isolation works',
    );

    final freshDb = fresh;

    await expectConstraintFailure(() async {
      await freshDb.insert('judicial_api_cache', cacheRecord);
    }, 'Duplicate cache identity rejected');

    final failureRecord = <String, Object?>{
      'provider': 'SyntheticProviderA',
      'externalCaseId': 'TEST-CASE-104-2026',
      'consecutiveFailures': 1,
      'failureType': 'network',
      'lastFailedAt': now,
      'retryAllowed': 1,
      'nextRetryAt': expiry,
    };

    await fresh.insert('judicial_api_failures', failureRecord);

    check(
      (await fresh.query('judicial_api_failures')).length == 1,
      'Failure state inserted',
    );

    await expectConstraintFailure(() async {
      await freshDb.insert('judicial_api_failures', {
        ...failureRecord,
        'externalCaseId': 'INVALID-FAILURE',
        'consecutiveFailures': 0,
      });
    }, 'Invalid failure counter rejected');

    await expectConstraintFailure(() async {
      await freshDb.insert('judicial_api_failures', {
        ...failureRecord,
        'externalCaseId': 'INVALID-RETRY',
        'retryAllowed': 2,
      });
    }, 'Invalid retry flag rejected');

    final usageRecord = <String, Object?>{
      'provider': 'SyntheticProviderA',
      'externalCaseId': 'TEST-CASE-104-2026',
      'requestType': 'fetchCase',
      'costUnits': 1,
      'isSimulated': 1,
      'requestStatus': 'Success',
      'requestedAt': now,
      'completedAt': now,
    };

    await fresh.insert('judicial_api_usage', usageRecord);

    check(
      (await fresh.query('judicial_api_usage')).length == 1,
      'Simulated API usage recorded',
    );

    await expectConstraintFailure(() async {
      await freshDb.insert('judicial_api_usage', {
        ...usageRecord,
        'costUnits': -1,
      });
    }, 'Negative API cost rejected');

    await expectConstraintFailure(() async {
      await freshDb.insert('judicial_api_usage', {
        ...usageRecord,
        'requestStatus': 'Invalid',
      });
    }, 'Invalid request status rejected');

    await expectConstraintFailure(() async {
      await freshDb.insert('judicial_api_usage', {
        ...usageRecord,
        'isSimulated': 2,
      });
    }, 'Invalid simulation flag rejected');

    await fresh.close();
    fresh = null;

    fresh = await openDatabase(freshPath, version: 11);

    check(
      (await fresh.query('judicial_api_cache')).length == 2,
      'Cache survives database restart',
    );

    check(
      (await fresh.query('judicial_api_failures')).length == 1,
      'Failure state survives database restart',
    );

    check(
      (await fresh.query('judicial_api_usage')).length == 1,
      'Usage records survive database restart',
    );

    migrated = await openDatabase(
      migrationPath,
      version: 10,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE legacy_records (
            id INTEGER PRIMARY KEY,
            category TEXT NOT NULL,
            value TEXT NOT NULL
          )
        ''');

        for (final category in [
          'cases',
          'clients',
          'documents',
          'fees',
          'payments',
          'tasks',
          'judicial_twins',
          'judicial_events',
          'judicial_state_snapshots',
          'judicial_data_sources',
          'judicial_reconciliations',
        ]) {
          await db.insert('legacy_records', {
            'category': category,
            'value': 'Synthetic $category record',
          });
        }
      },
    );

    check(await migrated.getVersion() == 10, 'Isolated V10 fixture created');

    final before = await migrated.query('legacy_records', orderBy: 'id');

    await migrated.close();
    migrated = null;

    migrated = await openDatabase(
      migrationPath,
      version: 11,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 11) {
          await JudicialApiSchema.createTables(db);
        }
      },
    );

    check(
      await migrated.getVersion() == 11,
      'Isolated V10 to V11 migration succeeds',
    );

    final after = await migrated.query('legacy_records', orderBy: 'id');

    check(
      before.toString() == after.toString(),
      'All synthetic legacy records preserved',
    );

    for (final table in [
      'judicial_api_cache',
      'judicial_api_failures',
      'judicial_api_usage',
    ]) {
      check(
        (await migrated.query(table)).isEmpty,
        '$table available and initially empty after migration',
      );
    }

    final integrity = await migrated.rawQuery('PRAGMA integrity_check');

    check(
      integrity.length == 1 && integrity.first.values.first == 'ok',
      'Migrated database integrity check passed',
    );

    final foreignKeys = await migrated.rawQuery('PRAGMA foreign_key_check');

    check(
      foreignKeys.isEmpty,
      'Migrated database reports no foreign key violations',
    );

    final freshIntegrity = await fresh.rawQuery('PRAGMA integrity_check');

    check(
      freshIntegrity.length == 1 && freshIntegrity.first.values.first == 'ok',
      'Fresh database integrity check passed',
    );

    debugPrint('ALL $passed DATABASE CHECKS PASSED');
  } finally {
    await fresh?.close();
    await migrated?.close();

    await deleteDatabase(freshPath);
    await deleteDatabase(migrationPath);

    debugPrint('Temporary test databases cleaned up');
  }
}
