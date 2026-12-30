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
import 'judicial_case_cache.dart';
import 'persistent_judicial_case_cache.dart';
import 'persistent_judicial_failure_repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: _FailureTestScreen()));
}

class _FailureTestScreen extends StatefulWidget {
  const _FailureTestScreen();

  @override
  State<_FailureTestScreen> createState() => _FailureTestScreenState();
}

class _FailureTestScreenState extends State<_FailureTestScreen> {
  final _logs = <String>[];

  @override
  void initState() {
    super.initState();
    unawaited(
      _runChecks((message) {
        debugPrint(message);
        if (mounted) setState(() => _logs.add(message));
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Persistent Judicial Failure Tests')),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _logs.length,
        itemBuilder: (_, index) => Text(_logs[index]),
      ),
    );
  }
}

const _network = ApiFailure(type: ApiFailureType.network, message: 'Offline');
const _primary = 'synthetic-a';
const _secondary = 'synthetic-b';

class _SimulatedApi implements JudicialApiClient {
  _SimulatedApi(this.clock);

  final DateTime Function() clock;
  int calls = 0;
  ApiFailure? failure = _network;
  Completer<void>? started;
  Completer<void>? release;

  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) async {
    calls++;
    started?.complete();
    await release?.future;
    final error = failure;
    if (error != null) throw error;
    return JudicialCaseRecord(
      externalCaseId: externalCaseId,
      caseNumber: '1/2026',
      courtName: 'Synthetic Court',
      sourceName: 'Simulated API',
      fetchedAt: clock(),
    );
  }
}

Future<void> _runChecks(void Function(String) log) async {
  var passed = 0;
  var failed = 0;

  void check(String name, bool condition) {
    if (condition) {
      passed++;
      log('PASS $name');
    } else {
      failed++;
      log('FAIL $name');
    }
  }

  Directory? directory;
  String? path;
  Database? db;
  var now = DateTime.utc(2026, 12, 12);
  final api = _SimulatedApi(() => now);
  final budget = ApiCreditBudget(totalUnits: 20);

  Future<Database> database() async => db!;

  PersistentJudicialFailureRepository repo([String provider = _primary]) {
    return PersistentJudicialFailureRepository(
      provider: provider,
      databaseProvider: database,
    );
  }

  JudicialRetrievalService service({
    String provider = _primary,
    bool persistCache = false,
  }) {
    return JudicialRetrievalService(
      apiClient: api,
      cache: JudicialCaseCache(),
      persistentCache: persistCache
          ? PersistentJudicialCaseCache(
              provider: provider,
              databaseProvider: database,
              clock: () => now,
            )
          : null,
      failureRepository: repo(provider),
      budget: budget,
      clock: () => now,
    );
  }

  try {
    directory = await Directory.systemTemp.createTemp('vakildesk-failures-');
    path = p.join(directory.path, 'failures.db');
    db = await openDatabase(
      path,
      version: 11,
      onCreate: (database, _) => JudicialApiSchema.createTables(database),
    );
    const caseId = 'SYNTHETIC-RETRY';
    final first = await service().retrieveCase(externalCaseId: ' $caseId ');
    final firstDeadline = now.add(const Duration(seconds: 30));
    check(
      'First failure durably records its count and deadline',
      first.status == JudicialRetrievalStatus.failed &&
          first.apiRequestAttempted &&
          first.nextRetryAt == firstDeadline &&
          (await repo().get(caseId))?.consecutiveFailures == 1,
    );

    await db.close();
    db = await openDatabase(path);
    now = firstDeadline.subtract(const Duration(microseconds: 1));
    final restored = await service().retrieveCase(externalCaseId: caseId);
    check(
      'Database reopen restores retry restrictions without spending credits',
      restored.status == JudicialRetrievalStatus.retryDeferred &&
          restored.nextRetryAt == firstDeadline &&
          restored.failure?.type == ApiFailureType.network &&
          api.calls == 1 &&
          budget.consumedUnits == 1,
    );

    final other = await service(provider: _secondary)
        .retrieveCase(externalCaseId: caseId);
    check(
      'Same case identifier has independent provider restrictions',
      other.status == JudicialRetrievalStatus.failed &&
          (await repo(_secondary).get(caseId))?.lastFailedAt == now &&
          (await repo().get(caseId))?.decision.nextRetryAt == firstDeadline,
    );

    now = firstDeadline;
    api.started = Completer<void>();
    api.release = Completer<void>();
    final pending = service().retrieveCase(externalCaseId: caseId);
    try {
      await api.started!.future.timeout(const Duration(seconds: 10));
      final duplicate = await service().retrieveCase(externalCaseId: caseId);
      check(
        'Concurrent services share a durable provider/case restriction',
        duplicate.status == JudicialRetrievalStatus.blocked &&
            !duplicate.apiRequestAttempted &&
            api.calls == 3 &&
            budget.consumedUnits == 3,
      );
    } finally {
      api.release!.complete();
    }
    final second = await pending;
    api.started = null;
    api.release = null;
    final secondDeadline = now.add(const Duration(minutes: 1));
    check(
      'Retry at the exact deadline increments the failure counter once',
      second.status == JudicialRetrievalStatus.failed &&
          second.nextRetryAt == secondDeadline &&
          (await repo().get(caseId))?.consecutiveFailures == 2,
    );

    now = secondDeadline;
    api.failure = null;
    final recovered = await service(persistCache: true)
        .retrieveCase(externalCaseId: caseId);
    check(
      'Successful recovery clears only the matching provider failure row',
      recovered.status == JudicialRetrievalStatus.apiSuccess &&
          await repo().get(caseId) == null &&
          (await repo(_secondary).get(caseId))?.consecutiveFailures == 1,
    );
    final cached = await service(persistCache: true)
        .retrieveCase(externalCaseId: caseId);
    check(
      'Fresh persistent case data avoids simulated API costs',
      cached.status == JudicialRetrievalStatus.freshCache &&
          api.calls == 4 &&
          budget.consumedUnits == 4,
    );

    const deniedId = 'SYNTHETIC-DENIED';
    api.failure = const ApiFailure(
      type: ApiFailureType.forbidden,
      statusCode: 403,
      message: 'Simulated denial',
    );
    await service().retrieveCase(externalCaseId: deniedId);
    await db.close();
    db = await openDatabase(path);
    final denied = await service().retrieveCase(externalCaseId: deniedId);
    check(
      'Forbidden response remains blocked after database reopen',
      denied.status == JudicialRetrievalStatus.blocked &&
          denied.failure?.type == ApiFailureType.forbidden &&
          denied.failure?.statusCode == 403 &&
          budget.consumedUnits == 5,
    );

    await db.update(
      'judicial_api_failures',
      {'retryAllowed': 1, 'nextRetryAt': now.toIso8601String()},
      where: 'provider = ? AND externalCaseId = ?',
      whereArgs: [_primary, deniedId],
    );
    final malformed = await service().retrieveCase(externalCaseId: deniedId);
    check(
      'Malformed authorization row is retained and blocks refresh',
      malformed.status == JudicialRetrievalStatus.blocked &&
          malformed.message.contains('Persistent failure state unavailable') &&
          api.calls == 5 &&
          budget.consumedUnits == 5,
    );

    await db.close();
    final noRead = await service().retrieveCase(externalCaseId: caseId);
    check(
      'Closed SQLite connection blocks refresh before any API cost',
      noRead.status == JudicialRetrievalStatus.blocked &&
          !noRead.apiRequestAttempted &&
          budget.consumedUnits == 5,
    );
    db = await openDatabase(path);

    await db.execute('''
      CREATE TRIGGER reject_failure_completion
      BEFORE UPDATE ON judicial_api_failures
      WHEN NEW.externalCaseId = 'SYNTHETIC-WRITE'
      BEGIN
        SELECT RAISE(ABORT, 'Simulated failure-state write error');
      END
    ''');
    const writeId = 'SYNTHETIC-WRITE';
    final noWrite = await service().retrieveCase(externalCaseId: writeId);
    check(
      'Failed completion write leaves the request durably blocked',
      noWrite.status == JudicialRetrievalStatus.blocked &&
          noWrite.apiRequestAttempted &&
          noWrite.failure?.type == ApiFailureType.forbidden &&
          (await repo().get(writeId))?.requiresIntervention == true &&
          budget.consumedUnits == 6,
    );
    await db.close();
    db = await openDatabase(path);
    final interrupted = await service().retrieveCase(externalCaseId: writeId);
    check(
      'Interrupted request blocks across reopen without a second API charge',
      interrupted.status == JudicialRetrievalStatus.blocked &&
          !interrupted.apiRequestAttempted &&
          budget.consumedUnits == 6,
    );

    await repo().clear(writeId);
    api.failure = null;
    final manualRecovery = await service().retrieveCase(
      externalCaseId: writeId,
    );
    check(
      'Administrative clear permits explicit recovery of an interrupted case',
      manualRecovery.status == JudicialRetrievalStatus.apiSuccess &&
          await repo().get(writeId) == null &&
          budget.consumedUnits == 7,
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
        if (path != null) await deleteDatabase(path);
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
