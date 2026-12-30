import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/api_failure.dart';
import '../models/judicial_case_record.dart';
import '../models/judicial_retrieval_result.dart';
import '../services/api_credit_budget.dart';
import '../services/judicial_api_client.dart';
import '../services/judicial_retrieval_service.dart';
import 'judicial_api_schema.dart';
import 'judicial_cache_entry.dart';
import 'judicial_case_cache.dart';
import 'persistent_judicial_case_cache.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: _RunnerScreen()));
}

class _RunnerScreen extends StatefulWidget {
  const _RunnerScreen();

  @override
  State<_RunnerScreen> createState() => _RunnerScreenState();
}

class _RunnerScreenState extends State<_RunnerScreen> {
  final _logs = <String>[];

  @override
  void initState() {
    super.initState();
    unawaited(_runChecks(_log));
  }

  void _log(String message) {
    debugPrint(message);
    if (mounted) {
      setState(() => _logs.add(message));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Judicial Retrieval Tests')),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _logs.length,
        itemBuilder: (context, index) => Text(_logs[index]),
      ),
    );
  }
}

class _SimulatedApi implements JudicialApiClient {
  _SimulatedApi(this.clock);

  final DateTime Function() clock;
  int calls = 0;
  bool offline = false;
  Completer<void>? started;
  Completer<void>? release;

  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) async {
    calls++;
    started?.complete();
    await release?.future;
    if (offline) {
      throw const ApiFailure(
        type: ApiFailureType.network,
        message: 'Simulated offline response',
      );
    }
    return _record(externalCaseId, clock(), 'Simulated response $calls');
  }
}

JudicialCaseRecord _record(String id, DateTime at, String source) {
  return JudicialCaseRecord(
    externalCaseId: id,
    caseNumber: '1/2026',
    courtName: 'Synthetic Court',
    sourceName: source,
    fetchedAt: at,
  );
}

Future<void> _runChecks(void Function(String) log) async {
  var passed = 0;
  var failed = 0;

  void check(String description, bool condition) {
    if (condition) {
      passed++;
      log('PASS $description');
    } else {
      failed++;
      log('FAIL $description');
    }
  }

  Directory? directory;
  String? databasePath;
  Database? db;
  var now = DateTime.utc(2026, 12, 11, 10);
  final api = _SimulatedApi(() => now);
  final budget = ApiCreditBudget(totalUnits: 10, reserveUnits: 2);
  const id = 'SYNTHETIC-1';

  PersistentJudicialCaseCache disk(String provider) {
    return PersistentJudicialCaseCache(
      databaseProvider: () async => db!,
      provider: provider,
      clock: () => now,
    );
  }

  JudicialRetrievalService service(
    PersistentJudicialCaseCache persistent, {
    JudicialCaseCache? memory,
  }) {
    return JudicialRetrievalService(
      apiClient: api,
      cache: memory ?? JudicialCaseCache(),
      persistentCache: persistent,
      budget: budget,
      requestCostUnits: 2,
      clock: () => now,
    );
  }

  JudicialCacheEntry entry(String id, DateTime at, String source) {
    return JudicialCacheEntry(
      record: _record(id, at, source),
      cachedAt: at,
      expiresAt: at.add(const Duration(hours: 6)),
    );
  }

  try {
    directory = await Directory.systemTemp.createTemp('vakildesk-retrieval-');
    databasePath = p.join(directory.path, 'cache.db');
    db = await openDatabase(
      databasePath,
      version: 11,
      onCreate: (database, _) => JudicialApiSchema.createTables(database),
    );
    final primary = disk('synthetic-a');
    final secondary = disk('synthetic-b');
    var retrieval = service(primary);

    final initial = await retrieval.retrieveCase(externalCaseId: id);
    check(
      'Simulated API success persisted in SQLite',
      initial.status == JudicialRetrievalStatus.apiSuccess &&
          initial.apiRequestAttempted &&
          initial.record?.sourceName == 'Simulated response 1' &&
          (await primary.get(id))?.record.sourceName ==
              initial.record?.sourceName &&
          api.calls == 1 &&
          budget.consumedUnits == 2,
    );

    final memory = await retrieval.retrieveCase(externalCaseId: ' $id ');
    check(
      'Fresh memory hit avoids API and simulated credits',
      memory.status == JudicialRetrievalStatus.freshCache &&
          identical(memory.record, initial.record) &&
          !memory.apiRequestAttempted &&
          api.calls == 1 &&
          budget.consumedUnits == 2,
    );

    retrieval = service(primary);
    final restored = await retrieval.retrieveCase(externalCaseId: id);
    check(
      'Recreated service restores fresh data from SQLite',
      restored.status == JudicialRetrievalStatus.freshCache &&
          restored.record?.sourceName == 'Simulated response 1' &&
          api.calls == 1,
    );

    await db.close();
    db = await openDatabase(databasePath);
    retrieval = service(primary);
    final reopened = await retrieval.retrieveCase(externalCaseId: id);
    check(
      'SQLite cache survives database close and reopen',
      reopened.status == JudicialRetrievalStatus.freshCache &&
          reopened.record?.sourceName == 'Simulated response 1' &&
          api.calls == 1,
    );

    check(
      'Second provider initially has no matching row',
      await secondary.get(id) == null,
    );
    await secondary.put(entry(id, now, 'Second provider'));
    final other = await service(secondary).retrieveCase(externalCaseId: id);
    final first = await service(primary).retrieveCase(externalCaseId: id);
    check(
      'Same case identifier stays isolated across providers',
      other.status == JudicialRetrievalStatus.freshCache &&
          other.record?.sourceName == 'Second provider' &&
          first.status == JudicialRetrievalStatus.freshCache &&
          first.record?.sourceName == 'Simulated response 1' &&
          api.calls == 1,
    );

    now = now.add(const Duration(hours: 6));
    final refreshed = await retrieval.retrieveCase(externalCaseId: id);
    check(
      'Expired cache refreshes and replaces the SQLite row',
      refreshed.status == JudicialRetrievalStatus.apiSuccess &&
          refreshed.record?.sourceName == 'Simulated response 2' &&
          (await primary.get(id))?.cachedAt == now &&
          (await secondary.get(id))?.record.sourceName == 'Second provider' &&
          api.calls == 2,
    );

    now = now.add(const Duration(hours: 6));
    api.offline = true;
    final stale = await retrieval.retrieveCase(externalCaseId: id);
    check(
      'API failure returns eligible stale data and consumes simulated credits',
      stale.status == JudicialRetrievalStatus.staleCache &&
          stale.record?.sourceName == 'Simulated response 2' &&
          stale.failure?.type == ApiFailureType.network &&
          stale.apiRequestAttempted &&
          api.calls == 3 &&
          budget.consumedUnits == 6,
    );

    now = now.add(const Duration(days: 7));
    final overAge = await service(primary).retrieveCase(externalCaseId: id);
    check(
      'SQLite record beyond maximum stale age is rejected',
      overAge.status == JudicialRetrievalStatus.failed &&
          overAge.record == null &&
          overAge.failure?.type == ApiFailureType.network &&
          api.calls == 4 &&
          budget.consumedUnits == 8,
    );

    const futureId = 'SYNTHETIC-FUTURE';
    await primary.put(
      entry(futureId, now.add(const Duration(days: 1)), 'Future'),
    );
    final future = await service(primary)
        .retrieveCase(externalCaseId: futureId);
    check(
      'Future-dated SQLite record is rejected and budget reserve is protected',
      future.status == JudicialRetrievalStatus.blocked &&
          future.record == null &&
          future.failure?.type == ApiFailureType.budgetExceeded &&
          !future.apiRequestAttempted &&
          api.calls == 4 &&
          budget.remainingUnits == 2,
    );

    const corruptId = 'SYNTHETIC-CORRUPT';
    final fallbackMemory = JudicialCaseCache();
    final fallbackService = service(primary, memory: fallbackMemory);
    final eligible = entry(
      corruptId,
      now.subtract(const Duration(days: 1)),
      'Eligible memory',
    );
    fallbackMemory.put(eligible);
    await primary.put(entry(corruptId, now, 'Corrupt disk row'));
    await db.update(
      'judicial_api_cache',
      {'recordJson': '{'},
      where: 'provider = ? AND externalCaseId = ?',
      whereArgs: [primary.provider, corruptId],
    );
    final corrupt = await fallbackService.retrieveCase(
      externalCaseId: corruptId,
    );
    check(
      'Malformed SQLite row is removed and eligible memory is preserved',
      corrupt.status == JudicialRetrievalStatus.staleCache &&
          identical(corrupt.record, eligible.record) &&
          corrupt.failure?.type == ApiFailureType.budgetExceeded &&
          await primary.get(corruptId) == null &&
          budget.consumedUnits == 8,
    );

    // Force a real sqflite read failure using the closed test connection.
    await db.close();
    final readFailure = await service(primary).retrieveCase(externalCaseId: id);
    check(
      'Closed SQLite connection blocks refresh without consuming credits',
      readFailure.status == JudicialRetrievalStatus.blocked &&
          readFailure.record == null &&
          !readFailure.apiRequestAttempted &&
          readFailure.message.contains('Persistent cache unavailable') &&
          api.calls == 4 &&
          budget.consumedUnits == 8,
    );
    final staleOnReadFailure = await fallbackService.retrieveCase(
      externalCaseId: corruptId,
    );
    check(
      'SQLite read failure preserves eligible stale memory',
      staleOnReadFailure.status == JudicialRetrievalStatus.staleCache &&
          identical(staleOnReadFailure.record, eligible.record) &&
          staleOnReadFailure.message.contains('Persistent cache unavailable') &&
          !staleOnReadFailure.apiRequestAttempted &&
          api.calls == 4 &&
          budget.consumedUnits == 8,
    );
    db = await openDatabase(databasePath);

    // Restrict the injected write failure to one synthetic case.
    await db.execute('''
      CREATE TRIGGER reject_synthetic_insert
      BEFORE INSERT ON judicial_api_cache
      WHEN NEW.externalCaseId = 'SYNTHETIC-WRITE'
      BEGIN
        SELECT RAISE(ABORT, 'Simulated SQLite write failure');
      END
    ''');
    final writeApi = _SimulatedApi(() => now)
      ..started = Completer<void>()
      ..release = Completer<void>();
    final writeBudget = ApiCreditBudget(totalUnits: 3, reserveUnits: 1);
    final writeService = JudicialRetrievalService(
      apiClient: writeApi,
      cache: JudicialCaseCache(),
      persistentCache: primary,
      budget: writeBudget,
      requestCostUnits: 2,
      clock: () => now,
    );
    const writeId = 'SYNTHETIC-WRITE';
    final request = writeService.retrieveCase(externalCaseId: writeId);
    final duplicate = writeService.retrieveCase(externalCaseId: ' $writeId ');
    try {
      await writeApi.started!.future.timeout(const Duration(seconds: 10));
    } finally {
      writeApi.release!.complete();
    }
    final results = await Future.wait([request, duplicate]);
    check(
      'Concurrent normalized requests share one API call and one credit charge',
      identical(results.first, results.last) &&
          writeApi.calls == 1 &&
          writeBudget.consumedUnits == 2 &&
          writeBudget.remainingUnits == 1,
    );
    final writeFailure = results.first;
    final recovered = await writeService.retrieveCase(externalCaseId: writeId);
    check(
      'SQLite write failure keeps successful data in memory',
      writeFailure.status == JudicialRetrievalStatus.apiSuccess &&
          writeFailure.apiRequestAttempted &&
          writeFailure.message.contains('disk caching failed') &&
          await primary.get(writeId) == null &&
          recovered.status == JudicialRetrievalStatus.freshCache &&
          identical(recovered.record, writeFailure.record) &&
          writeApi.calls == 1 &&
          writeBudget.consumedUnits == 2,
    );
  } catch (error, stack) {
    failed++;
    log('FAIL unexpected error $error');
    debugPrintStack(stackTrace: stack);
  } finally {
    try {
      try {
        if (db?.isOpen ?? false) await db?.close();
      } finally {
        if (databasePath != null) await deleteDatabase(databasePath);
        if (directory != null) {
          await directory.delete();
          check(
            'Temporary database directory removed',
            !await directory.exists(),
          );
        }
      }
    } catch (error) {
      failed++;
      log('FAIL temporary database cleanup $error');
    }
    log('Finished with $passed passed and $failed failed');
  }
}
