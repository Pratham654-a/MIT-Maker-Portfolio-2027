import 'package:flutter_test/flutter_test.dart';

import 'package:vakildesk/ecourts/models/api_failure.dart';
import 'package:vakildesk/ecourts/policies/failure_aware_refresh_policy.dart';

void main() {
  const policy = FailureAwareRefreshPolicy();

  final now = DateTime.utc(2026, 12, 9, 12);

  FailureRefreshDecision evaluate({
    int failures = 1,
    ApiFailureType type = ApiFailureType.network,
    Duration? retryAfter,
  }) {
    return policy.evaluate(
      failure: ApiFailure(
        type: type,
        message: 'Synthetic failure',
        retryAfter: retryAfter,
      ),
      consecutiveFailures: failures,
      failedAt: now,
    );
  }

  group('Failure-aware adaptive refresh', () {
    test('01 - First failure waits 30 seconds', () {
      expect(evaluate().retryDelay, const Duration(seconds: 30));
    });

    test('02 - Second failure waits one minute', () {
      expect(evaluate(failures: 2).retryDelay, const Duration(minutes: 1));
    });

    test('03 - Third failure waits two minutes', () {
      expect(evaluate(failures: 3).retryDelay, const Duration(minutes: 2));
    });

    test('04 - Fourth failure waits four minutes', () {
      expect(evaluate(failures: 4).retryDelay, const Duration(minutes: 4));
    });

    test('05 - Fifth failure waits eight minutes', () {
      expect(evaluate(failures: 5).retryDelay, const Duration(minutes: 8));
    });

    test('06 - Sixth failure waits sixteen minutes', () {
      expect(evaluate(failures: 6).retryDelay, const Duration(minutes: 16));
    });

    test('07 - Backoff capped at thirty minutes', () {
      expect(evaluate(failures: 7).retryDelay, const Duration(minutes: 30));
    });

    test('08 - Large failure count remains bounded', () {
      expect(evaluate(failures: 1000).retryDelay, const Duration(minutes: 30));
    });

    test('09 - Network failure allows retry', () {
      expect(evaluate().retryAllowed, isTrue);
    });

    test('10 - Timeout allows retry', () {
      expect(evaluate(type: ApiFailureType.timeout).retryAllowed, isTrue);
    });

    test('11 - Server failure allows retry', () {
      expect(evaluate(type: ApiFailureType.serverError).retryAllowed, isTrue);
    });

    test('12 - Unauthorized request blocks retry', () {
      final result = evaluate(type: ApiFailureType.unauthorized);

      expect(result.retryAllowed, isFalse);
      expect(result.retryDelay, isNull);
      expect(result.nextRetryAt, isNull);
    });

    test('13 - Exhausted budget blocks retry', () {
      expect(
        evaluate(type: ApiFailureType.budgetExceeded).retryAllowed,
        isFalse,
      );
    });

    test('14 - Missing case blocks retry', () {
      expect(evaluate(type: ApiFailureType.notFound).retryAllowed, isFalse);
    });

    test('15 - Invalid response blocks retry', () {
      expect(
        evaluate(type: ApiFailureType.invalidResponse).retryAllowed,
        isFalse,
      );
    });

    test('16 - Provider retry interval respected', () {
      final result = evaluate(
        type: ApiFailureType.rateLimited,
        retryAfter: const Duration(minutes: 5),
      );

      expect(result.retryDelay, const Duration(minutes: 5));
    });

    test('17 - Provider interval can exceed local cap', () {
      final result = evaluate(
        failures: 10,
        type: ApiFailureType.rateLimited,
        retryAfter: const Duration(hours: 2),
      );

      expect(result.retryDelay, const Duration(hours: 2));
    });

    test('18 - Short provider interval does not reduce backoff', () {
      final result = evaluate(
        failures: 3,
        type: ApiFailureType.rateLimited,
        retryAfter: const Duration(seconds: 10),
      );

      expect(result.retryDelay, const Duration(minutes: 2));
    });

    test('19 - Retry blocked before deadline', () {
      final result = evaluate();

      expect(result.canRetryAt(now.add(const Duration(seconds: 29))), isFalse);
    });

    test('20 - Retry allowed at exact deadline', () {
      final result = evaluate();

      expect(result.canRetryAt(now.add(const Duration(seconds: 30))), isTrue);
    });

    test('21 - Invalid failure count rejected', () {
      expect(() => evaluate(failures: 0), throwsArgumentError);

      expect(() => evaluate(failures: -1), throwsArgumentError);
    });

    test('22 - Permanent failure remains blocked', () {
      final result = evaluate(type: ApiFailureType.forbidden);

      expect(result.canRetryAt(now.add(const Duration(days: 30))), isFalse);
    });
  });
}
