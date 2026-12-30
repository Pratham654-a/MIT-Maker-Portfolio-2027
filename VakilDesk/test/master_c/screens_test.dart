import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vakildesk/app_config.dart';
import 'package:vakildesk/master_c/screens/calendar_screen.dart';
import 'package:vakildesk/master_c/screens/cases_screen.dart';
import 'package:vakildesk/master_c/screens/client360_screen.dart';
import 'package:vakildesk/master_c/screens/evaluation_info_screen.dart';
import 'package:vakildesk/master_c/screens/insights_screen.dart';
import 'package:vakildesk/master_c/screens/more_screen.dart';
import 'package:vakildesk/master_c/screens/today_dashboard.dart';
import 'package:vakildesk/master_c/theme/vd_theme.dart';
import 'package:vakildesk/settings_service.dart';

import 'fixtures.dart';

Future<void> pumpScreen(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(420, 900),
  double textScale = 1.0,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: VdTheme.light(),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: inner!,
      ),
      home: child,
    ),
  );
  await tester.pump();
}

void main() {
  final asOf = DateTime(2026, 12, 24, 10);

  group('C2 Today dashboard', () {
    testWidgets('shows local KPIs, conflict banner and evaluation demo entry', (
      tester,
    ) async {
      final calls = <String>[];
      final snapshot = buildSampleSnapshot(now: asOf);
      await pumpScreen(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: TodayDashboard(
              snapshot: snapshot,
              profile: sampleProfile(),
              loading: false,
              onRefresh: () async => calls.add('refresh'),
              onOpenCases: () => calls.add('cases'),
              onOpenCalendar: () => calls.add('calendar'),
              onOpenAssistant: () => calls.add('assistant'),
              onOpenInsights: () => calls.add('insights'),
              onOpenClients: () => calls.add('clients'),
              onOpenGuidedDemo: () => calls.add('guided'),
              onOpenCase: (id) => calls.add('case:$id'),
              evaluation: true,
            ),
          ),
        ),
      );
      expect(find.textContaining('Adv. Aarav Test'), findsOneWidget);
      expect(find.text('Thursday, 24 December 2026'), findsOneWidget);
      expect(find.text('Practice at a glance'), findsOneWidget);
      expect(find.text('Active Cases'), findsOneWidget);
      expect(find.text('Outstanding Fees'), findsOneWidget);
      expect(find.text('Hearing clash review'), findsOneWidget);
      expect(
        find.textContaining('potential same-day conflict'),
        findsOneWidget,
      );
      expect(find.text('Try the fictional guided demo'), findsOneWidget);
      expect(find.textContaining('104/2026'), findsWidgets);
      expect(find.textContaining('205/2026'), findsWidgets);
      expect(find.textContaining('60% collected'), findsOneWidget);

      await tester.ensureVisible(find.text('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('Refresh').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Refresh'));
      await tester.pump();
      expect(calls, contains('refresh'));

      await tester.ensureVisible(find.text('Open demo guide'));
      await tester.tap(find.text('Open demo guide'));
      expect(calls, contains('guided'));

      await tester.ensureVisible(find.text('Ask VakilDesk'));
      await tester.tap(find.text('Ask VakilDesk'));
      expect(calls, contains('assistant'));

      expect(find.text('Client 360'), findsOneWidget);
      await tester.ensureVisible(find.text('Client 360'));
      await tester.tap(find.text('Client 360'));
      expect(calls, contains('clients'));
    });

    testWidgets(
      'hides demo card outside evaluation and shows loading/empty notices',
      (tester) async {
        await pumpScreen(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: TodayDashboard(
                snapshot: emptyReadySnapshot(now: asOf),
                profile: const AppSettings(),
                loading: true,
                loadNotice: 'Some workspace tables could not be read.',
                onRefresh: () async {},
                onOpenCases: () {},
                onOpenCalendar: () {},
                onOpenAssistant: () {},
                onOpenInsights: () {},
                onOpenClients: () {},
                onOpenGuidedDemo: () {},
                onOpenCase: (_) {},
              ),
            ),
          ),
        );
        expect(find.text('Try the fictional guided demo'), findsNothing);
        expect(find.text('Reading local records…'), findsOneWidget);
        expect(find.text('Workspace notice'), findsOneWidget);
        expect(find.textContaining('Some workspace tables'), findsOneWidget);
        expect(
          find.text(
            'No upcoming hearing dates are recorded in the local workspace.',
          ),
          findsOneWidget,
        );
        expect(
          find.text('No recent local activity to show yet.'),
          findsOneWidget,
        );
        expect(find.text('0'), findsWidgets);
      },
    );

    testWidgets('renders at 320px with 2x text without overflow', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: TodayDashboard(
              snapshot: buildSampleSnapshot(now: asOf),
              profile: sampleProfile(),
              loading: false,
              onRefresh: () async {},
              onOpenCases: () {},
              onOpenCalendar: () {},
              onOpenAssistant: () {},
              onOpenInsights: () {},
              onOpenClients: () {},
              onOpenGuidedDemo: () {},
              onOpenCase: (_) {},
              evaluation: true,
            ),
          ),
        ),
        size: const Size(360, 700),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Practice at a glance'), findsOneWidget);
      expect(find.text('Try the fictional guided demo'), findsOneWidget);
    });
  });

  group('C5 Case board', () {
    testWidgets('searches, filters, sorts and shows local metadata', (
      tester,
    ) async {
      final snapshot = buildSampleSnapshot(now: asOf);
      await pumpScreen(
        tester,
        Scaffold(body: CasesTab(initialSnapshot: snapshot)),
      );
      expect(find.text('Case board'), findsOneWidget);
      expect(find.textContaining('5 recorded'), findsOneWidget);
      expect(find.text('501/2026'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('104/2026'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('104/2026'), findsOneWidget);

      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(0);
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('casesSearchField')),
        '104/2026',
      );
      await tester.pump();
      expect(find.text('104/2026'), findsWidgets);
      expect(find.text('205/2026'), findsNothing);
      expect(find.text('501/2026'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('casesSearchField')),
        '',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Pending'));
      await tester.pump();
      expect(find.text('501/2026'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('104/2026'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('104/2026'), findsOneWidget);
      expect(find.text('205/2026'), findsNothing);

      position.jumpTo(0);
      await tester.pump();
      final archivedChip = find.widgetWithText(ChoiceChip, 'Archived');
      await tester.ensureVisible(archivedChip);
      await tester.pumpAndSettle();
      await tester.tap(archivedChip);
      await tester.pump();
      expect(find.text('401/2024'), findsOneWidget);
      expect(find.text('104/2026'), findsNothing);
    });

    testWidgets('shows safe empty state for unmatched search', (tester) async {
      await pumpScreen(
        tester,
        Scaffold(
          body: CasesTab(initialSnapshot: emptyReadySnapshot(now: asOf)),
        ),
      );
      expect(find.textContaining('0 recorded'), findsOneWidget);
      expect(find.text('No cases yet'), findsOneWidget);
      expect(find.text('Add Case'), findsWidgets);
    });
  });

  group('C6 Calendar', () {
    testWidgets(
      'switches Day, Week and Month and reviews date-only conflicts',
      (tester) async {
        final snapshot = buildSampleSnapshot(now: asOf);
        await pumpScreen(
          tester,
          Scaffold(
            body: CalendarTab(
              initialSnapshot: snapshot,
              initialDate: DateTime(2026, 12, 24),
            ),
          ),
        );
        expect(find.text('December 2026'), findsOneWidget);
        expect(find.text('Potential same-day conflict'), findsOneWidget);
        expect(find.text('Month'), findsOneWidget);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Day'));
        await tester.pump();
        expect(find.text('Today · 24 Dec 2026'), findsOneWidget);
        expect(find.text('1 hearing recorded'), findsOneWidget);
        expect(find.textContaining('Diary entry'), findsWidgets);
        expect(find.text('Potential same-day conflict'), findsNothing);

        await tester.tap(find.byTooltip('Next period'));
        await tester.pump();
        expect(find.text('25 Dec 2026'), findsOneWidget);
        expect(find.text('No hearings on this date'), findsOneWidget);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Week'));
        await tester.pump();
        expect(find.text('21 Dec 2026 – 27 Dec 2026'), findsOneWidget);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Month'));
        await tester.pump();
        expect(find.text('December 2026'), findsOneWidget);
        expect(find.text('Potential same-day conflict'), findsOneWidget);

        await tester.tap(find.text('Today'));
        await tester.pump();
        expect(find.textContaining('24 Dec 2026'), findsWidgets);
      },
    );
  });

  group('C4/C7 Insights and Client 360', () {
    testWidgets('InsightsView reports observed counts and charts only', (
      tester,
    ) async {
      var detailed = 0;
      await pumpScreen(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: InsightsView(
              snapshot: buildSampleSnapshot(now: asOf),
              onOpenDetailed: () => detailed++,
            ),
          ),
        ),
      );
      expect(find.text('Practice insights'), findsOneWidget);
      expect(find.text('Total billed'), findsOneWidget);
      expect(find.text('Received'), findsOneWidget);
      expect(find.text('Outstanding'), findsOneWidget);
      expect(find.text('Collection rate'), findsOneWidget);
      expect(find.text('Active cases'), findsOneWidget);
      expect(find.text('Open tasks'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
      expect(find.text('Case mix'), findsOneWidget);
      expect(find.text('Hearing record'), findsOneWidget);
      expect(find.text('Collections'), findsOneWidget);
      expect(find.text('Client balances'), findsOneWidget);
      expect(find.textContaining('Aarav Test'), findsWidgets);
      await tester.tap(find.text('Open date-range analytics'));
      expect(detailed, 1);
    });

    testWidgets('InsightsView handles empty records without invented data', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: InsightsView(snapshot: emptyReadySnapshot(now: asOf)),
          ),
        ),
      );
      expect(find.text('No client records'), findsOneWidget);
      expect(find.text('—'), findsWidgets);
      expect(find.text('No fees to compare'), findsOneWidget);
      expect(find.text('Open date-range analytics'), findsNothing);
    });

    testWidgets('Client 360 list searches client name, phone or email', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        Client360ListScreen(initialSnapshot: buildSampleSnapshot(now: asOf)),
      );
      expect(find.text('2 clients'), findsOneWidget);
      expect(find.text('Aarav Test'), findsOneWidget);
      expect(find.text('Meera Demo'), findsOneWidget);
      expect(find.textContaining('Due ₹600'), findsOneWidget);
      expect(find.text('No dues'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('client360Search')),
        'meera@example.com',
      );
      await tester.pump();
      expect(find.text('Meera Demo'), findsOneWidget);
      expect(find.text('Aarav Test'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('client360Search')),
        'no-such-client',
      );
      await tester.pump();
      expect(find.text('No matching clients'), findsOneWidget);
    });
  });

  group('C11/C12/C16 More, evaluation info and privacy copy', () {
    tearDown(AppConfig.resetForTesting);

    testWidgets(
      'More hub switches tabs and gates Judicial search by build mode',
      (tester) async {
        AppConfig.overrideForTesting(AppConfig.evaluation);
        final calls = <String>[];
        await pumpScreen(
          tester,
          Scaffold(
            body: MoreTab(
              onOpenSettings: () async => calls.add('settings'),
              onSwitchToAssistant: () => calls.add('assistant'),
              onSwitchToCalendar: () => calls.add('calendar'),
              onSwitchToCases: () => calls.add('cases'),
            ),
          ),
        );
        expect(find.text('Evaluation build · synthetic only'), findsOneWidget);
        await tester.tap(find.text('Case board'));
        expect(calls, contains('cases'));

        await tester.scrollUntilVisible(
          find.text('Judicial search'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Judicial search'), findsOneWidget);
        expect(find.text('Guided fictional demo'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Privacy & security'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Privacy & security'), findsOneWidget);
      },
    );

    testWidgets('More hub hides evaluation-only judicial link in production', (
      tester,
    ) async {
      AppConfig.overrideForTesting(AppConfig.production);
      await pumpScreen(
        tester,
        Scaffold(
          body: MoreTab(
            onOpenSettings: () async {},
            onSwitchToAssistant: () {},
            onSwitchToCalendar: () {},
            onSwitchToCases: () {},
          ),
        ),
      );
      expect(find.text('Evaluation build · synthetic only'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Guided fictional demo'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Judicial search'), findsNothing);
      expect(find.text('Guided fictional demo'), findsOneWidget);
    });

    testWidgets(
      'EvaluationInfoScreen reports verified evaluation configuration and caveat',
      (tester) async {
        AppConfig.overrideForTesting(AppConfig.evaluation);
        await pumpScreen(
          tester,
          const EvaluationInfoScreen(),
          size: const Size(420, 900),
        );
        expect(find.text('Evaluation & build info'), findsOneWidget);
        expect(find.text('Synthetic evaluation workspace'), findsOneWidget);
        expect(find.text('Evaluation build'), findsWidgets);
        expect(find.text('vakildesk_synthetic_test.db'), findsOneWidget);
        expect(find.text('evaluation_document_vault'), findsOneWidget);
        expect(find.text('SQLite V14'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Reference design caveat'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Reference design caveat'), findsOneWidget);
        expect(find.textContaining('exact pixel fidelity'), findsOneWidget);
      },
    );

    testWidgets(
      'EvaluationInfoScreen states when configuration is uninitialised',
      (tester) async {
        AppConfig.resetForTesting();
        await pumpScreen(tester, const EvaluationInfoScreen());
        expect(find.text('Not initialized in this context'), findsWidgets);
        expect(find.text('VakilDesk workspace'), findsOneWidget);
      },
    );
  });
}
