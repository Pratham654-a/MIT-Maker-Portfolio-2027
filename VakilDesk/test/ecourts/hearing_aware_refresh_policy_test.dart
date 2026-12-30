import 'package:flutter_test/flutter_test.dart';

import 'package:vakildesk/ecourts/models/judicial_case_record.dart';
import 'package:vakildesk/ecourts/policies/hearing_aware_refresh_policy.dart';

void main() {
  const policy = HearingAwareRefreshPolicy();

  final today = DateTime(2026, 12, 9);

  JudicialCaseRecord createRecord({int? days, String? status = 'Ongoing'}) {
    return JudicialCaseRecord(
      externalCaseId: 'TEST-CASE',
      caseNumber: '104/2026',
      courtName: 'District Court,Dhule',
      sourceName: 'Synthetic Judicial API',
      fetchedAt: today.toUtc(),
      caseStatus: status,
      nextHearingDate: days == null ? null : today.add(Duration(days: days)),
    );
  }

  void checkPolicy(int days, HearingRefreshPriority priority, int hours) {
    final result = policy.evaluate(
      createRecord(days: days),
      referenceDate: today,
    );

    expect(result.priority, priority);
    expect(result.ttl, Duration(hours: hours));
    expect(result.daysUntilHearing, days);
    expect(result.reason, isNotEmpty);
  }

  group('Hearing-aware adaptive refresh', () {
    test('01 - Hearing today', () {
      checkPolicy(0, HearingRefreshPriority.critical, 1);
    });

    test('02 - Hearing tomorrow', () {
      checkPolicy(1, HearingRefreshPriority.critical, 1);
    });

    test('03 - Hearing in two days', () {
      checkPolicy(2, HearingRefreshPriority.high, 3);
    });

    test('04 - Hearing in three days', () {
      checkPolicy(3, HearingRefreshPriority.high, 3);
    });

    test('05 - Hearing in four days', () {
      checkPolicy(4, HearingRefreshPriority.medium, 6);
    });

    test('06 - Hearing in seven days', () {
      checkPolicy(7, HearingRefreshPriority.medium, 6);
    });

    test('07 - Hearing in eight days', () {
      checkPolicy(8, HearingRefreshPriority.normal, 24);
    });

    test('08 - Hearing in thirty days', () {
      checkPolicy(30, HearingRefreshPriority.normal, 24);
    });

    test('09 - Hearing in thirty-one days', () {
      checkPolicy(31, HearingRefreshPriority.low, 72);
    });

    test('10 - Distant hearing', () {
      checkPolicy(90, HearingRefreshPriority.low, 72);
    });

    test('11 - Past hearing', () {
      checkPolicy(-1, HearingRefreshPriority.pastHearing, 3);
    });

    test('12 - Unknown hearing date', () {
      final result = policy.evaluate(createRecord(), referenceDate: today);

      expect(result.priority, HearingRefreshPriority.unknown);
      expect(result.ttl, const Duration(hours: 6));
      expect(result.daysUntilHearing, isNull);
    });

    test('13 - Disposed case', () {
      final result = policy.evaluate(
        createRecord(days: 0, status: 'Disposed'),
        referenceDate: today,
      );

      expect(result.priority, HearingRefreshPriority.disposed);
      expect(result.ttl, const Duration(days: 7));
    });

    test('14 - Status normalization', () {
      final result = policy.evaluate(
        createRecord(status: '  DISPOSED  '),
        referenceDate: today,
      );

      expect(result.priority, HearingRefreshPriority.disposed);
    });

    test('15 - Priority increases as hearing approaches', () {
      final record = createRecord(days: 40);

      final initial = policy.evaluate(record, referenceDate: today);

      final later = policy.evaluate(
        record,
        referenceDate: today.add(const Duration(days: 39)),
      );

      expect(initial.ttl, const Duration(hours: 72));
      expect(later.ttl, const Duration(hours: 1));
      expect(later.ttl < initial.ttl, isTrue);
    });

    test('16 - Calendar day comparison', () {
      final result = policy.evaluate(
        createRecord(days: 1),
        referenceDate: DateTime(2026, 12, 9, 23, 59),
      );

      expect(result.daysUntilHearing, 1);
      expect(result.priority, HearingRefreshPriority.critical);
    });

    test('17 - Missing status supported', () {
      final result = policy.evaluate(
        createRecord(days: 2, status: null),
        referenceDate: today,
      );

      expect(result.priority, HearingRefreshPriority.high);
    });
  });
}
