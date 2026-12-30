import 'package:flutter_test/flutter_test.dart';

import 'package:vakildesk/ecourts/cache/judicial_case_cache.dart';
import 'package:vakildesk/ecourts/models/api_failure.dart';
import 'package:vakildesk/ecourts/models/judicial_retrieval_result.dart';
import 'package:vakildesk/ecourts/services/api_credit_budget.dart';
import 'package:vakildesk/ecourts/services/judicial_retrieval_service.dart';
import 'package:vakildesk/ecourts/services/mock_judicial_api_client.dart';

void main() {
  const caseId = 'TEST-CASE-104-2026';

  late DateTime now;
  late MockJudicialApiClient client;
  late JudicialCaseCache cache;
  late ApiCreditBudget budget;
  late JudicialRetrievalService service;

  setUp(() {
    now = DateTime.utc(2026, 12, 9, 12);

    client = MockJudicialApiClient(responseDelay: Duration.zero);

    cache = JudicialCaseCache();

    budget = ApiCreditBudget(totalUnits: 100, reserveUnits: 10);

    service = JudicialRetrievalService(
      apiClient: client,
      cache: cache,
      budget: budget,
      clock: () => now,
    );
  });

  Future<JudicialRetrievalResult> retrieve() {
    return service.retrieveCase(externalCaseId: caseId);
  }

  group('Unified judicial retrieval engine', () {
    test('01 - Initial retrieval succeeds', () async {
      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.apiSuccess);
      expect(result.hasData, isTrue);
      expect(result.isFresh, isTrue);
      expect(result.apiRequestAttempted, isTrue);
      expect(client.requestCount, 1);
    });

    test('02 - Successful response cached', () async {
      await retrieve();

      expect(cache.contains(caseId), isTrue);
      expect(cache.size, 1);
    });

    test('03 - Fresh cache avoids API request', () async {
      await retrieve();

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.freshCache);
      expect(result.apiRequestAttempted, isFalse);
      expect(client.requestCount, 1);
      expect(budget.consumedUnits, 1);
    });

    test('04 - Expired cache refreshed', () async {
      await retrieve();

      now = now.add(const Duration(hours: 25));

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.apiSuccess);
      expect(client.requestCount, 2);
    });

    test('05 - Hearing proximity shortens cache lifetime', () async {
      now = DateTime.utc(2026, 12, 28, 23);

      await retrieve();

      now = now.add(const Duration(hours: 2));

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.apiSuccess);
      expect(client.requestCount, 2);
    });

    test('06 - Failed refresh returns stale data', () async {
      await retrieve();

      now = now.add(const Duration(hours: 25));

      client.nextFailure = ApiFailureType.network;

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.staleCache);
      expect(result.hasData, isTrue);
      expect(result.isStale, isTrue);
      expect(result.isFresh, isFalse);
      expect(result.apiRequestAttempted, isTrue);
    });

    test('07 - Failure recorded correctly', () async {
      client.nextFailure = ApiFailureType.timeout;

      await retrieve();

      final failure = service.getFailureState(caseId);

      expect(failure, isNotNull);
      expect(failure!.consecutiveFailures, 1);
      expect(failure.lastFailure.type, ApiFailureType.timeout);
    });

    test('08 - Backoff prevents immediate retry', () async {
      client.nextFailure = ApiFailureType.network;

      await retrieve();

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.retryDeferred);
      expect(result.apiRequestAttempted, isFalse);
      expect(client.requestCount, 1);
    });

    test('09 - Retry allowed after backoff', () async {
      client.nextFailure = ApiFailureType.network;

      await retrieve();

      now = now.add(const Duration(seconds: 30));

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.apiSuccess);
      expect(client.requestCount, 2);
    });

    test('10 - Successful retry resets failures', () async {
      client.nextFailure = ApiFailureType.network;

      await retrieve();

      now = now.add(const Duration(seconds: 30));

      await retrieve();

      expect(service.getFailureState(caseId), isNull);
    });

    test('11 - Consecutive failures increase backoff', () async {
      client.nextFailure = ApiFailureType.network;

      await retrieve();

      now = now.add(const Duration(seconds: 30));

      client.nextFailure = ApiFailureType.timeout;

      await retrieve();

      final state = service.getFailureState(caseId)!;

      expect(state.consecutiveFailures, 2);
      expect(state.decision.retryDelay, const Duration(minutes: 1));
    });

    test('12 - Unauthorized requests remain blocked', () async {
      client.nextFailure = ApiFailureType.unauthorized;

      await retrieve();

      now = now.add(const Duration(days: 1));

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.blocked);
      expect(client.requestCount, 1);
    });

    test('13 - Rate limit deadline respected', () async {
      client.nextFailure = ApiFailureType.rateLimited;

      await retrieve();

      now = now.add(const Duration(seconds: 59));

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.retryDeferred);
      expect(client.requestCount, 1);

      now = now.add(const Duration(seconds: 1));

      final recovered = await retrieve();

      expect(recovered.status, JudicialRetrievalStatus.apiSuccess);
    });

    test('14 - Empty identifier rejected without cost', () async {
      final result = await service.retrieveCase(externalCaseId: '   ');

      expect(result.status, JudicialRetrievalStatus.blocked);
      expect(client.requestCount, 0);
      expect(budget.consumedUnits, 0);
    });

    test('15 - Unknown case returns failure', () async {
      final result = await service.retrieveCase(externalCaseId: 'UNKNOWN');

      expect(result.status, JudicialRetrievalStatus.failed);
      expect(result.failure?.type, ApiFailureType.notFound);
      expect(result.hasData, isFalse);
    });

    test('16 - Concurrent requests share one API call', () async {
      final results = await Future.wait([retrieve(), retrieve(), retrieve()]);

      expect(results.length, 3);
      expect(results.every((result) => result.hasData), isTrue);
      expect(client.requestCount, 1);
      expect(budget.consumedUnits, 1);
    });

    test('17 - Identifier normalization prevents duplicates', () async {
      await Future.wait([
        retrieve(),
        service.retrieveCase(externalCaseId: '  $caseId  '),
      ]);

      expect(client.requestCount, 1);
      expect(cache.size, 1);
    });

    test('18 - Budget exhaustion blocks API calls', () async {
      budget.tryConsume(90);

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.blocked);
      expect(result.failure?.type, ApiFailureType.budgetExceeded);
      expect(client.requestCount, 0);
      expect(budget.remainingUnits, 10);
    });

    test('19 - Budget exhaustion preserves stale fallback', () async {
      await retrieve();

      budget.tryConsume(89);

      now = now.add(const Duration(hours: 25));

      final result = await retrieve();

      expect(result.isStale, isTrue);
      expect(result.hasData, isTrue);
      expect(result.apiRequestAttempted, isFalse);
      expect(client.requestCount, 1);
    });

    test('20 - Failed requests consume simulated units', () async {
      client.nextFailure = ApiFailureType.timeout;

      await retrieve();

      expect(budget.consumedUnits, 1);
      expect(budget.remainingUnits, 99);
    });

    test('21 - Human verification always required', () async {
      final result = await retrieve();

      expect(result.requiresHumanVerification, isTrue);
    });

    test('22 - Fresh cache available after budget exhaustion', () async {
      await retrieve();

      budget.tryConsume(89);

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.freshCache);
      expect(client.requestCount, 1);
    });
  });

  group('Maximum stale cache age protection', () {
    test('28 - Default maximum cache age is seven days', () {
      expect(service.maxStaleAge, const Duration(days: 7));
    });

    test('29 - Custom maximum cache age accepted', () {
      final custom = JudicialRetrievalService(
        apiClient: client,
        cache: JudicialCaseCache(),
        budget: budget,
        maxStaleAge: const Duration(days: 2),
        clock: () => now,
      );

      expect(custom.maxStaleAge, const Duration(days: 2));
    });

    test('30 - Zero maximum cache age rejected', () {
      expect(
        () => JudicialRetrievalService(
          apiClient: client,
          cache: JudicialCaseCache(),
          budget: budget,
          maxStaleAge: Duration.zero,
        ),
        throwsArgumentError,
      );
    });

    test('31 - Negative maximum cache age rejected', () {
      expect(
        () => JudicialRetrievalService(
          apiClient: client,
          cache: JudicialCaseCache(),
          budget: budget,
          maxStaleAge: const Duration(days: -1),
        ),
        throwsArgumentError,
      );
    });

    test('32 - Six-day-old record permits stale fallback', () async {
      await retrieve();

      now = now.add(const Duration(days: 6));
      client.nextFailure = ApiFailureType.network;

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.staleCache);
      expect(result.hasData, isTrue);
      expect(result.requiresHumanVerification, isTrue);
    });

    test('33 - Exactly seven-day-old record remains eligible', () async {
      await retrieve();

      now = now.add(const Duration(days: 7));
      client.nextFailure = ApiFailureType.network;

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.staleCache);
      expect(result.hasData, isTrue);
    });

    test('34 - Record beyond seven days rejected', () async {
      await retrieve();

      now = now.add(const Duration(days: 7, microseconds: 1));

      client.nextFailure = ApiFailureType.network;

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.failed);
      expect(result.hasData, isFalse);
      expect(cache.contains(caseId), isFalse);
    });

    test('35 - Future-dated cache record rejected', () async {
      await retrieve();

      now = now.subtract(const Duration(hours: 1));
      client.nextFailure = ApiFailureType.network;

      final result = await retrieve();

      expect(result.status, JudicialRetrievalStatus.failed);
      expect(result.hasData, isFalse);
      expect(cache.contains(caseId), isFalse);
    });
  });

  group('Credit budget management', () {
    test('23 - Initial budget calculated correctly', () {
      expect(budget.totalUnits, 100);
      expect(budget.remainingUnits, 100);
      expect(budget.availableUnits, 90);
    });

    test('24 - Reserve budget protected', () {
      expect(budget.tryConsume(90), isTrue);
      expect(budget.tryConsume(1), isFalse);
      expect(budget.remainingUnits, 10);
    });

    test('25 - Insufficient budget does not deduct units', () {
      expect(budget.tryConsume(91), isFalse);
      expect(budget.consumedUnits, 0);
    });

    test('26 - Invalid request costs rejected', () {
      expect(() => budget.tryConsume(0), throwsArgumentError);

      expect(() => budget.tryConsume(-1), throwsArgumentError);
    });

    test('27 - Invalid budget configuration rejected', () {
      expect(() => ApiCreditBudget(totalUnits: -1), throwsArgumentError);

      expect(
        () => ApiCreditBudget(totalUnits: 10, reserveUnits: 20),
        throwsArgumentError,
      );
    });
  });
}
