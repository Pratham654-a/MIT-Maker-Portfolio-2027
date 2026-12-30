import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/practice_analytics_service.dart';

void main() {
  final rangeStart = DateTime(2026, 3, 1);
  final rangeEnd = DateTime(2026, 3, 31);
  final asOf = DateTime(2026, 3, 10, 14);

  PracticeAnalyticsSnapshot calculate({
    List<Map<String, dynamic>> cases = const [],
    List<Map<String, dynamic>> clients = const [],
    List<Map<String, dynamic>> fees = const [],
    List<Map<String, dynamic>> payments = const [],
    List<Map<String, dynamic>> tasks = const [],
    DateTime? startDate,
    DateTime? endDate,
    DateTime? now,
  }) {
    return PracticeAnalyticsService.calculate(
      cases: cases,
      clients: clients,
      fees: fees,
      payments: payments,
      tasks: tasks,
      startDate: startDate ?? rangeStart,
      endDate: endDate ?? rangeEnd,
      asOf: now ?? asOf,
    );
  }

  test('empty records produce zero-safe analytics', () {
    final result = calculate();

    expect(result.totalCases, 0);
    expect(result.totalBilledPaise, 0);
    expect(result.totalReceivedPaise, 0);
    expect(result.outstandingPaise, 0);
    expect(result.collectionEfficiency, 0);
    expect(result.taskCompletionRate, 0);
    expect(result.monthlyPayments, hasLength(1));
    expect(result.monthlyPayments.single.amountPaise, 0);
    expect(result.caseRegistrationTrendAvailable, isFalse);
  });

  test('keeps financial calculations in integer paise', () {
    final result = calculate(
      cases: [
        {'id': 1, 'clientId': 7},
        {'id': 2, 'clientId': 8},
      ],
      clients: [
        {'id': 7, 'name': 'Client A'},
        {'id': 8, 'name': 'Client B'},
      ],
      fees: [
        {'id': 10, 'caseId': 1, 'amount': 10001},
        {'id': 11, 'caseId': 1, 'amount': 9900},
        {'id': 12, 'caseId': 2, 'amount': 5000},
      ],
      payments: [
        {
          'id': 1,
          'feeId': 10,
          'amount': 1000,
          'paymentDate': '2026-03-01',
          'paymentMethod': 'UPI',
        },
        {
          'id': 2,
          'feeId': 10,
          'amount': 2000,
          'paymentDate': 'not-a-date',
          'paymentMethod': 'Cash',
        },
        {
          'id': 3,
          'feeId': 11,
          'amount': 9900,
          'paymentDate': '2026-03-31',
          'paymentMethod': 'Cash',
        },
        {
          'id': 4,
          'feeId': 12,
          'amount': 7000,
          'paymentDate': '2026-03-15',
          'paymentMethod': 'Bank Transfer',
        },
      ],
    );

    expect(result.totalBilledPaise, 24901);
    expect(result.totalReceivedPaise, 19900);
    expect(result.outstandingPaise, 7001);
    expect(result.collectionEfficiency, closeTo(19900 / 24901, 0.000001));
    expect(result.paymentMethods, {
      'UPI': 1000,
      'Cash': 11900,
      'Bank Transfer': 7000,
    });
    expect(result.monthlyPayments.single.amountPaise, 17900);
    expect(result.clientSummaries[0].name, 'Client A');
    expect(result.clientSummaries[0].billedPaise, 19901);
    expect(result.clientSummaries[0].receivedPaise, 12900);
    expect(result.clientSummaries[0].outstandingPaise, 7001);
    expect(result.clientSummaries[1].outstandingPaise, 0);
  });

  test('duplicate joined records are counted once by their primary key', () {
    final result = calculate(
      cases: [
        {'id': 1, 'clientId': 4, 'status': 'Pending', 'courtName': 'Court A'},
        {'id': 1, 'clientId': 4, 'status': 'Disposed', 'courtName': 'Wrong'},
      ],
      clients: [
        {'id': 4, 'name': 'Client'},
        {'id': 4, 'name': 'Duplicate'},
      ],
      fees: [
        {'id': 8, 'caseId': 1, 'amount': 500},
        {'id': 8, 'caseId': 1, 'amount': 500},
      ],
      payments: [
        {
          'id': 9,
          'feeId': 8,
          'amount': 200,
          'paymentDate': '2026-03-10',
          'paymentMethod': 'Cash',
        },
        {
          'id': 9,
          'feeId': 8,
          'amount': 200,
          'paymentDate': '2026-03-10',
          'paymentMethod': 'Cash',
        },
      ],
      tasks: [
        {'id': 10, 'status': 'Pending'},
        {'id': 10, 'status': 'Completed'},
      ],
    );

    expect(result.totalCases, 1);
    expect(result.activeCases, 1);
    expect(result.caseStatuses, {'Pending': 1});
    expect(result.courtDistribution, {'Court A': 1});
    expect(result.totalBilledPaise, 500);
    expect(result.totalReceivedPaise, 200);
    expect(result.pendingTasks, 1);
    expect(result.completedTasks, 0);
    expect(result.totalClients, 1);
  });

  test('archives and disposed status are reported distinctly', () {
    final result = calculate(
      cases: [
        {'id': 1, 'status': 'Pending'},
        {'id': 2, 'status': 'Disposed'},
        {'id': 3, 'status': 'Ongoing', 'archivedAt': '2026-02-10'},
        {'id': 4, 'status': 'Disposed', 'archivedAt': '2026-02-11'},
      ],
    );

    expect(result.totalCases, 4);
    expect(result.activeCases, 1);
    expect(result.archivedCases, 2);
    expect(result.disposedCases, 2);
    expect(result.caseStatuses, {'Pending': 1, 'Disposed': 2, 'Ongoing': 1});
  });

  test('date range includes both boundaries and inserts zero months', () {
    final result = calculate(
      fees: [
        {'id': 1, 'caseId': 1, 'amount': 1000},
      ],
      payments: [
        {
          'id': 1,
          'feeId': 1,
          'amount': 100,
          'paymentDate': '2026-02-28T12:00:00',
          'paymentMethod': 'Cash',
        },
        {
          'id': 2,
          'feeId': 1,
          'amount': 200,
          'paymentDate': '2026-04-01T23:59:59',
          'paymentMethod': 'UPI',
        },
      ],
      startDate: DateTime(2026, 2, 28),
      endDate: DateTime(2026, 4, 1),
    );

    expect(result.monthlyPayments, hasLength(3));
    expect(result.monthlyPayments.map((item) => item.amountPaise), [
      100,
      0,
      200,
    ]);
  });

  test('invalid dates are omitted from trends and upcoming counts', () {
    final result = calculate(
      cases: [
        {'id': 1, 'status': 'Pending', 'hearingDate': '31/02/2026'},
        {'id': 2, 'status': 'Pending', 'hearingDate': '11/03/2026'},
      ],
      fees: [
        {'id': 1, 'caseId': 2, 'amount': 100},
      ],
      payments: [
        {
          'id': 1,
          'feeId': 1,
          'amount': 25,
          'paymentDate': '2026-02-30',
          'paymentMethod': 'Cash',
        },
      ],
      tasks: [
        {'id': 1, 'status': 'Pending', 'dueDate': '2026-02-30'},
      ],
    );

    expect(result.upcomingHearings, 1);
    expect(result.monthlyPayments.single.amountPaise, 0);
    expect(result.totalReceivedPaise, 25);
    expect(result.overdueTasks, 0);
  });

  test('pending overdue tasks are strict before today', () {
    final result = calculate(
      tasks: [
        {
          'id': 1,
          'status': 'Pending',
          'priority': 'High',
          'dueDate': '2026-03-09',
        },
        {
          'id': 2,
          'status': 'Pending',
          'priority': 'High',
          'dueDate': '2026-03-10',
        },
        {
          'id': 3,
          'status': 'Pending',
          'priority': 'Medium',
          'dueDate': '2026-03-17',
        },
        {
          'id': 4,
          'status': 'Pending',
          'priority': 'Medium',
          'dueDate': '2026-03-18',
        },
        {
          'id': 5,
          'status': 'Completed',
          'priority': 'High',
          'dueDate': '2026-03-01',
        },
      ],
    );

    expect(result.pendingTasks, 4);
    expect(result.completedTasks, 1);
    expect(result.overdueTasks, 1);
    expect(result.highPriorityTasks, 2);
    expect(result.upcomingTasks, 2);
    expect(result.taskCompletionRate, 0.2);
  });

  test('invalid statuses and financial amounts do not affect calculations', () {
    final result = calculate(
      cases: [
        {'id': 1, 'status': '   ', 'courtName': ''},
        {'status': 'Pending'},
      ],
      clients: [
        {'id': 1, 'name': '  '},
        {'name': 'No identifier'},
      ],
      fees: [
        {'id': 1, 'caseId': 1, 'amount': 0},
        {'id': 2, 'caseId': 1, 'amount': -100},
        {'id': 3, 'caseId': 1, 'amount': 100.5},
      ],
      payments: [
        {'id': 1, 'feeId': 1, 'amount': -20, 'paymentDate': '2026-03-10'},
        {
          'id': 2,
          'feeId': 2,
          'amount': 'not-an-amount',
          'paymentDate': '2026-03-10',
        },
      ],
      tasks: [
        {'id': 1, 'status': 'In progress', 'dueDate': '2026-03-01'},
      ],
    );

    expect(result.totalCases, 1);
    expect(result.caseStatuses, {'Unspecified': 1});
    expect(result.courtDistribution, {'Unspecified': 1});
    expect(result.totalClients, 1);
    expect(result.clientSummaries.single.name, 'Client 1');
    expect(result.totalBilledPaise, 0);
    expect(result.totalReceivedPaise, 0);
    expect(result.pendingTasks, 0);
    expect(result.completedTasks, 0);
    expect(result.taskCompletionRate, 0);
  });

  test('overpayments do not create negative outstanding balances', () {
    final result = calculate(
      fees: [
        {'id': 1, 'caseId': 1, 'amount': 100},
      ],
      payments: [
        {
          'id': 1,
          'feeId': 1,
          'amount': 150,
          'paymentDate': '2026-03-10',
          'paymentMethod': 'Cash',
        },
      ],
    );

    expect(result.outstandingPaise, 0);
    expect(result.totalReceivedPaise, 150);
    expect(result.collectionEfficiency, 1.5);
  });

  test('client outstanding sums unpaid balances per fee record', () {
    final result = calculate(
      cases: [
        {'id': 1, 'clientId': 7},
      ],
      clients: [
        {'id': 7, 'name': 'Client'},
      ],
      fees: [
        {'id': 1, 'caseId': 1, 'amount': 100},
        {'id': 2, 'caseId': 1, 'amount': 100},
      ],
      payments: [
        {
          'id': 1,
          'feeId': 1,
          'amount': 150,
          'paymentDate': '2026-03-10',
          'paymentMethod': 'UPI',
        },
      ],
    );

    expect(result.totalBilledPaise, 200);
    expect(result.totalReceivedPaise, 150);
    expect(result.outstandingPaise, 100);
    expect(result.clientSummaries.single.outstandingPaise, 100);
  });

  test('archived cases do not contribute upcoming hearing workload', () {
    final result = calculate(
      cases: [
        {'id': 1, 'status': 'Pending', 'hearingDate': '2026-03-10'},
        {
          'id': 2,
          'status': 'Pending',
          'hearingDate': '2026-03-11',
          'archivedAt': '2026-03-01',
        },
        {'id': 3, 'status': 'Disposed', 'hearingDate': '2026-03-12'},
        {'id': 4, 'status': 'Pending', 'hearingDate': '2026-03-09'},
      ],
    );

    expect(result.upcomingHearings, 1);
  });

  test('client activity requires a non-archived non-disposed case', () {
    final result = calculate(
      cases: [
        {'id': 1, 'clientId': 1, 'status': 'Ongoing'},
        {'id': 2, 'clientId': 2, 'status': 'Disposed'},
        {'id': 3, 'clientId': 3, 'status': 'Pending', 'archivedAt': 'x'},
      ],
      clients: [
        {'id': 1, 'name': 'Active'},
        {'id': 2, 'name': 'Disposed'},
        {'id': 3, 'name': 'Archived'},
        {'id': 4, 'name': 'No cases'},
      ],
    );

    expect(result.totalClients, 4);
    expect(result.activeClients, 1);
    expect(result.clientSummaries.map((client) => client.caseCount), [
      1,
      1,
      1,
      0,
    ]);
  });
}
