import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/master_c/data/workspace_snapshot.dart';
import 'package:vakildesk/master_c/screens/calendar_screen.dart';
import 'package:vakildesk/master_c/screens/cases_screen.dart';
import 'package:vakildesk/master_c/widgets/vd_widgets.dart';

import 'fixtures.dart';

void main() {
  final asOf = DateTime(2026, 12, 24, 10);

  group('WorkspaceSnapshot metrics (C2/C4/C5/C7)', () {
    test('derives every dashboard count from local rows only', () {
      final snapshot = buildSampleSnapshot(now: asOf);
      expect(snapshot.databaseReady, isTrue);
      expect(snapshot.cases, hasLength(5));
      expect(snapshot.activeCaseCount, 3);
      expect(snapshot.archivedCases.map((row) => row['id']), [4]);
      expect(snapshot.recentCases.map((row) => row['id']), [5, 4, 3, 2, 1]);
      expect(snapshot.statusCounts, {'Pending': 2, 'Active': 1, 'Disposed': 1});
      expect(
        snapshot.courtWorkload,
        {
          'Dhule District Court (Test)': 1,
          'Synthetic Civil Court': 1,
          'No Hearing Court': 1,
        },
        reason: 'Archived and disposed cases do not count toward active court load',
      );
    });

    test('hearing windows and date-only handling', () {
      final snapshot = buildSampleSnapshot(now: asOf);
      expect(snapshot.today, DateTime(2026, 12, 24));
      expect(snapshot.todayHearings.single.isDiaryEntry, isTrue);
      expect(snapshot.tomorrowHearings, isEmpty);
      expect(
        snapshot.upcomingHearings.map((item) => item.date),
        [
          DateTime(2026, 12, 24),
          DateTime(2026, 12, 28),
          DateTime(2026, 12, 28),
          DateTime(2026, 12, 29),
        ],
      );

      // Date formatting accepts both the stored dd/MM/yyyy and ISO moments.
      expect(parseWorkspaceDate('28/12/2026'), DateTime(2026, 12, 28));
      expect(parseWorkspaceDate('2026-12-28T23:30:00.000'), DateTime(2026, 12, 28));
      expect(parseWorkspaceDate(''), isNull);
      expect(parseWorkspaceDate('not a date'), isNull);
      expect(formatShortDate(DateTime(2026, 12, 28)), '28 Dec 2026');
      expect(
        formatLongDate(DateTime(2026, 12, 24)),
        'Thursday, 24 December 2026',
      );
      expect(greetingForHour(8), 'Good morning');
      expect(greetingForHour(12), 'Good afternoon');
      expect(greetingForHour(17), 'Good evening');
    });

    test('flags same-day hearings for different cases as potential conflicts', () {
      final snapshot = buildSampleSnapshot(now: asOf);
      final conflicts = snapshot.potentialConflicts;
      expect(conflicts, hasLength(1));
      expect(conflicts.single.date, DateTime(2026, 12, 28));
      expect(conflicts.single.items, hasLength(2));
      expect(
        conflicts.single.items.map((item) => item.caseNumber),
        ['104/2026', '205/2026'],
      );
    });

    test('does not flag diary entries or duplicate rows for the same case', () {
      HearingItem item(int caseId, String number, {required bool diary}) =>
          HearingItem(
            caseId: caseId,
            caseNumber: number,
            clientName: 'Test',
            courtName: 'Test Court',
            date: DateTime(2026, 12, 30),
            rawDate: '30/12/2026',
            isDiaryEntry: diary,
            status: 'Pending',
          );
      final snapshot = WorkspaceSnapshot(
        asOf: asOf,
        cases: const [],
        clients: const [],
        tasks: const [],
        fees: const [],
        payments: const [],
        documents: const [],
        twins: const [],
        reconciliations: const [],
        hearings: [
          item(1, '1/2026', diary: false),
          item(1, '1/2026', diary: false),
          item(2, '2/2026', diary: true),
        ],
      );
      expect(snapshot.potentialConflicts, isEmpty);
    });

    test('derives tasks, balances and collection rate in integer paise', () {
      final snapshot = buildSampleSnapshot(now: asOf);
      expect(snapshot.pendingTaskCount, 2);
      expect(snapshot.overdueTaskCount, 1);
      expect(snapshot.overdueTaskRows.single['title'], 'Prepare draft');
      expect(snapshot.balance.billed, 150000);
      expect(snapshot.balance.received, 90000);
      expect(snapshot.balance.outstanding, 60000);
      expect(snapshot.balance.overpayments, 0);
      expect(snapshot.collectionRate, closeTo(0.6, 1e-9));
      expect(snapshot.unpaidFees, hasLength(1));
      expect(formatIndianCurrency(60000), contains('600'));
      expect(formatIndianCurrency(60000), contains('₹'));
    });

    test('builds six-month hearing and payment series ending at current month', () {
      final snapshot = buildSampleSnapshot(now: asOf);
      expect(
        snapshot.lastSixMonths().map((date) => '${date.year}-${date.month}'),
        ['2026-7', '2026-8', '2026-9', '2026-10', '2026-11', '2026-12'],
      );
      expect(snapshot.monthlyHearingCounts, [0, 0, 0, 0, 0, 4]);
      expect(snapshot.monthlyPaymentPaise, [0, 0, 0, 0, 50000, 40000]);

      final january = buildSampleSnapshot(now: DateTime(2027, 1, 10));
      expect(
        january.lastSixMonths().map((date) => '${date.year}-${date.month}'),
        ['2026-8', '2026-9', '2026-10', '2026-11', '2026-12', '2027-1'],
      );
      expect(january.monthlyPaymentPaise, [0, 0, 0, 50000, 40000, 0]);
    });

    test('tracks twin review queue and stale linked twins', () {
      final snapshot = buildSampleSnapshot(now: asOf);
      expect(snapshot.linkedTwins, hasLength(1));
      expect(snapshot.staleLinkedTwins, isEmpty);
      expect(snapshot.pendingReconciliations, hasLength(1));
      expect(snapshot.pendingReviewCount, 1);
      expect(snapshot.casesAwaitingReview.map((row) => row['id']), [1]);

      final later = DateTime(2027, 1, 5, 10);
      expect(snapshot.staleLinkedTwins, isEmpty);
      final staleSnapshot = WorkspaceSnapshot(
        asOf: later,
        cases: snapshot.cases,
        clients: snapshot.clients,
        tasks: snapshot.tasks,
        fees: snapshot.fees,
        payments: snapshot.payments,
        documents: snapshot.documents,
        twins: snapshot.twins,
        reconciliations: snapshot.reconciliations,
        hearings: snapshot.hearings,
      );
      expect(staleSnapshot.staleLinkedTwins, hasLength(1));
      expect(staleSnapshot.staleLinkedTwins.single['externalCaseId'], 'EXT-1');
    });

    test('computes client balances per client and recent activity', () {
      final snapshot = buildSampleSnapshot(now: asOf);
      final balances = snapshot.clientBalances;
      expect(balances[1]?.billed, 100000);
      expect(balances[1]?.received, 40000);
      expect(balances[1]?.outstanding, 60000);
      expect(balances[2]?.billed, 50000);
      expect(balances[2]?.received, 50000);
      expect(balances[2]?.outstanding, 0);

      final activity = snapshot.recentActivity;
      expect(activity, hasLength(6));
      expect(activity.first.title, 'Document added: Plaint.pdf');
      expect(activity.first.kind, 'document');
      expect(
        activity.map((item) => item.kind).toSet(),
        {'document', 'task', 'payment'},
      );
      // Sorted newest first by parsed local timestamp.
      for (var i = 1; i < activity.length; i++) {
        expect(
          activity[i - 1].date!.isBefore(activity[i].date!),
          isFalse,
        );
      }
    });

    test('empty snapshot reports zeroes and no fabricated activity', () {
      final empty = WorkspaceSnapshot.empty(now: asOf);
      expect(empty.databaseReady, isFalse);
      expect(empty.activeCaseCount, 0);
      expect(empty.pendingTaskCount, 0);
      expect(empty.todayHearings, isEmpty);
      expect(empty.upcomingHearings, isEmpty);
      expect(empty.balance.billed, 0);
      expect(empty.collectionRate, 0);
      expect(empty.potentialConflicts, isEmpty);
      expect(empty.recentActivity, isEmpty);
      expect(empty.clientBalances, isEmpty);
      expect(empty.monthlyHearingCounts, [0, 0, 0, 0, 0, 0]);
    });
  });

  group('Case board helpers (C5)', () {
    test('filters by status and separates archived rows', () {
      final cases = buildSampleSnapshot(now: asOf).cases;
      List<Object?> ids(String filter) => filterAndSortCases(
        cases: cases,
        query: '',
        filter: filter,
        sort: 'Recent',
      ).map((row) => row['id']).toList();

      expect(ids('All'), [5, 4, 3, 2, 1]);
      expect(ids('Active'), [5, 2, 1]);
      expect(ids('Pending'), [5, 1]);
      expect(ids('Disposed'), [3]);
      expect(ids('Archived'), [4]);
    });

    test('structured case number queries do not broaden across year or type', () {
      final cases = buildSampleSnapshot(now: asOf).cases;
      List<Object?> search(String query) => filterAndSortCases(
        cases: cases,
        query: query,
        filter: 'All',
        sort: 'Recent',
      ).map((row) => row['id']).toList();

      expect(search('104/2026'), [1]);
      expect(search('104/2025'), isEmpty);
      expect(search('104'), [1]);
      expect(search('CRIM 104/2026'), isEmpty);
      expect(search('meera'), [5, 4, 3, 2]);
      expect(search('dhule'), [1]);
      expect(search('Pending'), [5, 4, 1]);
      expect(search('  '), [5, 4, 3, 2, 1]);
    });

    test('sorts by hearing date with undated rows last', () {
      final cases = buildSampleSnapshot(now: asOf).cases;
      final sorted = filterAndSortCases(
        cases: cases,
        query: '',
        filter: 'All',
        sort: 'Hearing date',
      );
      expect(sorted.map((row) => row['id']), [4, 3, 2, 1, 5]);
    });

    test('classifies status tone and labels safely', () {
      expect(caseStatusLabel({'status': '  '}), 'Unspecified');
      expect(caseStatusLabel({'status': 'Pending'}), 'Pending');
      expect(caseStatusTone('Disposed'), VdTone.neutral);
      expect(caseStatusTone('Pending'), VdTone.warning);
      expect(isArchivedCase({'archivedAt': ''}), isFalse);
      expect(isArchivedCase({'archivedAt': '2026-02-01'}), isTrue);
      expect(isDisposedCase({'status': ' disposed '}), isTrue);
      expect(isActiveCaseRecord({'status': 'Pending'}), isTrue);
    });
  });

  group('Calendar helpers (C6)', () {
    test('week starts on Monday and month grid has 42 stable cells', () {
      expect(startOfWeek(DateTime(2026, 12, 24)), DateTime(2026, 12, 21));
      expect(startOfWeek(DateTime(2026, 12, 21)), DateTime(2026, 12, 21));
      expect(startOfWeek(DateTime(2026, 12, 27)), DateTime(2026, 12, 21));
      expect(addMonths(DateTime(2026, 12, 15), 1), DateTime(2027, 1, 1));
      expect(addMonths(DateTime(2026, 1, 15), -1), DateTime(2025, 12, 1));

      final grid = monthGridDays(DateTime(2026, 12, 10));
      expect(grid, hasLength(42));
      expect(grid.first, DateTime(2026, 11, 30));
      expect(grid.first.weekday, DateTime.monday);
      expect(grid.last, DateTime(2027, 1, 10));
      for (var i = 1; i < grid.length; i++) {
        expect(grid[i].difference(grid[i - 1]).inDays, 1);
      }
      // Day cells are midnight-normalised regardless of the supplied time.
      expect(grid.first.hour, 0);
      expect(grid.first.minute, 0);
    });

    test('filters hearings by day and conflicts by range inclusively', () {
      final snapshot = buildSampleSnapshot(now: asOf);
      expect(hearingsForDay(snapshot, DateTime(2026, 12, 28)), hasLength(2));
      expect(hearingsForDay(snapshot, DateTime(2026, 12, 24, 18)), hasLength(1));
      expect(hearingsForDay(snapshot, DateTime(2026, 12, 25)), isEmpty);
      expect(hearingsForDay(null, DateTime(2026, 12, 28)), isEmpty);

      expect(
        conflictsInRange(snapshot, DateTime(2026, 12, 28), DateTime(2026, 12, 28)),
        hasLength(1),
      );
      expect(
        conflictsInRange(snapshot, DateTime(2026, 12, 1), DateTime(2026, 12, 27)),
        isEmpty,
      );
      expect(
        conflictsInRange(snapshot, DateTime(2026, 12, 1), DateTime(2026, 12, 31)),
        hasLength(1),
      );
      expect(
        conflictsInRange(null, DateTime(2026, 12, 1), DateTime(2026, 12, 31)),
        isEmpty,
      );
    });
  });
}
