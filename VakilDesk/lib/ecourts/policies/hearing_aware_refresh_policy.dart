import '../models/judicial_case_record.dart';

enum HearingRefreshPriority {
  critical,
  high,
  medium,
  normal,
  low,
  unknown,
  pastHearing,
  disposed,
}

class HearingRefreshDecision {
  final HearingRefreshPriority priority;
  final Duration ttl;
  final int? daysUntilHearing;
  final String reason;

  const HearingRefreshDecision({
    required this.priority,
    required this.ttl,
    required this.reason,
    this.daysUntilHearing,
  });
}

class HearingAwareRefreshPolicy {
  const HearingAwareRefreshPolicy();

  DateTime _calendarDate(DateTime date) {
    return DateTime.utc(date.year, date.month, date.day);
  }

  HearingRefreshDecision evaluate(
    JudicialCaseRecord record, {
    required DateTime referenceDate,
  }) {
    final status = record.caseStatus?.trim().toLowerCase();

    if (status == 'disposed') {
      return const HearingRefreshDecision(
        priority: HearingRefreshPriority.disposed,
        ttl: Duration(days: 7),
        reason: 'Case is reported as disposed',
      );
    }

    final hearingDate = record.nextHearingDate;

    if (hearingDate == null) {
      return const HearingRefreshDecision(
        priority: HearingRefreshPriority.unknown,
        ttl: Duration(hours: 6),
        reason: 'Next hearing date is unknown',
      );
    }

    final days = _calendarDate(hearingDate)
        .difference(_calendarDate(referenceDate))
        .inDays;

    if (days < 0) {
      return HearingRefreshDecision(
        priority: HearingRefreshPriority.pastHearing,
        ttl: const Duration(hours: 3),
        daysUntilHearing: days,
        reason: 'Previous hearing date has passed',
      );
    }

    if (days <= 1) {
      return HearingRefreshDecision(
        priority: HearingRefreshPriority.critical,
        ttl: const Duration(hours: 1),
        daysUntilHearing: days,
        reason: 'Hearing is today or tomorrow',
      );
    }

    if (days <= 3) {
      return HearingRefreshDecision(
        priority: HearingRefreshPriority.high,
        ttl: const Duration(hours: 3),
        daysUntilHearing: days,
        reason: 'Hearing is within three days',
      );
    }

    if (days <= 7) {
      return HearingRefreshDecision(
        priority: HearingRefreshPriority.medium,
        ttl: const Duration(hours: 6),
        daysUntilHearing: days,
        reason: 'Hearing is within seven days',
      );
    }

    if (days <= 30) {
      return HearingRefreshDecision(
        priority: HearingRefreshPriority.normal,
        ttl: const Duration(hours: 24),
        daysUntilHearing: days,
        reason: 'Hearing is within thirty days',
      );
    }

    return HearingRefreshDecision(
      priority: HearingRefreshPriority.low,
      ttl: const Duration(hours: 72),
      daysUntilHearing: days,
      reason: 'Hearing is more than thirty days away',
    );
  }
}
