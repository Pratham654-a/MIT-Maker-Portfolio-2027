import 'api_failure.dart';
import '../policies/failure_aware_refresh_policy.dart';

class JudicialFailureState {
  final int consecutiveFailures;
  final ApiFailure lastFailure;
  final DateTime lastFailedAt;
  final FailureRefreshDecision decision;

  JudicialFailureState({
    required this.consecutiveFailures,
    required this.lastFailure,
    required this.lastFailedAt,
    required this.decision,
  }) {
    if (consecutiveFailures < 1) {
      throw ArgumentError('Failure count must be positive');
    }
  }

  bool canRetryAt(DateTime referenceTime) {
    return decision.canRetryAt(referenceTime);
  }

  bool get requiresIntervention => !decision.retryAllowed;
}
