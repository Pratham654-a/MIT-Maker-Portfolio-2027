import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:vakildesk/ecourts/cache/judicial_cache_entry.dart';
import 'package:vakildesk/ecourts/cache/judicial_case_cache.dart';
import 'package:vakildesk/ecourts/cache/persistent_judicial_case_cache.dart';
import 'package:vakildesk/ecourts/cache/persistent_judicial_failure_repository.dart';
import 'package:vakildesk/ecourts/models/api_failure.dart';
import 'package:vakildesk/ecourts/models/judicial_case_record.dart';
import 'package:vakildesk/ecourts/models/judicial_retrieval_result.dart';
import 'package:vakildesk/ecourts/policies/failure_aware_refresh_policy.dart';
import 'package:vakildesk/ecourts/services/api_credit_budget.dart';
import 'package:vakildesk/ecourts/services/judicial_api_client.dart';
import 'package:vakildesk/ecourts/services/judicial_retrieval_service.dart';

const _id = 'SYNTHETIC-FAILURE';
const _table = 'judicial_api_failures';
const _identity = 'provider = ? AND externalCaseId = ?';
const _network = ApiFailure(type: ApiFailureType.network, message: 'Offline');

// Exercises repository serialization and the service on hosts without the
// sqflite plugin. The Android runner exercises the native SQLite transaction.
class _Database extends Fake implements Database, Transaction {
  final rows = <(String, String), Map<String, Object?>>{};
  Future<void> _tail = Future.value();
  bool failRead = false;
  bool failInsert = false;
  bool failUpdate = false;
  bool failDelete = false;
  Future<void> Function()? beforeRead;
  Future<void> Function()? beforeUpdate;
  Future<void> Function()? beforeDelete;
  Future<void> Function()? afterTransaction;

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction txn) action, {
    bool? exclusive,
  }) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    await previous;
    final snapshot = Map.of(rows);
    final T result;
    try {
      result = await action(this);
    } catch (_) {
      rows
        ..clear()
        ..addAll(snapshot);
      rethrow;
    } finally {
      done.complete();
    }
    await afterTransaction?.call();
    return result;
  }

  (String, String) _key(String table, String? where, List<Object?>? args) {
    expect(table, _table);
    expect(
      where,
      args!.length == 2 ? _identity : '$_identity AND failureType = ?',
    );
    return (args[0] as String, args[1] as String);
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    await beforeRead?.call();
    if (failRead) throw StateError('SQLite read failed');
    final row = rows[_key(table, where, whereArgs)];
    return row == null ? [] : [Map.of(row)];
  }

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    if (failInsert) throw StateError('SQLite insert failed');
    expect(table, _table);
    expect(conflictAlgorithm, ConflictAlgorithm.replace);
    rows[(values['provider'] as String, values['externalCaseId'] as String)] =
        Map.of(values);
    return 1;
  }

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    await beforeUpdate?.call();
    if (failUpdate) throw StateError('SQLite update failed');
    final key = _key(table, where, whereArgs);
    final row = rows[key];
    if (row == null || row['failureType'] != whereArgs![2]) return 0;
    rows[key] = {...row, ...values};
    return 1;
  }

  @override
  Future<int> delete(
    String table, {
    String? where,
    List<Object?>? whereArgs,
  }) async {
    await beforeDelete?.call();
    if (failDelete) throw StateError('SQLite delete failed');
    final key = _key(table, where, whereArgs);
    if (whereArgs!.length == 3 && rows[key]?['failureType'] != whereArgs[2]) {
      return 0;
    }
    return rows.remove(key) == null ? 0 : 1;
  }
}

class _Api implements JudicialApiClient {
  _Api(this.clock);

  final DateTime Function() clock;
  int calls = 0;
  ApiFailure? failure = _network;
  Completer<void>? started;
  Completer<void>? resume;

  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) async {
    calls++;
    started?.complete();
    await resume?.future;
    final error = failure;
    if (error != null) throw error;
    return _record(externalCaseId, clock());
  }
}

JudicialCaseRecord _record(String id, DateTime at) {
  return JudicialCaseRecord(
    externalCaseId: id,
    caseNumber: '1/2026',
    courtName: 'Synthetic Court',
    sourceName: 'Simulated API',
    fetchedAt: at,
  );
}

void main() {
  late DateTime now;
  late _Database db;
  late _Api api;
  late ApiCreditBudget budget;

  setUp(() {
    now = DateTime.utc(2026, 12, 12);
    db = _Database();
    api = _Api(() => now);
    budget = ApiCreditBudget(totalUnits: 10);
  });

  PersistentJudicialFailureRepository repository([String provider = 'a']) {
    return PersistentJudicialFailureRepository(
      provider: provider,
      databaseProvider: () async => db,
    );
  }

  JudicialRetrievalService service({
    String provider = 'a',
    PersistentJudicialCaseCache? diskCache,
  }) {
    return JudicialRetrievalService(
      apiClient: api,
      cache: JudicialCaseCache(),
      persistentCache: diskCache,
      failureRepository: repository(provider),
      budget: budget,
      clock: () => now,
    );
  }

  JudicialCaseRecord seedMemory(
    JudicialRetrievalService service,
    Duration age,
  ) {
    final at = now.subtract(age);
    final record = _record(_id, at);
    service.cache.put(
      JudicialCacheEntry(
        record: record,
        cachedAt: at,
        expiresAt: at.add(const Duration(hours: 6)),
      ),
    );
    return record;
  }

  test(
    'Restores count, HTTP status and retry deadline after recreation',
    () async {
      api.failure = const ApiFailure(
        type: ApiFailureType.serverError,
        statusCode: 503,
        message: 'Simulated HTTP error',
      );
      final result = await service().retrieveCase(externalCaseId: ' $_id ');
      expect(result.status, JudicialRetrievalStatus.failed);
      final restored = (await repository(' a ').get(' $_id '))!;
      expect(restored.lastFailure.type, ApiFailureType.serverError);
      expect(restored.lastFailure.statusCode, 503);
      expect(restored.lastFailedAt, now);
      expect(restored.consecutiveFailures, 1);
      expect(
        restored.decision.nextRetryAt,
        now.add(const Duration(seconds: 30)),
      );
      final recreated = service();
      final deferred = await recreated.retrieveCase(externalCaseId: _id);
      expect(deferred.status, JudicialRetrievalStatus.retryDeferred);
      expect(deferred.nextRetryAt, restored.decision.nextRetryAt);
      expect(recreated.getFailureState(_id)?.consecutiveFailures, 1);
      expect(api.calls, 1);
      expect(budget.consumedUnits, 1);
    },
  );

  test(
    'Blocks one microsecond before deadline and increments at deadline',
    () async {
      final first = await service().retrieveCase(externalCaseId: _id);
      now = first.nextRetryAt!.subtract(const Duration(microseconds: 1));
      expect(
        (await service().retrieveCase(externalCaseId: _id)).status,
        JudicialRetrievalStatus.retryDeferred,
      );
      expect(budget.consumedUnits, 1);
      now = first.nextRetryAt!;
      final second = await service().retrieveCase(externalCaseId: _id);
      expect(second.status, JudicialRetrievalStatus.failed);
      expect(second.nextRetryAt, now.add(const Duration(minutes: 1)));
      expect((await repository().get(_id))?.consecutiveFailures, 2);
      expect(budget.consumedUnits, 2);
    },
  );

  test(
    'Successful retry clears persisted state and resets the next failure count',
    () async {
      final first = await service().retrieveCase(externalCaseId: _id);
      now = first.nextRetryAt!;
      api.failure = null;
      final retry = service();
      expect(
        (await retry.retrieveCase(externalCaseId: _id)).status,
        JudicialRetrievalStatus.apiSuccess,
      );
      expect(await repository().get(_id), isNull);
      expect(retry.getFailureState(_id), isNull);
      api.failure = _network;
      await service().retrieveCase(externalCaseId: _id);
      expect((await repository().get(_id))?.consecutiveFailures, 1);
    },
  );

  for (final (type, status) in [
    (ApiFailureType.unauthorized, 401),
    (ApiFailureType.forbidden, 403),
    (ApiFailureType.serverError, 401),
  ]) {
    test(
      'Permanent restriction survives recreation for ${type.name} HTTP $status',
      () async {
        api.failure = ApiFailure(
          type: type,
          statusCode: status,
          message: 'Denied',
        );
        await service().retrieveCase(externalCaseId: _id);
        now = now.add(const Duration(days: 90));
        final result = await service().retrieveCase(externalCaseId: _id);
        expect(result.status, JudicialRetrievalStatus.blocked);
        expect(result.failure?.statusCode, status);
        expect(result.nextRetryAt, isNull);
        expect(api.calls, 1);
        expect(budget.consumedUnits, 1);
      },
    );
  }

  test(
    'Provider Retry-After survives recreation for the same provider and case',
    () async {
      api.failure = const ApiFailure(
        type: ApiFailureType.rateLimited,
        statusCode: 429,
        retryAfter: Duration(hours: 2),
        message: 'Simulated rate limit',
      );
      final until = now.add(const Duration(hours: 2));
      expect(
        (await service().retrieveCase(externalCaseId: _id)).nextRetryAt,
        until,
      );
      now = now.add(const Duration(minutes: 31));
      final deferred = await service().retrieveCase(externalCaseId: _id);
      expect(deferred.status, JudicialRetrievalStatus.retryDeferred);
      expect(deferred.nextRetryAt, until);
      expect(deferred.failure?.statusCode, 429);
      expect(budget.consumedUnits, 1);
    },
  );

  test(
    'Provider rows and explicit clearing are isolated for identical IDs',
    () async {
      await service().retrieveCase(externalCaseId: _id);
      expect(await repository('b').get(_id), isNull);
      final other = await service(provider: 'b')
          .retrieveCase(externalCaseId: _id);
      expect(other.status, JudicialRetrievalStatus.failed);
      await repository('b').clear(' $_id ');
      expect(await repository('b').get(_id), isNull);
      expect((await repository().get(_id))?.consecutiveFailures, 1);
      expect(budget.consumedUnits, 2);
    },
  );

  test('Cache and failure repository cannot use different providers', () {
    final disk = PersistentJudicialCaseCache(
      databaseProvider: () async => db,
      provider: 'b',
    );
    expect(() => service(diskCache: disk), throwsArgumentError);
  });

  for (final (column, value) in <(String, Object?)>[
    ('failureType', 'unrecognized'),
    ('failureType', 'unauthorized'),
    ('statusCode', 403),
    ('statusCode', 600),
    ('lastFailedAt', '2026-02-31T00:00:00.000Z'),
    ('lastFailedAt', '2026-12-12T00:00:00.000'),
    ('nextRetryAt', '2026-12-11T00:00:00.000Z'),
    ('nextRetryAt', null),
    ('retryAllowed', 0),
    ('retryAllowed', 2),
    ('consecutiveFailures', 0),
    ('consecutiveFailures', 1.5),
  ]) {
    test(
      'Malformed $column value $value fails closed and is retained',
      () async {
        await service().retrieveCase(externalCaseId: _id);
        now = now.add(const Duration(days: 1));
        final row = db.rows[('a', _id)]!;
        row[column] = value;
        await expectLater(repository().get(_id), throwsFormatException);
        final blocked = await service().retrieveCase(externalCaseId: _id);
        expect(blocked.status, JudicialRetrievalStatus.blocked);
        expect(blocked.apiRequestAttempted, isFalse);
        expect(db.rows[('a', _id)], same(row));
        expect(budget.consumedUnits, 1);
      },
    );
  }

  test('Fresh memory bypasses a failure-store outage', () async {
    final retrieval = service();
    final record = seedMemory(retrieval, Duration.zero);
    db.failRead = true;
    final result = await retrieval.retrieveCase(externalCaseId: _id);
    expect(result.status, JudicialRetrievalStatus.freshCache);
    expect(result.record, same(record));
    expect(api.calls, 0);
  });

  test(
    'Failure-store read error serves eligible stale memory without spending',
    () async {
      final retrieval = service();
      final record = seedMemory(retrieval, const Duration(days: 1));
      db.failRead = true;
      final result = await retrieval.retrieveCase(externalCaseId: _id);
      expect(result.status, JudicialRetrievalStatus.staleCache);
      expect(result.record, same(record));
      expect(result.apiRequestAttempted, isFalse);
      expect(budget.consumedUnits, 0);
    },
  );

  test(
    'Stale memory ages out while a failure-store read is suspended',
    () async {
      final retrieval = service();
      seedMemory(retrieval, const Duration(days: 7));
      final reading = Completer<void>();
      final release = Completer<void>();
      db.beforeRead = () {
        reading.complete();
        return release.future;
      };
      final pending = retrieval.retrieveCase(externalCaseId: _id);
      await reading.future;
      now = now.add(const Duration(microseconds: 1));
      db.failRead = true;
      release.complete();
      final result = await pending;
      expect(result.status, JudicialRetrievalStatus.blocked);
      expect(result.record, isNull);
      expect(retrieval.cache.contains(_id), isFalse);
      expect(budget.consumedUnits, 0);
    },
  );

  test(
    'A failed reservation write blocks before spending or calling the API',
    () async {
      db.failInsert = true;
      final result = await service().retrieveCase(externalCaseId: _id);
      expect(result.status, JudicialRetrievalStatus.blocked);
      expect(result.apiRequestAttempted, isFalse);
      expect(await repository().get(_id), isNull);
      expect(api.calls, 0);
      expect(budget.consumedUnits, 0);
    },
  );

  test(
    'A failed failure write leaves a durable block across service recreation',
    () async {
      db.failUpdate = true;
      api.failure = const ApiFailure(
        type: ApiFailureType.unauthorized,
        message: 'Denied',
      );
      final result = await service().retrieveCase(externalCaseId: _id);
      expect(result.status, JudicialRetrievalStatus.blocked);
      expect(result.apiRequestAttempted, isTrue);
      expect(result.failure?.type, ApiFailureType.unauthorized);
      expect((await repository().get(_id))?.requiresIntervention, isTrue);
      db.failUpdate = false;
      expect(
        (await service().retrieveCase(externalCaseId: _id)).status,
        JudicialRetrievalStatus.blocked,
      );
      expect(api.calls, 1);
      expect(budget.consumedUnits, 1);
    },
  );

  test(
    'A failed clearing write does not publish new case data or allow retries',
    () async {
      final retrieval = service();
      final old = seedMemory(retrieval, const Duration(days: 1));
      api.failure = null;
      db.failDelete = true;
      final result = await retrieval.retrieveCase(externalCaseId: _id);
      expect(result.status, JudicialRetrievalStatus.staleCache);
      expect(result.record, same(old));
      expect(result.apiRequestAttempted, isTrue);
      expect(
        (await service().retrieveCase(externalCaseId: _id)).status,
        JudicialRetrievalStatus.blocked,
      );
      expect(api.calls, 1);
    },
  );

  test('Stale memory ages out while a failure update is suspended', () async {
    final retrieval = service();
    seedMemory(retrieval, const Duration(days: 7));
    final writing = Completer<void>();
    final release = Completer<void>();
    db.beforeUpdate = () {
      writing.complete();
      return release.future;
    };
    final pending = retrieval.retrieveCase(externalCaseId: _id);
    await writing.future;
    now = now.add(const Duration(microseconds: 1));
    release.complete();
    final result = await pending;
    expect(result.status, JudicialRetrievalStatus.failed);
    expect(result.record, isNull);
    expect(retrieval.cache.contains(_id), isFalse);
    expect((await repository().get(_id))?.consecutiveFailures, 1);
  });

  test(
    'Concurrent services preserve an in-progress update and the next counter',
    () async {
      final first = await service().retrieveCase(externalCaseId: _id);
      now = first.nextRetryAt!;
      api.started = Completer<void>();
      api.resume = Completer<void>();
      final pending = service().retrieveCase(externalCaseId: _id);
      await api.started!.future;
      final competing = await service().retrieveCase(externalCaseId: ' $_id ');
      expect(competing.status, JudicialRetrievalStatus.blocked);
      expect(competing.apiRequestAttempted, isFalse);
      expect(budget.consumedUnits, 2);
      api.resume!.complete();
      expect((await pending).nextRetryAt, now.add(const Duration(minutes: 1)));
      final restored = await repository().get(_id);
      expect(restored?.consecutiveFailures, 2);
      expect(restored?.lastFailure.type, ApiFailureType.network);
      expect(api.calls, 2);
    },
  );

  test(
    'An obsolete attempt cannot finish or clear a new reservation',
    () async {
      final store = repository();
      final first = await store.beginAttempt(
        _id,
        clock: () => now,
        canSpend: () => true,
      );
      await store.clear(_id);
      final second = await store.beginAttempt(
        _id,
        clock: () => now,
        canSpend: () => true,
      );
      await expectLater(
        store.completeSuccess(first.attempt!),
        throwsStateError,
      );
      await expectLater(
        store.recordFailure(
          first.attempt!,
          failure: _network,
          failedAt: now,
          policy: const FailureAwareRefreshPolicy(),
        ),
        throwsStateError,
      );
      expect((await store.get(_id))?.requiresIntervention, isTrue);
      await store.completeSuccess(second.attempt!);
      expect(await store.get(_id), isNull);
    },
  );

  test(
    'Budget exhaustion after reservation restores the previous failure',
    () async {
      final first = await service().retrieveCase(externalCaseId: _id);
      now = first.nextRetryAt!;
      db.afterTransaction = () async {
        expect(budget.tryConsume(9), isTrue);
      };
      final blocked = await service().retrieveCase(externalCaseId: _id);
      expect(blocked.failure?.type, ApiFailureType.budgetExceeded);
      expect(blocked.apiRequestAttempted, isFalse);
      final restored = await repository().get(_id);
      expect(restored?.consecutiveFailures, 1);
      expect(restored?.decision.nextRetryAt, first.nextRetryAt);
      expect(api.calls, 1);
    },
  );

  test(
    'API response ages out while successful failure clearing is suspended',
    () async {
      api.failure = null;
      final clearing = Completer<void>();
      final release = Completer<void>();
      db.beforeDelete = () {
        clearing.complete();
        return release.future;
      };
      final retrieval = service();
      final pending = retrieval.retrieveCase(externalCaseId: _id);
      await clearing.future;
      now = now.add(const Duration(days: 7, microseconds: 1));
      release.complete();
      final result = await pending;
      expect(result.status, JudicialRetrievalStatus.failed);
      expect(result.record, isNull);
      expect(result.apiRequestAttempted, isTrue);
      expect(retrieval.cache.contains(_id), isFalse);
      expect(await repository().get(_id), isNull);
    },
  );

  test(
    'Clock rollback during API request cannot shorten persisted backoff',
    () async {
      final startedAt = now;
      api.started = Completer<void>();
      api.resume = Completer<void>();
      final pending = service().retrieveCase(externalCaseId: _id);
      await api.started!.future;
      now = now.subtract(const Duration(hours: 1));
      api.resume!.complete();
      expect(
        (await pending).nextRetryAt,
        startedAt.add(const Duration(seconds: 30)),
      );
      expect((await repository().get(_id))?.lastFailedAt, startedAt);
      expect(
        (await service().retrieveCase(externalCaseId: _id)).status,
        JudicialRetrievalStatus.retryDeferred,
      );
      expect(budget.consumedUnits, 1);
    },
  );
}
