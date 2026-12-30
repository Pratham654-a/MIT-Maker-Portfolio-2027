import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/ecourts/cache/judicial_cache_entry.dart';
import 'package:vakildesk/ecourts/cache/judicial_case_cache.dart';
import 'package:vakildesk/ecourts/cache/persistent_judicial_case_cache.dart';
import 'package:vakildesk/ecourts/models/api_failure.dart';
import 'package:vakildesk/ecourts/models/judicial_case_record.dart';
import 'package:vakildesk/ecourts/models/judicial_retrieval_result.dart';
import 'package:vakildesk/ecourts/services/api_credit_budget.dart';
import 'package:vakildesk/ecourts/services/judicial_api_client.dart';
import 'package:vakildesk/ecourts/services/judicial_retrieval_service.dart';

const _id = 'SYNTHETIC-1';
const _failure = ApiFailure(type: ApiFailureType.network, message: 'Offline');

class _Api implements JudicialApiClient {
  int calls = 0;
  final response = Completer<JudicialCaseRecord>();

  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) {
    calls++;
    return response.future;
  }
}

class _Disk extends PersistentJudicialCaseCache {
  _Disk(String provider)
    : super(
        provider: provider,
        databaseProvider: () async => throw StateError('Unexpected SQL'),
      );

  final started = Completer<void>();
  final response = Completer<JudicialCacheEntry?>();

  @override
  Future<JudicialCacheEntry?> get(String externalCaseId) {
    expect(externalCaseId, _id);
    started.complete();
    return response.future;
  }
}

JudicialCacheEntry _entry(DateTime at, String source) {
  return JudicialCacheEntry(
    record: JudicialCaseRecord(
      externalCaseId: _id,
      caseNumber: '1/2026',
      courtName: 'Synthetic Court',
      sourceName: source,
      fetchedAt: at,
    ),
    cachedAt: at,
    expiresAt: at.add(const Duration(hours: 6)),
  );
}

void main() {
  late DateTime now;
  late _Api api;
  late JudicialCaseCache memory;
  late ApiCreditBudget budget;

  setUp(() {
    now = DateTime.utc(2026, 12, 11);
    api = _Api();
    memory = JudicialCaseCache();
    budget = ApiCreditBudget(totalUnits: 10);
  });

  JudicialRetrievalService service({
    _Disk? disk,
    Duration maxAge = const Duration(days: 7),
  }) {
    return JudicialRetrievalService(
      apiClient: api,
      cache: memory,
      persistentCache: disk,
      budget: budget,
      clock: () => now,
      maxStaleAge: maxAge,
    );
  }

  test('Stale memory crosses the maximum during an API request', () async {
    final retrieval = service();
    memory.put(_entry(now.subtract(const Duration(days: 7)), 'memory'));
    final pending = retrieval.retrieveCase(externalCaseId: _id);
    expect(api.calls, 1);
    now = now.add(const Duration(microseconds: 1));
    api.response.completeError(_failure);

    final result = await pending;
    expect(result.status, JudicialRetrievalStatus.failed);
    expect(result.record, isNull);
    expect(result.failure, same(_failure));
    expect(result.apiRequestAttempted, isTrue);
    expect(memory.contains(_id), isFalse);
    expect(budget.consumedUnits, 1);
  });

  test('Stale memory crosses the maximum during a failed disk read', () async {
    final disk = _Disk('provider-a');
    final retrieval = service(disk: disk);
    memory.put(_entry(now.subtract(const Duration(days: 7)), 'memory'));
    final pending = retrieval.retrieveCase(externalCaseId: _id);
    await disk.started.future;
    now = now.add(const Duration(microseconds: 1));
    disk.response.completeError(StateError('SQLite unavailable'));

    final result = await pending;
    expect(result.status, JudicialRetrievalStatus.blocked);
    expect(result.record, isNull);
    expect(memory.contains(_id), isFalse);
    expect(api.calls, 0);
    expect(budget.consumedUnits, 0);
  });

  test('Failed disk read returns eligible stale memory', () async {
    final disk = _Disk('provider-a');
    final retrieval = service(disk: disk);
    final entry = _entry(now.subtract(const Duration(days: 6)), 'memory');
    memory.put(entry);
    final pending = retrieval.retrieveCase(externalCaseId: _id);
    await disk.started.future;
    now = now.add(const Duration(days: 1));
    disk.response.completeError(StateError('SQLite unavailable'));

    final result = await pending;
    expect(result.status, JudicialRetrievalStatus.staleCache);
    expect(result.record, same(entry.record));
    expect(result.apiRequestAttempted, isFalse);
    expect(memory.get(_id), same(entry));
    expect(api.calls, 0);
    expect(budget.consumedUnits, 0);
  });

  test('Failed disk read on cold cache costs no simulated credits', () async {
    final disk = _Disk('provider-a');
    final retrieval = service(disk: disk);
    expect(budget.tryConsume(2), isTrue);
    final pending = retrieval.retrieveCase(externalCaseId: _id);
    await disk.started.future;
    disk.response.completeError(StateError('SQLite unavailable'));

    final result = await pending;
    expect(result.status, JudicialRetrievalStatus.blocked);
    expect(result.record, isNull);
    expect(result.apiRequestAttempted, isFalse);
    expect(retrieval.getFailureState(_id), isNull);
    expect(api.calls, 0);
    expect(budget.consumedUnits, 2);
  });

  test('Future-dated disk record is rejected', () async {
    final disk = _Disk('provider-a');
    final retrieval = service(disk: disk);
    expect(budget.tryConsume(10), isTrue);
    final pending = retrieval.retrieveCase(externalCaseId: _id);
    await disk.started.future;
    disk.response.complete(_entry(now.add(const Duration(seconds: 1)), 'disk'));

    final result = await pending;
    expect(result.status, JudicialRetrievalStatus.blocked);
    expect(result.failure?.type, ApiFailureType.budgetExceeded);
    expect(result.record, isNull);
    expect(memory.contains(_id), isFalse);
  });

  test('Unusable disk record cannot replace eligible memory', () async {
    final disk = _Disk('provider-a');
    final retrieval = service(disk: disk);
    final entry = _entry(now.subtract(const Duration(days: 1)), 'memory');
    memory.put(entry);
    expect(budget.tryConsume(10), isTrue);
    final pending = retrieval.retrieveCase(externalCaseId: _id);
    await disk.started.future;
    disk.response.complete(_entry(now.add(const Duration(seconds: 1)), 'disk'));

    final result = await pending;
    expect(result.status, JudicialRetrievalStatus.staleCache);
    expect(result.record, same(entry.record));
    expect(memory.get(_id), same(entry));
    expect(api.calls, 0);
  });

  test(
    'Custom maximum applies to disk fallback at and beyond its boundary',
    () async {
      const maxAge = Duration(days: 2);
      final entry = _entry(now.subtract(maxAge), 'disk');
      expect(budget.tryConsume(10), isTrue);
      final firstDisk = _Disk('provider-a');
      final first = service(
        disk: firstDisk,
        maxAge: maxAge,
      ).retrieveCase(externalCaseId: _id);
      await firstDisk.started.future;
      firstDisk.response.complete(entry);
      final atLimit = await first;
      expect(atLimit.status, JudicialRetrievalStatus.staleCache);
      expect(atLimit.record, same(entry.record));

      now = now.add(const Duration(microseconds: 1));
      final secondDisk = _Disk('provider-a');
      final second = service(
        disk: secondDisk,
        maxAge: maxAge,
      ).retrieveCase(externalCaseId: _id);
      await secondDisk.started.future;
      secondDisk.response.complete(entry);
      final beyondLimit = await second;
      expect(beyondLimit.status, JudicialRetrievalStatus.blocked);
      expect(beyondLimit.record, isNull);
      expect(memory.contains(_id), isFalse);
      expect(api.calls, 0);
    },
  );

  test('A failed request preserves a newer shared memory entry', () async {
    final retrieval = service();
    memory.put(_entry(now.subtract(const Duration(days: 7)), 'old'));
    final pending = retrieval.retrieveCase(externalCaseId: _id);
    expect(api.calls, 1);
    now = now.add(const Duration(microseconds: 1));
    final newer = _entry(now, 'new');
    memory.put(newer);
    api.response.completeError(_failure);

    expect((await pending).status, JudicialRetrievalStatus.failed);
    expect(memory.get(_id), same(newer));
  });

  test('Populated unscoped memory cache cannot be bound', () {
    final entry = _entry(now, 'unscoped');
    memory.put(entry);

    expect(() => service(disk: _Disk('provider-a')), throwsStateError);
    expect(memory.provider, isNull);
    expect(memory.get(_id), same(entry));
  });

  test('Services configured for different providers cannot share memory', () {
    service(disk: _Disk('provider-a'));
    final entry = _entry(now, 'provider-a');
    memory.put(entry);

    expect(() => service(disk: _Disk('provider-b')), throwsStateError);
    expect(memory.provider, 'provider-a');
    expect(memory.get(_id), same(entry));
  });

  test(
    'Independent providers retrieve different records for the same ID',
    () async {
      final firstDisk = _Disk('provider-a');
      final firstMemory = memory;
      final firstService = service(disk: firstDisk);
      memory = JudicialCaseCache();
      final secondDisk = _Disk('provider-b');
      final secondService = service(disk: secondDisk);
      final first = firstService.retrieveCase(externalCaseId: _id);
      final second = secondService.retrieveCase(externalCaseId: _id);
      await Future.wait([firstDisk.started.future, secondDisk.started.future]);
      final entryA = _entry(now, 'provider-a');
      final entryB = _entry(now, 'provider-b');
      firstDisk.response.complete(entryA);
      secondDisk.response.complete(entryB);

      expect((await first).record, same(entryA.record));
      expect((await second).record, same(entryB.record));
      expect(firstMemory.get(_id), same(entryA));
      expect(memory.get(_id), same(entryB));
      expect(api.calls, 0);
      expect(budget.consumedUnits, 0);
    },
  );
}
