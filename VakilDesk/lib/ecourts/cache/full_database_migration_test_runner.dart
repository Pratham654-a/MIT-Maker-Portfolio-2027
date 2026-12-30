import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import '../../database_helper.dart';
import 'judicial_api_schema.dart';
import 'persistent_api_credit_repository.dart';

const _now = '2026-12-11T00:00:00.000Z';
const _provider = 'synthetic-migration';
const _usage = 'judicial_api_usage';
const _budgets = 'judicial_api_budgets';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String result;
  try {
    await _run();
    result = 'PASS: full synthetic database migration';
  } catch (error, stack) {
    debugPrint('$error\n$stack');
    result = 'FAIL: full synthetic database migration';
  }
  debugPrint(result);
  runApp(
    MaterialApp(
      home: Scaffold(body: Center(child: Text(result))),
    ),
  );
}

void _check(bool condition, String message) {
  if (!condition) throw StateError(message);
  debugPrint('PASS: $message');
}

Future<void> _seedAdvocateTables(Database db) async {
  final client = await db.insert('clients', {'name': 'Synthetic Client'});
  final caseId = await db.insert('cases', {
    'caseNumber': 'TEST-1',
    'clientName': 'Synthetic Client',
    'courtName': 'Synthetic Court',
    'clientId': client,
  });
  await db.insert('documents', {
    'caseId': caseId,
    'name': 'Test document',
    'filePath': 'synthetic.pdf',
    'category': 'Synthetic',
    'addedAt': _now,
  });
  final fee = await db.insert('fees', {
    'caseId': caseId,
    'description': 'Synthetic filing fee',
    'amount': 30,
    'createdAt': _now,
  });
  await db.insert('payments', {
    'feeId': fee,
    'amount': 10,
    'paymentDate': _now,
    'paymentMethod': 'Synthetic',
  });
  await db.insert('tasks', {
    'caseId': caseId,
    'title': 'Test task',
    'createdAt': _now,
  });
  final twin = await db.insert('judicial_twins', {
    'caseId': caseId,
    'createdAt': _now,
    'updatedAt': _now,
  });
  final event = await db.insert('judicial_events', {
    'twinId': twin,
    'eventType': 'Synthetic',
    'title': 'Test event',
    'eventTime': _now,
    'recordedAt': _now,
  });
  await db.insert('judicial_state_snapshots', {
    'twinId': twin,
    'stateVersion': 1,
    'stateData': '{}',
    'triggerEventId': event,
    'createdAt': _now,
  });
  final source = await db.insert('judicial_data_sources', {
    'twinId': twin,
    'sourceType': 'Local',
    'sourceName': 'Synthetic',
    'fieldName': 'caseStatus',
    'recordedAt': _now,
  });
  await db.insert('judicial_reconciliations', {
    'twinId': twin,
    'fieldName': 'caseStatus',
    'selectedSourceId': source,
    'createdAt': _now,
  });
}

Future<void> _seedV11(Database db) async {
  await db.insert('judicial_api_cache', {
    'provider': _provider,
    'externalCaseId': 'SYNTHETIC',
    'recordJson': '{}',
    'cachedAt': _now,
    'expiresAt': _now,
    'lastAccessedAt': _now,
  });
  await db.insert('judicial_api_failures', {
    'provider': _provider,
    'externalCaseId': 'SYNTHETIC',
    'consecutiveFailures': 1,
    'failureType': 'notFound',
    'lastFailedAt': _now,
    'retryAllowed': 0,
  });
  for (final status in ['Success', 'Failed', 'Pending', 'Pending']) {
    await db.insert(_usage, {
      'provider': _provider,
      'externalCaseId': 'SYNTHETIC',
      'requestType': 'fetchCase',
      'costUnits': 2,
      'requestStatus': status,
      'requestedAt': _now,
      'completedAt': status == 'Pending' ? null : _now,
      'failureType': status == 'Failed' ? 'network' : null,
    });
  }
}

Future<Set<String>> _tables(Database db) async {
  final rows = await db.rawQuery('''
    SELECT name FROM sqlite_master
    WHERE type = 'table'
      AND name NOT GLOB 'sqlite_*'
      AND name <> 'android_metadata'
    ''');
  return rows.map((row) => row['name'] as String).toSet();
}

Future<void> _verifyIntegrity(Database db, String label) async {
  _check(
    (await db.rawQuery('PRAGMA integrity_check')).single.values.single == 'ok',
    '$label integrity check',
  );
  _check(
    (await db.rawQuery('PRAGMA foreign_key_check')).isEmpty,
    '$label foreign key check',
  );
  _check(
    (await db.rawQuery('PRAGMA foreign_keys')).single.values.single == 1,
    '$label foreign key enforcement',
  );
}

Future<void> _run() async {
  final directory = await Directory.systemTemp.createTemp(
    'vakildesk-migration-',
  );
  Database? open;

  Future<Database> openFixture(int source, {int? asVersion}) =>
      DatabaseHelper.instance.openMigrationTestDatabase(
        'synthetic_v$source.db',
        directory: directory.path,
        version: asVersion ?? JudicialApiSchema.version,
      );

  try {
    for (final source in [10, 11]) {
      if (source == 11) {
        open = await openFixture(source, asVersion: 10);
        await open.close();
        open = null;
      }
      open = await openFixture(source, asVersion: source);
      await _seedAdvocateTables(open);
      if (source == 11) {
        final columns = await open.rawQuery('PRAGMA table_info($_usage)');
        _check(
          await open.getVersion() == 11 &&
              columns.every((column) => column['name'] != 'dispatchState'),
          'V10 to V11 fixture stops before credit accounting',
        );
        await _seedV11(open);
      }
      final before = <String, List<Map<String, Object?>>>{};
      for (final table in await _tables(open)) {
        before[table] = await open.query(table, orderBy: 'rowid');
      }
      _check(
        before.length == (source == 11 ? 14 : 11) &&
            before.values.every((rows) => rows.isNotEmpty),
        'Populated V$source fixture: ${before.keys.join(', ')}',
      );
      await _verifyIntegrity(open, 'V$source fixture');
      await open.close();
      open = null;

      open = await openFixture(source);
      _check(
        await open.getVersion() == 13 && (await _tables(open)).length == 16,
        'Production helper upgraded V$source to V13',
      );
      for (final entry in before.entries) {
        final after = await open.query(entry.key, orderBy: 'rowid');
        _check(
          after.length == entry.value.length,
          'V$source ${entry.key} row count',
        );
        for (var i = 0; i < after.length; i++) {
          final row = Map<String, Object?>.of(after[i]);
          if (entry.key == _usage) {
            _check(
              row.remove('dispatchState') == 'Legacy',
              'V11 usage lifecycle marked Legacy',
            );
          }
          _check(
            _equal(row, entry.value[i]),
            'V$source ${entry.key} row preserved',
          );
        }
      }
      _check(
        (await open.query(_budgets)).isEmpty,
        'Migration creates no implicit budgets',
      );
      await _verifyIntegrity(open, 'V$source upgraded');
      if (source == 11) {
        final ledger = PersistentApiCreditRepository(
          databaseProvider: () async => open!,
          provider: _provider,
          isSimulated: true,
        );
        await ledger.configure(totalUnits: 10);
        final starting = await ledger.balance();
        _check(
          starting.reservedUnits == 4 && starting.consumedUnits == 4,
          'Duplicate legacy holds survive and each row is counted once',
        );
        final instant = DateTime.parse(_now);
        for (final request in await ledger.pendingRequests()) {
          _check(
            await ledger.recoverInterrupted(request.id, now: instant),
            'Legacy pending row settled',
          );
          _check(
            !await ledger.recoverInterrupted(request.id, now: instant),
            'Legacy recovery replay changes nothing',
          );
        }
        final settled = await ledger.balance();
        _check(
          settled.reservedUnits == 0 && settled.consumedUnits == 8,
          'Legacy held units moved to consumed without double accounting',
        );
      }
      await open.close();
      open = null;
      open = await openFixture(source);
      await _verifyIntegrity(open, 'V$source migration reopened');
      await open.close();
      open = null;
    }

    open = await openFixture(12);
    final tables = await _tables(open);
    _check(
      await open.getVersion() == 12 && tables.length == 15,
      'Fresh V12 schema',
    );
    for (final table in tables) {
      _check((await open.query(table)).isEmpty, 'Fresh $table is empty');
    }
    await _verifyIntegrity(open, 'Fresh V12');
    await open.close();
    open = null;

    final rollbackDirectory = await directory.createTemp('rollback-');
    Future<Database> openRollback(int version) =>
        DatabaseHelper.instance.openMigrationTestDatabase(
          'synthetic_v11.db',
          directory: rollbackDirectory.path,
          version: version,
        );
    open = await openRollback(11);
    await _seedAdvocateTables(open);
    await _seedV11(open);
    final originalUsage = await open.query(_usage, orderBy: 'id');
    final originalCase = (await open.query('cases')).single;
    // Force the second V12 DDL statement to fail after the ALTER TABLE.
    await open.execute('CREATE TABLE $_budgets (collision INTEGER)');
    await open.close();
    open = null;
    try {
      open = await openRollback(12);
      throw StateError('The injected migration failure did not occur');
    } on DatabaseException catch (error) {
      _check(
        error.toString().contains('$_budgets already exists'),
        'V12 migration failed at the injected schema collision',
      );
    }
    open = await openRollback(11);
    final restoredUsage = await open.query(_usage, orderBy: 'id');
    _check(
      await open.getVersion() == 11 &&
          restoredUsage.length == originalUsage.length &&
          List.generate(
            restoredUsage.length,
            (i) => i,
          ).every((i) => _equal(restoredUsage[i], originalUsage[i])) &&
          _equal((await open.query('cases')).single, originalCase),
      'Failed migration rolled back the schema and preserved V11 rows',
    );
    await _verifyIntegrity(open, 'Rolled-back V11');
  } finally {
    try {
      await open?.close();
    } finally {
      await directory.delete(recursive: true);
    }
  }
}

bool _equal(Map<String, Object?> left, Map<String, Object?> right) =>
    left.length == right.length &&
    right.entries.every(
      (entry) => left.containsKey(entry.key) && left[entry.key] == entry.value,
    );
