import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/ecourts/models/judicial_case_record.dart';

void main() {
  late Map<String, dynamic> json;

  setUp(() {
    json = {
      'externalCaseId': 'TEST-CASE-104-2026',
      'caseNumber': '104/2026',
      'courtName': 'District Court,Dhule',
      'cnrNumber': 'SYNTHETIC-CNR',
      'caseStatus': 'Ongoing',
      'nextHearingDate': '30/12/2026',
      'sourceName': 'Synthetic Judicial API',
      'fetchedAt': '2026-12-10T10:00:00.000Z',
      'sourceUpdatedAt': '2026-12-10T09:00:00.000Z',
    };
  });

  group('Judicial record deserialization', () {
    test('01 - Valid record reconstruction', () {
      final record = JudicialCaseRecord.fromJson(json);

      expect(record.externalCaseId, 'TEST-CASE-104-2026');
      expect(record.caseNumber, '104/2026');
      expect(record.courtName, 'District Court,Dhule');
      expect(record.caseStatus, 'Ongoing');
      expect(record.cnrNumber, 'SYNTHETIC-CNR');
      expect(record.sourceName, 'Synthetic Judicial API');
    });

    test('02 - Hearing date reconstruction', () {
      final record = JudicialCaseRecord.fromJson(json);

      expect(record.nextHearingDate, DateTime(2026, 12, 30));
      expect(record.formattedHearingDate, '30/12/2026');
    });

    test('03 - UTC timestamp reconstruction', () {
      final record = JudicialCaseRecord.fromJson(json);

      expect(record.fetchedAt.isUtc, isTrue);
      expect(record.fetchedAt, DateTime.utc(2026, 12, 10, 10));
      expect(record.sourceUpdatedAt, DateTime.utc(2026, 12, 10, 9));
    });

    test('04 - Complete JSON round trip', () {
      final record = JudicialCaseRecord.fromJson(json);

      expect(record.toJson(), equals(json));
    });

    test('05 - Null optional fields accepted', () {
      json['cnrNumber'] = null;
      json['caseStatus'] = null;
      json['nextHearingDate'] = null;
      json['sourceUpdatedAt'] = null;

      final record = JudicialCaseRecord.fromJson(json);

      expect(record.cnrNumber, isNull);
      expect(record.caseStatus, isNull);
      expect(record.nextHearingDate, isNull);
      expect(record.sourceUpdatedAt, isNull);
      expect(record.toJson(), equals(json));
    });

    test('06 - Missing optional fields accepted', () {
      json.remove('cnrNumber');
      json.remove('caseStatus');
      json.remove('nextHearingDate');
      json.remove('sourceUpdatedAt');

      final record = JudicialCaseRecord.fromJson(json);

      expect(record.cnrNumber, isNull);
      expect(record.caseStatus, isNull);
      expect(record.nextHearingDate, isNull);
      expect(record.sourceUpdatedAt, isNull);
    });

    test('07 - Missing required identifier rejected', () {
      json.remove('externalCaseId');

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('08 - Empty identifier rejected', () {
      json['externalCaseId'] = '   ';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('09 - Invalid case number type rejected', () {
      json['caseNumber'] = 104;

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('10 - Empty court name rejected', () {
      json['courtName'] = '';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('11 - Missing source rejected', () {
      json.remove('sourceName');

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('12 - Invalid optional field type rejected', () {
      json['caseStatus'] = true;

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('13 - Impossible hearing date rejected', () {
      json['nextHearingDate'] = '31/02/2026';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('14 - Valid leap-year hearing accepted', () {
      json['nextHearingDate'] = '29/02/2028';

      final record = JudicialCaseRecord.fromJson(json);

      expect(record.nextHearingDate, DateTime(2028, 2, 29));
    });

    test('15 - Invalid leap-year hearing rejected', () {
      json['nextHearingDate'] = '29/02/2026';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('16 - Invalid hearing month rejected', () {
      json['nextHearingDate'] = '10/13/2026';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('17 - Invalid hearing year rejected', () {
      json['nextHearingDate'] = '10/12/1899';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('18 - Incorrect hearing format rejected', () {
      json['nextHearingDate'] = '2026-12-30';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('19 - Invalid timestamp rejected', () {
      json['fetchedAt'] = 'invalid-timestamp';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('20 - Timestamp without timezone rejected', () {
      json['fetchedAt'] = '2026-12-10T10:00:00.000';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('21 - Overflowing timestamp date rejected', () {
      json['fetchedAt'] = '2026-02-31T10:00:00.000Z';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('22 - Invalid optional timestamp rejected', () {
      json['sourceUpdatedAt'] = 'unknown';

      expect(() => JudicialCaseRecord.fromJson(json), throwsFormatException);
    });

    test('23 - Microsecond timestamp preserved', () {
      json['fetchedAt'] = '2026-12-10T10:00:00.123456Z';

      final record = JudicialCaseRecord.fromJson(json);

      expect(record.toJson(), equals(json));
    });

    test('24 - Unknown additional fields tolerated', () {
      json['futureField'] = 'future metadata';

      final record = JudicialCaseRecord.fromJson(json);

      expect(record.externalCaseId, 'TEST-CASE-104-2026');
      expect(record.toJson().containsKey('futureField'), isFalse);
    });

    test('25 - Original constructor round trip', () {
      final original = JudicialCaseRecord(
        externalCaseId: 'TEST-ROUND-TRIP',
        caseNumber: '200/2026',
        courtName: 'Synthetic Court',
        sourceName: 'Synthetic Test',
        fetchedAt: DateTime.utc(2026, 12, 10),
        nextHearingDate: DateTime(2027, 1, 15),
      );

      final restored = JudicialCaseRecord.fromJson(original.toJson());

      expect(restored.toJson(), equals(original.toJson()));
    });
  });
}
