import 'package:flutter_test/flutter_test.dart';

import 'package:vakildesk/hearing_preparation_service.dart';

void main() {
  final service = HearingPreparationService.instance;

  group('Hearing date validation', () {
    test('01 - Valid hearing date', () {
      expect(service.parseDate('28/12/2026'), DateTime(2026, 12, 28));
    });

    test('02 - Missing date', () {
      expect(service.parseDate(null), isNull);
    });

    test('03 - Empty date', () {
      expect(service.parseDate(''), isNull);
    });

    test('04 - Invalid day', () {
      expect(service.parseDate('32/12/2026'), isNull);
    });

    test('05 - Invalid month', () {
      expect(service.parseDate('10/13/2026'), isNull);
    });

    test('06 - Invalid February date', () {
      expect(service.parseDate('30/02/2026'), isNull);
    });

    test('07 - Valid leap year', () {
      expect(service.parseDate('29/02/2028'), DateTime(2028, 2, 29));
    });

    test('08 - Invalid leap year', () {
      expect(service.parseDate('29/02/2026'), isNull);
    });

    test('09 - Valid ISO date format', () {
      expect(service.parseDate('2026-12-28'), DateTime(2026, 12, 28));
    });

    test('10 - Non-numeric date', () {
      expect(service.parseDate('invalid'), isNull);
    });

    test('11 - Year below supported range', () {
      expect(service.parseDate('01/01/1899'), isNull);
    });

    test('12 - Year above supported range', () {
      expect(service.parseDate('01/01/10000'), isNull);
    });

    test('13 - Date with surrounding spaces', () {
      expect(service.parseDate(' 28/12/2026 '), DateTime(2026, 12, 28));
    });

    test('14 - Zero day', () {
      expect(service.parseDate('00/12/2026'), isNull);
    });

    test('15 - Zero month', () {
      expect(service.parseDate('10/00/2026'), isNull);
    });

    test('16 - Invalid case ID', () async {
      await expectLater(service.buildHearingBrief(0), throwsArgumentError);
    });

    test('17 - Invalid ISO day', () {
      expect(service.parseDate('2026-12-32'), isNull);
    });

    test('18 - Invalid ISO month', () {
      expect(service.parseDate('2026-13-10'), isNull);
    });

    test('19 - Invalid ISO leap year', () {
      expect(service.parseDate('2026-02-29'), isNull);
    });

    test('20 - Valid ISO leap year', () {
      expect(service.parseDate('2028-02-29'), DateTime(2028, 2, 29));
    });

    test('21 - Unsupported date format', () {
      expect(service.parseDate('28-12-2026'), isNull);
    });
  });
}
