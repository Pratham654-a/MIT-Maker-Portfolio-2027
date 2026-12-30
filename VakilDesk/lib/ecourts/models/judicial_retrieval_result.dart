import 'api_failure.dart';
import 'judicial_case_record.dart';

enum JudicialRetrievalStatus {
  apiSuccess,
  freshCache,
  staleCache,
  retryDeferred,
  blocked,
  failed,
}

class JudicialRetrievalResult {
  final JudicialRetrievalStatus status;
  final JudicialCaseRecord? record;
  final ApiFailure? failure;
  final DateTime? nextRetryAt;
  final bool apiRequestAttempted;
  final String message;

  const JudicialRetrievalResult({
    required this.status,
    required this.message,
    this.record,
    this.failure,
    this.nextRetryAt,
    this.apiRequestAttempted = false,
  });

  bool get hasData => record != null;

  bool get isStale => status == JudicialRetrievalStatus.staleCache;

  bool get isFresh =>
      record != null &&
      (status == JudicialRetrievalStatus.apiSuccess ||
          status == JudicialRetrievalStatus.freshCache);

  bool get requiresHumanVerification => true;
}
