import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/practice_analytics_screen.dart';
import 'package:vakildesk/practice_analytics_service.dart';

void main() {
  testWidgets('renders empty state panels when no records are available', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 10000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: PracticeAnalyticsScreen(
          service: _TestAnalyticsService(_emptySnapshot()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No payments recorded.'), findsOneWidget);
    expect(find.text('No cases recorded.'), findsOneWidget);
    expect(find.text('No tasks recorded.'), findsOneWidget);
    expect(find.text('No client records available.'), findsOneWidget);
  });

  testWidgets('shows a singular case label in client financial summaries', (
    tester,
  ) async {
    final snapshot = _emptySnapshot(
      clientSummaries: const [
        ClientPracticeSummary(
          clientId: 1,
          name: 'Asha Nair',
          caseCount: 1,
          billedPaise: 100,
          receivedPaise: 0,
          outstandingPaise: 100,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PracticeAnalyticsScreen(service: _TestAnalyticsService(snapshot)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();

    expect(find.text('1 case • Billed ₹1.00 • Received ₹0.00'), findsOneWidget);
  });

  testWidgets('shows a retryable error state when loading fails', (
    tester,
  ) async {
    final service = _TestAnalyticsService(
      _emptySnapshot(),
      error: StateError('synthetic load failure'),
    );
    await tester.pumpWidget(
      MaterialApp(home: PracticeAnalyticsScreen(service: service)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unable to load practice analytics.'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(service.loadCalls, 2);
    expect(find.text('Unable to load practice analytics.'), findsOneWidget);
  });
}

PracticeAnalyticsSnapshot _emptySnapshot({
  List<ClientPracticeSummary> clientSummaries = const [],
}) {
  return PracticeAnalyticsSnapshot(
    totalCases: 0,
    activeCases: 0,
    archivedCases: 0,
    disposedCases: 0,
    caseStatuses: const {},
    courtDistribution: const {},
    upcomingHearings: 0,
    totalBilledPaise: 0,
    totalReceivedPaise: 0,
    outstandingPaise: 0,
    collectionEfficiency: 0,
    monthlyPayments: const [],
    paymentMethods: const {},
    pendingTasks: 0,
    completedTasks: 0,
    overdueTasks: 0,
    highPriorityTasks: 0,
    upcomingTasks: 0,
    taskCompletionRate: 0,
    totalClients: clientSummaries.length,
    activeClients: 0,
    clientSummaries: clientSummaries,
    caseRegistrationTrendAvailable: false,
  );
}

class _TestAnalyticsService extends PracticeAnalyticsService {
  _TestAnalyticsService(this.snapshot, {this.error});

  final PracticeAnalyticsSnapshot snapshot;
  final Object? error;
  int loadCalls = 0;

  @override
  Future<PracticeAnalyticsSnapshot> load({
    required DateTime startDate,
    required DateTime endDate,
    DateTime? asOf,
  }) async {
    loadCalls++;
    if (error != null) throw error!;
    return snapshot;
  }
}
