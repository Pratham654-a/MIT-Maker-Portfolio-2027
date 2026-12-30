import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vakildesk/app_config.dart';
import 'package:vakildesk/database_helper.dart';
import 'package:vakildesk/judicial_twin_service.dart';
import 'package:vakildesk/main.dart';
import 'package:vakildesk/master_c/screens/assistant_screen.dart';
import 'package:vakildesk/master_c/screens/case_detail_screen.dart';
import 'package:vakildesk/master_c/screens/client360_screen.dart';
import 'package:vakildesk/master_c/screens/guided_demo_screen.dart';
import 'package:vakildesk/master_c/screens/privacy_security_screen.dart';
import 'package:vakildesk/master_c/theme/vd_theme.dart';
import 'package:vakildesk/settings_service.dart';

final helper = DatabaseHelper.instance;

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('vakildesk_c_flow_');
    final prior = await databaseFactory.getDatabasesPath();
    addTearDown(() async {
      await databaseFactory.setDatabasesPath(prior);
      AppConfig.resetForTesting();
      await dir.delete(recursive: true);
    });
    await databaseFactory.setDatabasesPath(dir.path);
    AppConfig.overrideForTesting(AppConfig.evaluation);
    final db = await helper.database;
    addTearDown(() async {
      final current = await helper.database;
      await current.close();
    });
    expect(db.path, p.join(dir.path, 'vakildesk_synthetic_test.db'));
    expect(await db.getVersion(), 14);
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(420, 900),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(key: UniqueKey(), theme: VdTheme.light(), home: child),
    );
    await tester.pumpAndSettle();
  }

  group('C8/C14 guided fictional demo', () {
    testWidgets('refuses creation outside the evaluation build', (
      tester,
    ) async {
      AppConfig.overrideForTesting(AppConfig.production);
      await pumpScreen(tester, const GuidedDemoScreen());
      expect(find.text('Evaluation-only guide'), findsOneWidget);
      expect(find.text('Not created yet'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('createDemoRecords')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('createDemoRecords')),
      );
      expect(button.onPressed, isNull);
      expect(find.text('Create fictional records?'), findsNothing);
      // Restore the identity matching the already-open harness database to
      // verify the refused action did not write anything.
      AppConfig.overrideForTesting(AppConfig.evaluation);
      expect(await helper.getClients(), isEmpty);
      expect(await helper.getCases(), isEmpty);
    });

    testWidgets(
      'creates the two fictional matters after confirmation and blocks duplicates',
      (tester) async {
        await pumpScreen(tester, const GuidedDemoScreen());
        expect(find.text('Fictional records'), findsOneWidget);
        expect(find.text('Not created yet'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('createDemoRecords')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const ValueKey('createDemoRecords')));
        await tester.pumpAndSettle();
        expect(find.text('Create fictional records?'), findsOneWidget);
        await tester.tap(find.text('Create records'));
        await tester.pumpAndSettle();
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        position.jumpTo(0);
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Two fictional demo cases are ready in the evaluation workspace.',
          ),
          findsOneWidget,
        );
        expect(
          find.text('Both synthetic demo matters are present'),
          findsOneWidget,
        );
        final clients = await helper.getClients();
        final cases = await helper.getCases();
        expect(clients.map((c) => c['name']).toSet(), {
          'Aarav Test',
          'Meera Demo',
        });
        expect(cases.map((c) => c['caseNumber']).toSet(), {
          '104/2026',
          '205/2026',
        });

        // A second attempt must stop safely without replacing or duplicating rows.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('createDemoRecords')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const ValueKey('createDemoRecords')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Create records'));
        await tester.pumpAndSettle();
        position.jumpTo(0);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Demo records could not be created'),
          findsOneWidget,
        );
        expect(await helper.getClients(), hasLength(2));
        expect(await helper.getCases(), hasLength(2));
      },
    );
  });

  group('C5/C7 SQLite-backed detail screens', () {
    testWidgets(
      'Client 360 opens a client profile with linked cases and safe empty sections',
      (tester) async {
        await JudicialWorkspace().createDemo();
        final cases = await helper.getCases();
        final aarav = cases.singleWhere((c) => c['caseNumber'] == '104/2026');
        final caseId = aarav['id'] as int;
        final clientId = aarav['clientId'] as int;
        await helper.insertDocument({
          'caseId': caseId,
          'name': 'Synthetic vakalatnama.pdf',
          'filePath': 'synthetic/vakalatnama.pdf',
          'category': 'vakalatnama',
          'addedAt': '2026-12-20T10:00:00.000',
        });

        await pumpScreen(tester, const Client360ListScreen());
        expect(find.text('2 clients'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Aarav Test'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Aarav Test'));
        await tester.pumpAndSettle();

        expect(find.text('Client 360'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Matters'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('1 linked case'), findsNWidgets(2));
        expect(find.text('104/2026'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Fees & payments'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Fees & payments'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Documents'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Synthetic vakalatnama.pdf'), findsOneWidget);
        expect(find.text('VAKALATNAMA'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('No pending tasks for this client.'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('No pending tasks for this client.'), findsOneWidget);

        // A missing id shows an explicit error instead of an invented profile.
        await pumpScreen(tester, const Client360DetailScreen(clientId: 99999));
        expect(find.text('Client unavailable'), findsOneWidget);
        expect(clientId, isPositive);
      },
    );

    testWidgets(
      'Case detail shows stored sections and labels documents by category',
      (tester) async {
        await JudicialWorkspace().createDemo();
        final cases = await helper.getCases();
        final caseId =
            cases.singleWhere((c) => c['caseNumber'] == '104/2026')['id']
                as int;
        await helper.insertTask({
          'caseId': caseId,
          'title': 'Prepare synthetic list',
          'dueDate': '2026-12-27',
          'createdAt': '2026-12-24T09:00:00.000',
        });
        await helper.insertFee({
          'caseId': caseId,
          'description': 'Synthetic fee',
          'amount': 500000,
          'createdAt': '2026-12-20T10:00:00.000',
        });
        await helper.insertDocument({
          'caseId': caseId,
          'name': 'Filing bundle.pdf',
          'filePath': 'synthetic/filing.pdf',
          'category': 'pleading',
          'addedAt': '2026-12-20T10:00:00.000',
        });

        await pumpScreen(tester, CaseDetailScreen(caseId: caseId));
        expect(find.text('104/2026'), findsWidgets);
        expect(find.text('Hearing timeline'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Tasks'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Tasks'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Fees & payments'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.scrollUntilVisible(
          find.text('Total billed'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Total billed'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Filing bundle.pdf'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('PLEADING'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Notes'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('No notes recorded for this case.'), findsOneWidget);

        await pumpScreen(tester, const CaseDetailScreen(caseId: 99999));
        expect(find.text('Case unavailable'), findsOneWidget);
      },
    );
  });

  group('C12 privacy preference', () {
    testWidgets(
      'hideNotificationDetails toggle persists through SettingsService',
      (tester) async {
        final settings = SettingsService();
        await pumpScreen(
          tester,
          PrivacySecurityScreen(settingsService: settings),
        );
        expect(find.text('Privacy & security overview'), findsOneWidget);
        expect(find.text('Not implemented in this build'), findsNothing);
        final toggle = find.byKey(const ValueKey('hideNotificationDetails'));
        expect(tester.widget<Switch>(toggle).value, isTrue);

        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(toggle).value, isFalse);
        expect(
          find.textContaining('Notification previews may include'),
          findsOneWidget,
        );
        expect((await settings.load()).hideNotificationDetails, isFalse);

        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect((await settings.load()).hideNotificationDetails, isTrue);

        await tester.scrollUntilVisible(
          find.text('Encrypted database or document vault'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Secure app lock or biometric gate'), findsOneWidget);
        expect(find.text('Not implemented in this build'), findsOneWidget);
        expect(
          find.textContaining('No application-level SQLCipher encryption'),
          findsOneWidget,
        );
        expect(find.text('Not present'), findsWidgets);
      },
    );
  });

  group('C3 Ask VakilDesk local assistant', () {
    testWidgets(
      'handles help, fees and confirmed task creation against local SQLite',
      (tester) async {
        await JudicialWorkspace().createDemo();
        await pumpScreen(tester, const Scaffold(body: AskVakilDeskTab()));
        expect(find.text('Ask VakilDesk'), findsOneWidget);

        // Help response.
        await tester.enterText(
          find.byKey(const ValueKey('assistantCommand')),
          '/help',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('assistantSubmit')));
        await tester.pumpAndSettle();
        expect(find.text('Command help'), findsOneWidget);

        // Payment summary with no fee records.
        await tester.enterText(
          find.byKey(const ValueKey('assistantCommand')),
          '/payments',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('assistantSubmit')));
        await tester.pumpAndSettle();
        expect(find.text('Fee summary'), findsOneWidget);

        // Task proposal requires a separate confirmation before insertion.
        const command =
            '/task create due tomorrow case 104/2026 Prepare documents';
        await tester.enterText(
          find.byKey(const ValueKey('assistantCommand')),
          command,
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('assistantSubmit')));
        await tester.pumpAndSettle();
        expect(find.text('Review task'), findsOneWidget);
        expect(find.text('Prepare documents'), findsWidgets);
        final cases = await helper.getCases();
        final caseId =
            cases.singleWhere((c) => c['caseNumber'] == '104/2026')['id']
                as int;
        expect(await helper.getTasksByCase(caseId), isEmpty);

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('confirmTask')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('confirmTask')));
        await tester.pumpAndSettle();
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(0);
        await tester.pumpAndSettle();
        expect(find.text('Task created.'), findsOneWidget);
        final tasks = await helper.getTasksByCase(caseId);
        expect(tasks, hasLength(1));
        expect(tasks.single['title'], 'Prepare documents');
        expect(tasks.single['status'], 'Pending');
      },
    );

    testWidgets('cancel discards a pending task review without inserting', (
      tester,
    ) async {
      await JudicialWorkspace().createDemo();
      await pumpScreen(tester, const Scaffold(body: AskVakilDeskTab()));
      const command =
          '/task create due today case 205/2026 Call synthetic client';
      await tester.enterText(
        find.byKey(const ValueKey('assistantCommand')),
        command,
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('assistantSubmit')));
      await tester.pumpAndSettle();
      expect(find.text('Review task'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('cancelTask')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cancelTask')));
      await tester.pumpAndSettle();
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('Task cancelled.'), findsOneWidget);
      final cases = await helper.getCases();
      final caseId =
          cases.singleWhere((c) => c['caseNumber'] == '205/2026')['id'] as int;
      expect(await helper.getTasksByCase(caseId), isEmpty);
    });

    testWidgets('unconfirmed review expires and cannot be created afterwards', (
      tester,
    ) async {
      await JudicialWorkspace().createDemo();
      await pumpScreen(tester, const Scaffold(body: AskVakilDeskTab()));
      const command =
          '/task create due today case 104/2026 Expiring synthetic task';
      await tester.enterText(
        find.byKey(const ValueKey('assistantCommand')),
        command,
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('assistantSubmit')));
      await tester.pumpAndSettle();
      expect(find.text('Review task'), findsOneWidget);

      await tester.pump(const Duration(minutes: 2, seconds: 1));
      await tester.pumpAndSettle();
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      expect(
        find.text('Review expired. Submit the command again.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('confirmTask')), findsNothing);
      final cases = await helper.getCases();
      final caseId =
          cases.singleWhere((c) => c['caseNumber'] == '104/2026')['id'] as int;
      expect(await helper.getTasksByCase(caseId), isEmpty);
    });
  });

  group('C11 app shell navigation', () {
    testWidgets(
      'bottom navigation switches primary tabs and system back returns to Today',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(const VakilDeskApp());
        await tester.pumpAndSettle();

        // Contract banner and legacy workspace grid are present on Today.
        expect(
          find.text('EVALUATION BUILD - synthetic data only'),
          findsOneWidget,
        );
        expect(find.text('Your Workspace'), findsOneWidget);
        for (final label in [
          'My Cases',
          'Clients',
          'Hearings',
          'Documents',
          'Accounting',
          'Task Manager',
          'Diary Migration',
          'Analytics',
          'Voice Notes',
          'Voice Assistant',
          'Judicial search',
        ]) {
          expect(
            find.text(label),
            findsOneWidget,
            reason: 'legacy tile $label',
          );
        }
        final shortcut = find.byTooltip('Open Voice Assistant');
        expect(shortcut.hitTestable(), findsOneWidget);
        expect(shortcut, findsOneWidget);
        expect(find.byTooltip('Open Settings'), findsOneWidget);
        expect(find.byTooltip('Review hearings and deadlines'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('nav_Cases')));
        await tester.pumpAndSettle();
        expect(find.text('Case board'), findsOneWidget);
        expect(find.text('Your Workspace'), findsNothing);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Your Workspace'), findsOneWidget);
        expect(find.text('Case board'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('nav_Assistant')));
        await tester.pumpAndSettle();
        expect(find.text('Ask VakilDesk'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('nav_Calendar')));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(ChoiceChip, 'Day'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('nav_More')));
        await tester.pumpAndSettle();
        expect(find.text('Legal intelligence workspace'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Your Workspace'), findsOneWidget);
      },
    );

    testWidgets('app bar reminder sheet preserves legacy contract text', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(420, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const VakilDeskApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Review hearings and deadlines'));
      await tester.pumpAndSettle();
      expect(find.text('Local reminders'), findsOneWidget);
      expect(
        find.text(
          'Review dates in the app. Local notifications are scheduled only for enabled reminders with permission. Delivery can be delayed or missed.',
        ),
        findsOneWidget,
      );
      expect(find.text('Hearings'), findsWidgets);
      expect(find.text('Tasks and deadlines'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    });
  });
}
