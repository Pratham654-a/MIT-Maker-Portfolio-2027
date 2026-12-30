import 'package:flutter_test/flutter_test.dart';

import 'package:vakildesk/ecourts/models/api_failure.dart';
import 'package:vakildesk/ecourts/models/judicial_case_record.dart';
import 'package:vakildesk/ecourts/services/mock_judicial_api_client.dart';

void main() {
  late MockJudicialApiClient client;

  setUp(() {
    client = MockJudicialApiClient(responseDelay: Duration.zero);
  });

  const caseId = 'TEST-CASE-104-2026';

  group('Judicial API client', () {
    test('01 - Successful case retrieval', () async {
      final record = await client.fetchCase(externalCaseId: caseId);

      expect(record.externalCaseId, caseId);
      expect(record.caseNumber, '104/2026');
      expect(record.courtName, 'District Court,Dhule');
      expect(record.caseStatus, 'Ongoing');
    });

    test('02 - Correct hearing date', () async {
      final record = await client.fetchCase(externalCaseId: caseId);

      expect(record.formattedHearingDate, '30/12/2026');
    });

    test('03 - Synthetic source correctly identified', () async {
      final record = await client.fetchCase(externalCaseId: caseId);

      expect(record.sourceName, 'Synthetic Judicial API');
      expect(record.fetchedAt.isUtc, isTrue);
    });

    test('04 - JSON serialization', () async {
      final record = await client.fetchCase(externalCaseId: caseId);

      final json = record.toJson();

      expect(json['externalCaseId'], caseId);
      expect(json['nextHearingDate'], '30/12/2026');
      expect(json['sourceName'], 'Synthetic Judicial API');
    });

    test('05 - Request counting', () async {
      await client.fetchCase(externalCaseId: caseId);
      await client.fetchCase(externalCaseId: caseId);

      expect(client.requestCount, 2);
    });

    test('06 - Empty identifier rejected', () async {
      await expectLater(
        client.fetchCase(externalCaseId: '   '),
        throwsA(
          isA<ApiFailure>().having(
            (error) => error.type,
            'type',
            ApiFailureType.invalidRequest,
          ),
        ),
      );

      expect(client.requestCount, 0);
    });

    test('07 - Unknown case rejected', () async {
      await expectLater(
        client.fetchCase(externalCaseId: 'UNKNOWN'),
        throwsA(
          isA<ApiFailure>().having(
            (error) => error.type,
            'type',
            ApiFailureType.notFound,
          ),
        ),
      );
    });

    test('08 - Identifier whitespace normalized', () async {
      final record = await client.fetchCase(externalCaseId: '  $caseId  ');

      expect(record.externalCaseId, caseId);
    });

    test('09 - Network failure simulation', () async {
      client.nextFailure = ApiFailureType.network;

      await expectLater(
        client.fetchCase(externalCaseId: caseId),
        throwsA(
          isA<ApiFailure>().having(
            (error) => error.type,
            'type',
            ApiFailureType.network,
          ),
        ),
      );
    });

    test('10 - Recovery after temporary failure', () async {
      client.nextFailure = ApiFailureType.timeout;

      await expectLater(
        client.fetchCase(externalCaseId: caseId),
        throwsA(isA<ApiFailure>()),
      );

      final record = await client.fetchCase(externalCaseId: caseId);

      expect(record.externalCaseId, caseId);
      expect(client.requestCount, 2);
    });

    test('11 - Rate limit retry interval', () async {
      client.nextFailure = ApiFailureType.rateLimited;

      await expectLater(
        client.fetchCase(externalCaseId: caseId),
        throwsA(
          isA<ApiFailure>().having(
            (error) => error.retryAfter,
            'retryAfter',
            const Duration(seconds: 60),
          ),
        ),
      );
    });

    test('12 - Unauthorized request failure', () async {
      client.nextFailure = ApiFailureType.unauthorized;

      await expectLater(
        client.fetchCase(externalCaseId: caseId),
        throwsA(
          isA<ApiFailure>().having(
            (error) => error.isRetryable,
            'isRetryable',
            false,
          ),
        ),
      );
    });

    test('13 - Retryable failure classification', () {
      for (final type in [
        ApiFailureType.network,
        ApiFailureType.timeout,
        ApiFailureType.rateLimited,
        ApiFailureType.serverError,
      ]) {
        expect(ApiFailure(type: type, message: 'Test').isRetryable, isTrue);
      }
    });

    test('14 - Non-retryable failure classification', () {
      for (final type in [
        ApiFailureType.unauthorized,
        ApiFailureType.forbidden,
        ApiFailureType.notFound,
        ApiFailureType.invalidRequest,
        ApiFailureType.invalidResponse,
        ApiFailureType.budgetExceeded,
        ApiFailureType.unknown,
      ]) {
        expect(ApiFailure(type: type, message: 'Test').isRetryable, isFalse);
      }
    });

    test('15 - Missing hearing date supported', () {
      final record = JudicialCaseRecord(
        externalCaseId: caseId,
        caseNumber: '104/2026',
        courtName: 'District Court,Dhule',
        sourceName: 'Synthetic Judicial API',
        fetchedAt: DateTime.utc(2026, 12, 9),
      );

      expect(record.formattedHearingDate, isNull);
    });

    test('16 - Invalid external identifier rejected', () {
      expect(
        () => JudicialCaseRecord(
          externalCaseId: '',
          caseNumber: '104/2026',
          courtName: 'District Court,Dhule',
          sourceName: 'Synthetic Judicial API',
          fetchedAt: DateTime.utc(2026, 12, 9),
        ),
        throwsArgumentError,
      );
    });
  });
}
