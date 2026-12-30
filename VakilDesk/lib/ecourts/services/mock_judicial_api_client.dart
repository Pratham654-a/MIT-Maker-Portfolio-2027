import '../models/api_failure.dart';
import '../models/judicial_case_record.dart';
import 'judicial_api_client.dart';

class MockJudicialApiClient implements JudicialApiClient {
  final Duration responseDelay;

  ApiFailureType? nextFailure;

  int _requestCount = 0;

  int get requestCount => _requestCount;

  MockJudicialApiClient({
    this.responseDelay = const Duration(milliseconds: 300),
  });

  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) async {
    final normalizedId = externalCaseId.trim();

    if (normalizedId.isEmpty) {
      throw const ApiFailure(
        type: ApiFailureType.invalidRequest,
        message: 'External case ID is required',
      );
    }

    _requestCount++;

    await Future<void>.delayed(responseDelay);

    final failure = nextFailure;
    nextFailure = null;

    if (failure != null) {
      throw ApiFailure(
        type: failure,
        message: 'Simulated API failure',
        retryAfter: failure == ApiFailureType.rateLimited
            ? const Duration(seconds: 60)
            : null,
      );
    }

    if (normalizedId != 'TEST-CASE-104-2026') {
      throw const ApiFailure(
        type: ApiFailureType.notFound,
        message: 'Synthetic case not found',
        statusCode: 404,
      );
    }

    return JudicialCaseRecord(
      externalCaseId: normalizedId,
      caseNumber: '104/2026',
      courtName: 'District Court,Dhule',
      caseStatus: 'Ongoing',
      nextHearingDate: DateTime(2026, 12, 30),
      sourceName: 'Synthetic Judicial API',
      fetchedAt: DateTime.now().toUtc(),
    );
  }
}
