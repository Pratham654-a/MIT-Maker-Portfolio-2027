import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:vakildesk/ecourts/cache/judicial_case_cache.dart';
import 'package:vakildesk/ecourts/cache/persistent_api_credit_repository.dart';
import 'package:vakildesk/ecourts/cache/persistent_judicial_failure_repository.dart';
import 'package:vakildesk/ecourts/models/api_failure.dart';
import 'package:vakildesk/ecourts/models/judicial_case_record.dart';
import 'package:vakildesk/ecourts/models/judicial_retrieval_result.dart';
import 'package:vakildesk/ecourts/services/judicial_retrieval_service.dart';
import 'package:vakildesk/ecourts/services/mock_judicial_api_client.dart';

const usage = 'judicial_api_usage';
const budgets = 'judicial_api_budgets';
const caseId = 'TEST-CASE-104-2026';
final now = DateTime.utc(2026, 12, 11);

// The Android runner exercises actual SQLite locking and migration.
class _Store extends Fake implements Database, Transaction {
  final tables = <String, List<Map<String, Object?>>>{};
  Future<void> _tail = Future.value();
  bool unavailable = false;
  String? rejectedDispatchState;
  bool loseDispatchAcknowledgement = false;
  int nextId = 0;

  List<Map<String, Object?>> table(String name) =>
      tables.putIfAbsent(name, () => []);

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction) action, {
    bool? exclusive,
  }) async {
    expect(exclusive, isNot(false));
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    await previous;
    try {
      if (unavailable) throw StateError('Storage unavailable');
      return await action(this);
    } finally {
      done.complete();
    }
  }

  bool matches(Map<String, Object?> row, String? where, List<Object?>? args) {
    final conditions = where!.split(' AND ');
    for (var i = 0; i < conditions.length; i++) {
      if (row[conditions[i].split(' = ').first] != args![i]) return false;
    }
    return true;
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String tableName, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async =>
      table(tableName)
          .where((row) => matches(row, where, whereArgs))
          .map(Map<String, Object?>.of)
          .toList();

  @override
  Future<int> insert(
    String tableName,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    final row = Map<String, Object?>.of(values);
    if (conflictAlgorithm == ConflictAlgorithm.replace) {
      final scopeKey = tableName == budgets ? 'isSimulated' : 'externalCaseId';
      table(tableName).removeWhere(
        (old) =>
            old['provider'] == row['provider'] &&
            old[scopeKey] == row[scopeKey],
      );
    }
    if (tableName == usage) row['id'] = ++nextId;
    table(tableName).add(row);
    return nextId;
  }

  @override
  Future<int> update(
    String tableName,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    if (rejectedDispatchState != null &&
        values['dispatchState'] == rejectedDispatchState) {
      throw StateError('Storage update failed');
    }
    final rows = table(tableName)
        .where((row) => matches(row, where, whereArgs))
        .toList();
    for (final row in rows) {
      row.addAll(values);
    }
    if (loseDispatchAcknowledgement &&
        values['dispatchState'] == 'Dispatched') {
      // Model a committed dispatch whose acknowledgement never reaches Dart.
      throw StateError('Dispatch acknowledgement lost');
    }
    return rows.length;
  }

  @override
  Future<int> delete(
    String tableName, {
    String? where,
    List<Object?>? whereArgs,
  }) async {
    final rows = table(tableName);
    final before = rows.length;
    rows.removeWhere((row) => matches(row, where, whereArgs));
    return before - rows.length;
  }
}

void main() {
  late _Store store;
  late PersistentApiCreditRepository credits;

  PersistentApiCreditRepository repository({
    String provider = 'synthetic',
    bool simulated = true,
  }) => PersistentApiCreditRepository(
    databaseProvider: () async => store,
    provider: provider,
    isSimulated: simulated,
  );

  Future<int?> reserve(
    String id, {
    int units = 1,
    bool emergency = false,
    PersistentApiCreditRepository? ledger,
    String type = 'fetchCase',
  }) => (ledger ?? credits).reserve(
    externalCaseId: id,
    requestType: type,
    costUnits: units,
    now: now,
    allowEmergency: emergency,
  );

  JudicialRetrievalService service(
    MockJudicialApiClient client, {
    PersistentJudicialFailureRepository? failures,
  }) => JudicialRetrievalService(
    apiClient: client,
    cache: JudicialCaseCache(),
    failureRepository: failures,
    creditRepository: credits,
    clock: () => now,
  );

  setUp(() {
    store = _Store();
    credits = repository();
  });

  test('balance and grouped outcomes survive repository recreation', () async {
    await credits.configure(totalUnits: 10, reserveUnits: 2);
    final id = (await reserve('A', units: 3))!;
    await credits.markDispatched(id);
    final recreated = repository();
    expect(await recreated.balance(), (
      totalUnits: 10,
      reserveUnits: 2,
      consumedUnits: 0,
      reservedUnits: 3,
      remainingUnits: 10,
      availableUnits: 5,
      emergencyAvailableUnits: 7,
    ));
    await recreated.complete(id, now: now);
    await credits.complete(id, now: now, failureType: 'duplicate');
    await reserve('B', units: 2, type: 'fetchOrders');
    final summary = await recreated.summarize();
    expect(
      summary[(
        provider: 'synthetic',
        isSimulated: true,
        requestType: 'fetchCase',
        dateUtc: now,
        outcome: ApiRequestOutcome.success,
      )],
      (requests: 1, consumedUnits: 3, reservedUnits: 0),
    );
    expect(
      summary[(
        provider: 'synthetic',
        isSimulated: true,
        requestType: 'fetchOrders',
        dateUtc: now,
        outcome: ApiRequestOutcome.pending,
      )],
      (requests: 1, consumedUnits: 0, reservedUnits: 2),
    );
    expect((await recreated.balance()).remainingUnits, 7);
  });

  test('concurrent reservations enforce case and emergency limits', () async {
    await credits.configure(totalUnits: 5, reserveUnits: 2);
    final results = await Future.wait([
      reserve('A', units: 2),
      reserve('A', ledger: repository()),
      reserve('B', ledger: repository()),
      reserve('C', units: 2),
    ]);
    expect(results.whereType<int>(), hasLength(2));
    expect(results[1], isNull);
    expect(results[3], isNull);
    expect(await reserve('C'), isNull);
    expect(await reserve('C', units: 2, emergency: true), isNotNull);
    expect(await reserve('D', emergency: true), isNull);
    expect((await credits.balance()).reservedUnits, 5);
  });

  test(
    'provider and simulated versus real scopes have independent balances',
    () async {
      final other = repository(provider: 'other');
      final realLedger = repository(simulated: false);
      await credits.configure(totalUnits: 1);
      await other.configure(totalUnits: 1);
      await realLedger.configure(totalUnits: 1);
      final id = (await reserve('A'))!;
      await credits.markDispatched(id);
      await credits.complete(id, now: now, failureType: 'network');
      expect(await reserve('A', ledger: other), isNotNull);
      expect(await reserve('A', ledger: realLedger), isNotNull);
      expect(await reserve('B'), isNull);
      await expectLater(realLedger.complete(id, now: now), throwsStateError);
      expect((await realLedger.balance()).consumedUnits, 0);
    },
  );

  test('cancellation releases units and interrupted dispatch settles conservatively', () async {
    await credits.configure(totalUnits: 5);
    final cancelled = (await reserve('A'))!;
    await credits.cancel(cancelled, now: now);
    await credits.cancel(cancelled, now: now);
    final unsent = (await reserve('A', units: 2))!;
    final dispatched = (await reserve('B', units: 3))!;
    await credits.markDispatched(dispatched);
    await expectLater(credits.markDispatched(dispatched), throwsStateError);
    await expectLater(credits.cancel(dispatched, now: now), throwsStateError);
    final recreated = repository();
    expect(
      (await recreated.pendingRequests()).map((row) => row.id),
      unorderedEquals([unsent, dispatched]),
    );
    expect(await reserve('B', ledger: recreated), isNull);
    await recreated.recoverInterrupted(unsent, now: now);
    await recreated.recoverInterrupted(dispatched, now: now);
    await recreated.recoverInterrupted(dispatched, now: now);
    final balance = await recreated.balance();
    expect(balance.reservedUnits, 0);
    expect(balance.consumedUnits, 3);
    expect(balance.availableUnits, 2);
  });

  test('storage errors and malformed ledger rows block the client', () async {
    await credits.configure(totalUnits: 5);
    final client = MockJudicialApiClient(responseDelay: Duration.zero);
    final retrieval = service(client);
    store.unavailable = true;
    expect(
      (await retrieval.retrieveCase(externalCaseId: caseId)).status,
      JudicialRetrievalStatus.blocked,
    );
    store.unavailable = false;
    await reserve('A');
    store.table(usage).single['requestedAt'] = 'invalid';
    expect(
      (await retrieval.retrieveCase(externalCaseId: caseId)).status,
      JudicialRetrievalStatus.blocked,
    );
    expect(client.requestCount, 0);
    expect(store.table(usage), hasLength(1));
  });

  test(
    'failed dispatch write prevents the client and preserves a hold',
    () async {
      await credits.configure(totalUnits: 5);
      final client = MockJudicialApiClient(responseDelay: Duration.zero);
      store.rejectedDispatchState = 'Dispatched';
      final result = await service(client).retrieveCase(externalCaseId: caseId);
      expect(result.apiRequestAttempted, false);
      expect(client.requestCount, 0);
      expect((await credits.balance()).reservedUnits, 1);
    },
  );

  test('failed completion preserves the dispatched hold', () async {
    await credits.configure(totalUnits: 5);
    final client = MockJudicialApiClient(responseDelay: Duration.zero);
    // Allow dispatch, then reject the terminal update from inside the client.
    final retrieval = JudicialRetrievalService(
      apiClient: _CompletionFailureClient(client, store),
      cache: JudicialCaseCache(),
      creditRepository: credits,
      clock: () => now,
    );
    final result = await retrieval.retrieveCase(externalCaseId: caseId);
    expect(result.apiRequestAttempted, true);
    expect(client.requestCount, 1);
    expect((await credits.balance()).reservedUnits, 1);
  });

  test(
    'fresh cache and exhausted budget create no extra cost or rows',
    () async {
      await credits.configure(totalUnits: 1);
      final client = MockJudicialApiClient(responseDelay: Duration.zero);
      final retrieval = service(client);
      expect(
        (await retrieval.retrieveCase(externalCaseId: caseId)).status,
        JudicialRetrievalStatus.apiSuccess,
      );
      expect(
        (await retrieval.retrieveCase(externalCaseId: caseId)).status,
        JudicialRetrievalStatus.freshCache,
      );
      expect(
        (await retrieval.retrieveCase(externalCaseId: 'OTHER')).status,
        JudicialRetrievalStatus.blocked,
      );
      expect(client.requestCount, 1);
      expect(store.table(usage), hasLength(1));
      expect((await credits.balance()).consumedUnits, 1);
    },
  );

  test('failure backoff and budget denial do not create usage rows', () async {
    final failures = PersistentJudicialFailureRepository(
      databaseProvider: () async => store,
      provider: 'synthetic',
    );
    await credits.configure(totalUnits: 1);
    final client = MockJudicialApiClient(responseDelay: Duration.zero)
      ..nextFailure = ApiFailureType.network;
    expect(
      (await service(
        client,
        failures: failures,
      ).retrieveCase(externalCaseId: caseId)).status,
      JudicialRetrievalStatus.failed,
    );
    expect(
      (await service(
        client,
        failures: failures,
      ).retrieveCase(externalCaseId: caseId)).status,
      JudicialRetrievalStatus.retryDeferred,
    );
    expect(
      (await service(
        client,
        failures: failures,
      ).retrieveCase(externalCaseId: 'EXHAUSTED')).status,
      JudicialRetrievalStatus.blocked,
    );
    expect(await failures.get('EXHAUSTED'), isNull);
    expect(client.requestCount, 1);
    expect(store.table(usage), hasLength(1));
    expect((await credits.balance()).consumedUnits, 1);
  });

  test('missing and malformed provider budgets fail closed', () async {
    final client = MockJudicialApiClient(responseDelay: Duration.zero);
    final retrieval = service(client);
    expect(
      (await retrieval.retrieveCase(externalCaseId: caseId)).status,
      JudicialRetrievalStatus.blocked,
    );
    await credits.configure(totalUnits: 2);
    store.table(budgets).single['reserveUnits'] = 3;
    expect(
      (await retrieval.retrieveCase(externalCaseId: caseId)).status,
      JudicialRetrievalStatus.blocked,
    );
    expect(client.requestCount, 0);
    expect(store.table(usage), isEmpty);
  });

  test(
    'reconfiguration preserves holds and blocks new oversubscription',
    () async {
      await credits.configure(totalUnits: 8, reserveUnits: 2);
      final normal = (await reserve('normal', units: 6))!;
      final emergency = (await reserve(
        'emergency',
        units: 2,
        emergency: true,
      ))!;
      await repository().configure(totalUnits: 3, reserveUnits: 1);
      final reduced = await credits.balance();
      expect(reduced.reservedUnits, 8);
      expect(reduced.availableUnits, 0);
      expect(reduced.emergencyAvailableUnits, 0);
      expect(await reserve('new', emergency: true), isNull);
      await credits.markDispatched(normal);
      expect(await credits.complete(normal, now: now), isTrue);
      expect(await credits.cancel(emergency, now: now), isTrue);
      expect((await credits.balance()).consumedUnits, 6);
      expect(await reserve('new', emergency: true), isNull);
      await credits.configure(totalUnits: 8, reserveUnits: 2);
      expect(await reserve('new'), isNull);
      expect(await reserve('new', units: 2, emergency: true), isNotNull);
    },
  );

  test('dispatch revalidates the budget after reserving', () async {
    await credits.configure(totalUnits: 2);
    final id = (await reserve(caseId))!;
    store.table(budgets).single['reserveUnits'] = 3;
    await expectLater(credits.markDispatched(id), throwsFormatException);
    expect(
      (await credits.pendingRequests()).single.mayHaveBeenDispatched,
      isFalse,
    );
    expect(await credits.cancel(id, now: now), isTrue);
  });

  test('corruption in a known other billing mode stays isolated', () async {
    final real = repository(simulated: false);
    await real.configure(totalUnits: 2);
    await credits.configure(totalUnits: 2);
    await reserve('real', ledger: real);
    store.table(usage).single['requestedAt'] = 'invalid';
    expect(await reserve('simulation'), isNotNull);
    await expectLater(real.balance(), throwsFormatException);
    store.table(usage).first['isSimulated'] = 3;
    await expectLater(credits.balance(), throwsFormatException);
  });

  test(
    'lost dispatch acknowledgement holds credits without calling the client',
    () async {
      await credits.configure(totalUnits: 2);
      store.loseDispatchAcknowledgement = true;
      final client = MockJudicialApiClient(responseDelay: Duration.zero);
      expect(
        (await service(client).retrieveCase(externalCaseId: caseId))
            .apiRequestAttempted,
        isFalse,
      );
      expect(client.requestCount, 0);
      final interrupted = (await credits.pendingRequests()).single;
      expect(interrupted.mayHaveBeenDispatched, isTrue);
      expect(
        await credits.recoverInterrupted(interrupted.id, now: now),
        isTrue,
      );
      expect(
        await credits.recoverInterrupted(interrupted.id, now: now),
        isFalse,
      );
      expect((await credits.balance()).consumedUnits, 1);
    },
  );

  test(
    'obsolete ownership cannot settle a replacement or publish its response',
    () async {
      await credits.configure(totalUnits: 3);
      final client = _PausedClient();
      final retrieval = service(client);
      final original = retrieval.retrieveCase(externalCaseId: caseId);
      await client.entered.future;
      final old = (await credits.pendingRequests()).single.id;
      expect(await credits.recoverInterrupted(old, now: now), isTrue);
      final replacement = (await reserve(caseId))!;
      expect(replacement, isNot(old));
      await expectLater(credits.markDispatched(old), throwsStateError);
      await expectLater(credits.cancel(old, now: now), throwsStateError);
      expect(await credits.complete(old, now: now), isFalse);
      client.release.complete();
      expect((await original).status, JudicialRetrievalStatus.blocked);
      expect(retrieval.cache.get(caseId), isNull);
      expect((await credits.pendingRequests()).single.id, replacement);
      expect((await credits.balance()).consumedUnits, 1);
    },
  );

  test(
    'legacy pending recovery moves the original hold exactly once',
    () async {
      await credits.configure(totalUnits: 6);
      for (var i = 0; i < 2; i++) {
        await store.insert(usage, {
          'provider': 'synthetic',
          'isSimulated': 1,
          'externalCaseId': caseId,
          'requestType': 'fetchCase',
          'costUnits': 2,
          'requestStatus': 'Pending',
          'dispatchState': 'Legacy',
          'requestedAt': i == 0
              ? '2026-12-11T00:00:00Z'
              : '2026-12-11T00:00:00.000000Z',
        });
      }
      expect(await reserve(caseId), isNull);
      expect((await credits.balance()).reservedUnits, 4);
      for (final pending in await credits.pendingRequests()) {
        expect(await credits.recoverInterrupted(pending.id, now: now), isTrue);
        expect(await credits.recoverInterrupted(pending.id, now: now), isFalse);
        expect(await credits.complete(pending.id, now: now), isFalse);
      }
      expect((await credits.balance()).reservedUnits, 0);
      expect((await credits.balance()).consumedUnits, 4);
    },
  );

  test(
    'completion and recovery racing for a dispatched hold settle once',
    () async {
      await credits.configure(totalUnits: 2);
      final id = (await reserve(caseId, units: 2))!;
      await credits.markDispatched(id);
      final winners = await Future.wait([
        credits.complete(id, now: now),
        repository().recoverInterrupted(id, now: now),
      ]);
      expect(winners.where((accepted) => accepted), hasLength(1));
      final balance = await credits.balance();
      expect(balance.consumedUnits, 2);
      expect(balance.reservedUnits, 0);
      expect((await credits.summarize()).values.single.requests, 1);
    },
  );
}

class _PausedClient extends MockJudicialApiClient {
  _PausedClient() : super(responseDelay: Duration.zero);

  final entered = Completer<void>();
  final release = Completer<void>();

  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) async {
    entered.complete();
    await release.future;
    return super.fetchCase(externalCaseId: externalCaseId);
  }
}

class _CompletionFailureClient extends MockJudicialApiClient {
  _CompletionFailureClient(this.delegate, this.store);

  final MockJudicialApiClient delegate;
  final _Store store;

  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) {
    store.rejectedDispatchState = 'Dispatched';
    return delegate.fetchCase(externalCaseId: externalCaseId);
  }
}
