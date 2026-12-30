import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../models/api_failure.dart';
import '../models/judicial_retrieval_result.dart';
import '../services/judicial_retrieval_service.dart';
import '../services/mock_judicial_api_client.dart';
import 'judicial_api_schema.dart';
import 'judicial_case_cache.dart';
import 'persistent_api_credit_repository.dart';
import 'persistent_judicial_case_cache.dart';
import 'persistent_judicial_failure_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String result;
  try {
    await _run();
    result = 'PASS: native SQLite credit integration';
  } catch (error, stack) {
    debugPrint('$error\n$stack');
    result = 'FAIL: native SQLite credit integration';
  }
  debugPrint(result);
  runApp(
    MaterialApp(
      home: Scaffold(body: Center(child: Text(result))),
    ),
  );
}

void _check(bool condition, String description) {
  if (!condition) throw StateError(description);
  debugPrint('PASS: $description');
}

Future<void> _run() async {
  final directory = await Directory.systemTemp.createTemp('vakildesk-credit-');
  final filename = path.join(directory.path, 'synthetic.db');
  Database? open;
  Future<Database> database() async => open!;
  final now = DateTime.utc(2026, 12, 11);
  const provider = 'synthetic';
  const caseId = 'TEST-CASE-104-2026';
  const usage = 'judicial_api_usage';

  PersistentApiCreditRepository ledger({
    String name = provider,
    bool simulated = true,
  }) => PersistentApiCreditRepository(
    databaseProvider: database,
    provider: name,
    isSimulated: simulated,
  );

  Future<int?> reserve(
    PersistentApiCreditRepository credits,
    String id, {
    bool emergency = false,
    int units = 1,
  }) => credits.reserve(
    externalCaseId: id,
    requestType: 'fetchCase',
    costUnits: units,
    now: now,
    allowEmergency: emergency,
  );

  try {
    open = await openDatabase(
      filename,
      version: 11,
      onCreate: (db, _) => JudicialApiSchema.createTables(db),
    );
    final legacyId = await open.insert(usage, {
      'provider': provider,
      'externalCaseId': 'LEGACY',
      'requestType': 'fetchCase',
      'costUnits': 1,
      'requestStatus': 'Pending',
      'requestedAt': now.toIso8601String(),
    });
    await open.close();
    open = null;
    open = await openDatabase(
      filename,
      version: JudicialApiSchema.version,
      onUpgrade: (db, oldVersion, _) async {
        _check(oldVersion == 11, 'Opened the synthetic V11 database');
        await JudicialApiSchema.upgradeCreditAccounting(db);
      },
    );
    final credits = ledger();
    await credits.configure(totalUnits: 6, reserveUnits: 1);
    _check(
      (await credits.balance()).reservedUnits == 1,
      'Legacy pending hold preserved',
    );
    await credits.recoverInterrupted(legacyId, now: now);
    _check(
      (await credits.balance()).consumedUnits == 1,
      'Legacy uncertain usage charged',
    );

    final competing = await Future.wait([
      reserve(credits, 'SAME', units: 3),
      reserve(ledger(), 'SAME', units: 3),
    ]);
    _check(
      competing.whereType<int>().length == 1,
      'Concurrent case reservation serialized',
    );
    final active = competing.whereType<int>().single;
    try {
      await open.insert(usage, {
        'provider': provider,
        'externalCaseId': 'SAME',
        'requestType': 'fetchCase',
        'costUnits': 1,
        'requestStatus': 'Pending',
        'requestedAt': now.toIso8601String(),
        'dispatchState': 'Reserved',
      });
      throw StateError('SQLite accepted a duplicate active case');
    } on DatabaseException catch (error) {
      _check(
        error.isUniqueConstraintError(),
        'SQLite independently enforces active uniqueness',
      );
    }
    await credits.markDispatched(active);
    final undispatched = (await reserve(credits, 'UNSENT'))!;
    _check(
      await reserve(credits, 'EXHAUSTED') == null,
      'Normal budget exhausted',
    );
    final emergency = (await reserve(credits, 'EMERGENCY', emergency: true))!;
    await credits.cancel(emergency, now: now);

    await open.close();
    open = null;
    open = await openDatabase(filename, version: JudicialApiSchema.version);
    final restarted = ledger();
    _check(
      (await restarted.balance()).reservedUnits == 4,
      'Reservations survive connection reopen',
    );
    await restarted.recoverInterrupted(undispatched, now: now);
    await restarted.recoverInterrupted(active, now: now);
    await restarted.complete(active, now: now);
    _check(
      (await restarted.balance()).consumedUnits == 4,
      'Interrupted dispatch charged exactly once',
    );
    _check(
      (await restarted.balance()).reservedUnits == 0,
      'Recovery releases holds',
    );

    final realUsage = ledger(simulated: false);
    final other = ledger(name: 'other');
    await realUsage.configure(totalUnits: 1);
    await other.configure(totalUnits: 1);
    _check(
      (await realUsage.balance()).consumedUnits == 0 &&
          (await other.balance()).consumedUnits == 0,
      'Provider and mode usage isolated',
    );

    final client = MockJudicialApiClient(responseDelay: Duration.zero);
    final cache = PersistentJudicialCaseCache(
      databaseProvider: database,
      provider: provider,
      clock: () => now,
    );
    final failures = PersistentJudicialFailureRepository(
      databaseProvider: database,
      provider: provider,
    );
    JudicialRetrievalService service() => JudicialRetrievalService(
      apiClient: client,
      cache: JudicialCaseCache(),
      persistentCache: cache,
      failureRepository: failures,
      creditRepository: ledger(),
      clock: () => now,
    );
    final results = await Future.wait([
      service().retrieveCase(externalCaseId: caseId),
      service().retrieveCase(externalCaseId: caseId),
    ]);
    _check(
      results.where((result) => result.apiRequestAttempted).length == 1 &&
          client.requestCount == 1 &&
          results.any(
            (result) => result.status == JudicialRetrievalStatus.apiSuccess,
          ),
      'Concurrent services dispatch the synthetic case once',
    );
    final hit = await service().retrieveCase(externalCaseId: caseId);
    _check(
      hit.status == JudicialRetrievalStatus.freshCache,
      'Fresh SQLite cache bypasses accounting',
    );
    final blocked = await service().retrieveCase(externalCaseId: 'BLOCKED');
    _check(
      !blocked.apiRequestAttempted && await failures.get('BLOCKED') == null,
      'Budget denial releases the durable failure reservation',
    );
    _check(
      client.requestCount == 1 &&
          (await restarted.balance()).consumedUnits == 5,
      'Cache hits and blocked requests record no additional usage',
    );
    await restarted.configure(totalUnits: 8, reserveUnits: 1);
    client.nextFailure = ApiFailureType.network;
    final failed = await service().retrieveCase(externalCaseId: 'BACKOFF');
    final deferred = await service().retrieveCase(externalCaseId: 'BACKOFF');
    _check(
      failed.status == JudicialRetrievalStatus.failed &&
          deferred.status == JudicialRetrievalStatus.retryDeferred &&
          client.requestCount == 2 &&
          (await restarted.balance()).consumedUnits == 6,
      'Failed dispatch is charged once and deferred retry is free',
    );

    await open.update(
      usage,
      {'requestedAt': 'invalid'},
      where: 'id = ?',
      whereArgs: [legacyId],
    );
    final malformed = await service().retrieveCase(externalCaseId: 'MALFORMED');
    _check(
      !malformed.apiRequestAttempted && client.requestCount == 2,
      'Malformed SQLite usage blocks new dispatches',
    );
  } finally {
    try {
      await open?.close();
    } finally {
      await directory.delete(recursive: true);
    }
  }
}
