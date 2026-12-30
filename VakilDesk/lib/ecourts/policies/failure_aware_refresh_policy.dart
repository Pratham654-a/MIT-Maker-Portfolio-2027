import '../models/api_failure.dart';

class FailureRefreshDecision {
  final bool retryAllowed;
  final Duration? retryDelay;
  final DateTime? nextRetryAt;
  final String reason;

  const FailureRefreshDecision({
    required this.retryAllowed,
    required this.reason,
    this.retryDelay,
    this.nextRetryAt,
  });

  bool canRetryAt(DateTime referenceTime) {
    final retryAt = nextRetryAt;

    return retryAllowed && retryAt != null && !referenceTime.isBefore(retryAt);
  }
}

class FailureAwareRefreshPolicy {
  const FailureAwareRefreshPolicy();

  FailureRefreshDecision evaluate({
    required ApiFailure failure,
    required int consecutiveFailures,
    required DateTime failedAt,
  }) {
    if (consecutiveFailures < 1) {
      throw ArgumentError('Consecutive failures must be positive');
    }

    if (!failure.isRetryable) {
      return FailureRefreshDecision(
        retryAllowed: false,
        reason: 'Manual intervention required: ${failure.type.name}',
      );
    }

    final exponent = consecutiveFailures > 7 ? 6 : consecutiveFailures - 1;

    final calculatedSeconds = 30 * (1 << exponent);

    final boundedSeconds = calculatedSeconds > 1800 ? 1800 : calculatedSeconds;

    var delay = Duration(seconds: boundedSeconds);

    final providerDelay = failure.retryAfter;

    if (providerDelay != null && providerDelay > delay) {
      delay = providerDelay;
    }

    return FailureRefreshDecision(
      retryAllowed: true,
      retryDelay: delay,
      nextRetryAt: failedAt.toUtc().add(delay),
      reason: 'Adaptive backoff: ${failure.type.name}',
    );
  }
}
