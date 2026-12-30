enum ApiFailureType {
  network,
  timeout,
  unauthorized,
  forbidden,
  rateLimited,
  notFound,
  invalidRequest,
  invalidResponse,
  serverError,
  budgetExceeded,
  unknown,
}

class ApiFailure implements Exception {
  final ApiFailureType type;
  final String message;
  final int? statusCode;
  final Duration? retryAfter;

  const ApiFailure({
    required this.type,
    required this.message,
    this.statusCode,
    this.retryAfter,
  });

  bool get isRetryable {
    if (statusCode == 401 || statusCode == 403) return false;
    switch (type) {
      case ApiFailureType.network:
      case ApiFailureType.timeout:
      case ApiFailureType.rateLimited:
      case ApiFailureType.serverError:
        return true;

      default:
        return false;
    }
  }

  @override
  String toString() {
    return 'ApiFailure(${type.name})';
  }
}
