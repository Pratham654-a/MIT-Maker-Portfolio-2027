import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vakildesk/app_config.dart';
import 'package:vakildesk/accounting_screen.dart';
import 'package:vakildesk/add_case_screen.dart';
import 'package:vakildesk/database_helper.dart';
import 'package:vakildesk/diary_migration/diary_migration_screen.dart';
import 'package:vakildesk/documents_screen.dart';
import 'package:vakildesk/ecourts/services/case_directory.dart';

import 'package:vakildesk/judicial_twin_service.dart';
import 'package:vakildesk/main.dart';
import 'package:vakildesk/master_c/labels.dart';
import 'package:vakildesk/master_c/widgets/vd_widgets.dart';
import 'package:vakildesk/ecourts/policies/workflow_lab.dart';
import 'package:vakildesk/judicial_search_screen.dart';
import 'package:vakildesk/master_c/data/workspace_snapshot.dart';
import 'package:vakildesk/master_c/screens/client360_screen.dart';
import 'package:vakildesk/master_c/screens/guided_demo_screen.dart';
import 'package:vakildesk/master_c/screens/insights_screen.dart';
import 'package:vakildesk/master_c/screens/privacy_security_screen.dart';
import 'package:vakildesk/settings_screen.dart';
import 'package:vakildesk/settings_service.dart';
import 'package:vakildesk/workflow_lab_screen.dart';

const render = bool.fromEnvironment('C2_PREVIEWS');
Future<void> loadPreviewFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? (throw StateError('Set FLUTTER_ROOT for previews'));
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final path in paths) {
      loader.addFont(
        File(path).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    }
    await loader.load();
  }

  final roboto = [
    for (final weight in ['regular', 'medium', 'bold', 'black'])
      '$dir/Roboto-$weight.ttf',
  ];
  await load('Roboto', roboto);
  await load('MaterialIcons', ['$dir/MaterialIcons-Regular.otf']);
  await load('Segoe UI Symbol', ["${Platform.environment['WINDIR']}/Fonts/seguisym.ttf"]);
  await load('Nirmala UI', ["${Platform.environment['WINDIR']}/Fonts/Nirmala.ttc"]);
}

void main() {
  final helper = DatabaseHelper.instance;
  late int id, clientId, feeId;
  late JudicialWorkspace workspace;
  Map<String, dynamic> payment(int amount, int day) => {
    'feeId': feeId,
    'amount': amount,
    'paymentDate': '2026-12-${day}T10:00:00',
    'paymentMethod': 'Cash',
  };
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    if (render) {
      await loadPreviewFonts();
      final metadata = File('build/master_c2_previews/viewports.csv');
      await metadata.parent.create(recursive: true);
      await metadata.writeAsString('file,width,height,textScale,dpr\n');
    }
  });
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('vakil_c1_');
    final prior = await databaseFactory.getDatabasesPath();
    await databaseFactory.setDatabasesPath(dir.path);
    AppConfig.overrideForTesting(AppConfig.evaluation);
    final db = await helper.database;
    addTearDown(() async {
      await db.close();
      await databaseFactory.setDatabasesPath(prior);
      AppConfig.resetForTesting();
      await dir.delete(recursive: true);
    });
    expect(File(db.path).parent.path, dir.path);
    expect(db.path, endsWith(AppConfig.evaluationDatabaseName));
    expect(await db.getVersion(), 14);
    workspace = JudicialWorkspace();
    await workspace.createDemo();
    final row = (await workspace.localCases()).singleWhere(
      (r) => r['caseNumber'] == '104/2026',
    );
    id = row['id'] as int;
    clientId = row['clientId'] as int;
    feeId = await helper.insertFee({
      'caseId': id,
      'amount': 5000000,
      'description': 'Agreed professional fees',
      'createdAt': '2026-12-01T10:00:00',
    });
    await helper.insertPayment(
      payment(2000000, 12),
      expectedOutstanding: 5000000,
    );
    await helper.insertPayment(
      payment(1000000, 18),
      expectedOutstanding: 3000000,
    );
    await helper.insertTask({
      'caseId': id,
      'title': 'Review filing bundle',
      'dueDate': '2026-12-27',
      'createdAt': '2026-12-20T10:00:00',
    });
    await helper.insertDocument({
      'caseId': id,
      'name': 'Filing bundle.pdf',
      'filePath': 'synthetic/missing.pdf',
      'category': 'Pleading',
      'addedAt': '2026-12-20T10:00:00',
    });
    await db.insert('diary_entries', {
      'caseId': id,
      'hearingDate': DateTime.now().toIso8601String().split('T').first,
      'sourceFingerprint': 'a' * 64,
      'entryIndex': 0,
      'createdAt': DateTime.now().toIso8601String(),
    });
    await workspace.link(id, demoA);
    await workspace.refresh(id);
  });
  test(
    '₹50,000 agreed, two payments, duplicate and invalid submissions',
    () async {
      await expectLater(
        helper.insertPayment(payment(1000000, 18)),
        throwsStateError,
      );
      await expectLater(
        helper.insertPayment(payment(-100, 20)),
        throwsArgumentError,
      );
      await expectLater(
        helper.insertPayment(payment(100, 20), expectedOutstanding: 3000000),
        throwsStateError,
      );
      expect((await helper.getPayments(feeId)).length, 2);
      final snapshot = await const WorkspaceDataService().load();
      expect(snapshot.balance.outstanding, 2000000);
      expect(formatIndianCurrency(123456789), '₹12,34,567.89');
      final client = await const MasterCDataService().loadClient360(clientId);
      expect(client!.balance.outstanding, 2000000);
      expect(client.paymentsByFee[feeId]!.length, 2);
      expect(snapshot.balance.received, 3000000);
    },
  );
  double scaleUsed = 1;
  Future<void> shell(WidgetTester t, double width, double scale) async {
    scaleUsed = scale;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 844);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      const RepaintBoundary(key: ValueKey('capture'), child: VakilDeskApp()),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    if (f.hitTestable().evaluate().isEmpty) {
      await t.ensureVisible(f);
    }
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> nav(WidgetTester t, String label) =>
      tap(t, find.byKey(ValueKey('nav_$label')));
  Future<void> snap(WidgetTester t, String name) async {
    expect(t.takeException(), isNull, reason: name);
    if (!render) return;
    final box = t.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('capture')),
    );
    await t.runAsync(() async {
      final image = await box.toImage();
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final out = File('build/master_c2_previews/$name.png');
        await out.parent.create(recursive: true);
        await out.writeAsBytes(png!.buffer.asUint8List());
        await File('build/master_c2_previews/viewports.csv').writeAsString(
          '$name.png,${image.width},${image.height},$scaleUsed,1\n',
          mode: FileMode.append,
        );
      } finally {
        image.dispose();
      }
    });
  }

  Future<void> back(WidgetTester t) async {
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  }

  testWidgets(
    'real shell, case tabs, source review, filters and practice routes',
    (t) async {
      await shell(t, 390, 1);
      await snap(t, '01_today');
      await nav(t, 'Cases');
      await snap(t, '02_cases');
      await tap(t, find.text('104/2026').first);
      await snap(t, '03_case_detail');
      for (final pair in [
        ('Hearings', 'Hearing timeline'),
        ('Documents', 'Filing bundle.pdf'),
        ('Fees', 'Total billed'),
        ('Tasks', 'Review filing bundle'),
      ]) {
        await tap(t, find.text(pair.$1));
        expect(find.text(pair.$2), findsOneWidget);
      }
      await tap(t, find.text('Overview'));
      await tap(t, find.text('Review & Approve'));
      expect(find.text('Approve'), findsOneWidget);
      await snap(t, '12_judicial_digital_twin');
      await tap(t, find.text('Approve'));
      await snap(t, '13_discrepancy_review');
      await back(t);
      await back(t);
      expect((await workspace.load(id)).history, isEmpty);
      expect(
        (await workspace.load(id)).state.local['hearingDate'],
        '28/12/2026',
      );
      await back(t);
      await nav(t, 'Calendar');
      final now = DateTime.now();
      final delta = (2026 - now.year) * 12 + 12 - now.month;
      if (render || delta.abs() < 3) {
        for (var i = 0; i < delta.abs(); i++) {
          await tap(
            t,
            find.byTooltip(delta > 0 ? 'Next period' : 'Previous period'),
          );
        }
        await tap(t, find.byKey(const ValueKey('day_2026_12_28')));
        expect(find.text('104/2026'), findsOneWidget);
      }
      await snap(t, '04_calendar_month');
      await tap(t, find.text('Week'));
      await snap(t, '05_calendar_week');
      await tap(t, find.text('Day'));
      expect(find.text('Time not specified'), findsWidgets);
      await snap(t, '06_calendar_day');
      await tap(t, find.byTooltip('Filter hearings'));
      await tap(
        t,
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Diary only'),
      );
      expect(find.byType(InputChip), findsOneWidget);
      expect(find.text('104/2026'), findsNothing);
      await tap(t, find.byTooltip('Add hearing'));
      expect(find.text('Add a new case'), findsOneWidget);
      await back(t);
      await nav(t, 'Assistant');
      await snap(t, '07_assistant');
      await nav(t, 'Calendar');
      expect(find.byType(InputChip), findsOneWidget);
      await nav(t, 'More');
      await snap(t, '16_more');
      for (final entry in <String, Widget>{
        '08_client_360': Client360DetailScreen(clientId: clientId),
        '09_accounting': const AccountingScreen(),
        '10_document_vault': const DocumentsScreen(),
        '11_diary_migration': const DiaryMigrationScreen(),
        '14_simulation_laboratory': const WorkflowLabScreen(),
        '15_practice_insights': const InsightsScreen(),
        '17_settings': const SettingsScreen(),
        '18_privacy_security': const PrivacySecurityScreen(),
        '19_guided_demo': const GuidedDemoScreen(),
        '20_add_case': const AddCaseScreen(),
      }.entries) {
        final navigator = t.state<NavigatorState>(find.byType(Navigator).first);
        navigator.push(MaterialPageRoute<void>(builder: (_) => entry.value));
        await t.pumpAndSettle();
        await snap(t, entry.key);
        if (entry.value is AccountingScreen) {
          await tap(t, find.byTooltip('Payment History'));
          expect(find.text('₹20,000.00'), findsOneWidget);
          expect(find.text('₹10,000.00'), findsOneWidget);
          await snap(t, '25_payment_history');
          await back(t);
        }
        await back(t);
      }
    },
  );
  testWidgets('editing or leaving Ask revokes a task review', (t) async {
    await shell(t, 390, 1);
    await nav(t, 'Assistant');
    final field = find.byKey(const ValueKey('assistantCommand'));
    for (final background in [false, true]) {
      await t.enterText(
        field,
        '/task create due tomorrow case 104/2026 File motion',
      );
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('assistantSubmit')));
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('confirmTask')),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('confirmTask')), findsOneWidget);
      if (!background) {
        await t.pumpAndSettle();
        await snap(t, '23_assistant_confirmation');
      }
      if (background) {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          t.binding.handleAppLifecycleStateChanged(state);
        }
      } else {
        // The editor may have been disposed by the lazy list after scrolling
        // to the confirmation. Scroll back and verify the draft before editing.
        await t.scrollUntilVisible(
          field,
          -180,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        expect(
          t.widget<TextField>(field).controller!.text,
          '/task create due tomorrow case 104/2026 File motion',
        );
        await t.enterText(field, '/help');
        expect(t.widget<TextField>(field).controller!.text, '/help');
      }
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('confirmTask')), findsNothing);
      expect((await helper.getTasksByCase(id)).length, 1);
      if (background) {
        // The default host font can place the editor outside the lazy list's cache.
        t
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(0);
        await t.pumpAndSettle();
        expect(t.widget<TextField>(field).controller!.text, isEmpty);
      }
    }
  });
  for (final language in ['hi', 'mr']) {
    testWidgets('display language $language keeps voice independent', (
      t,
    ) async {
      await SettingsService.instance.save(
        AppSettings(displayLanguage: language),
      );
      await shell(t, 390, 1);
      expect(find.text(language == 'hi' ? 'मामले' : 'प्रकरणे'), findsWidgets);
      expect(
        (await SettingsService.instance.load()).preferredVoiceLanguage,
        'en-IN',
      );
      expect(
        find.text(language == 'hi' ? 'सभी देखें' : 'सर्व पाहा'),
        findsOneWidget,
      );
      expect(find.textContaining('collected'), findsNothing);
      expect(find.text("Today's Hearings"), findsNothing);
      await snap(t, 'today_$language');
      await nav(t, 'Calendar');
      expect(
        find.text(language == 'hi' ? 'सुनवाई कैलेंडर' : 'सुनावणी दिनदर्शिका'),
        findsOneWidget,
      );
    });
  }
  testWidgets(
    'vault filters by client and reports unavailable files privately',
    (t) async {
      await shell(t, 390, 1);
      await tap(t, find.text('Documents'));
      await t.enterText(find.byType(TextField), 'Aarav');
      await t.pumpAndSettle();
      await tap(t, find.text('Filing bundle.pdf'));
      expect(find.textContaining('File unavailable'), findsOneWidget);
      expect(find.textContaining('missing.pdf'), findsNothing);
      await snap(t, '26_missing_document');
      await tap(t, find.text('Close'));
      await tap(t, find.byTooltip('Delete Document'));
      await tap(t, find.text('Cancel'));
      expect((await helper.getDocuments()).length, 1);
      await t.enterText(find.byType(TextField), 'Meera');
      await t.pumpAndSettle();
      expect(find.text('No matching documents found'), findsOneWidget);
    },
  );
  for (final dims in [(320.0, 2.0), (360.0, 1.0), (420.0, 1.3), (768.0, 2.0)]) {
    testWidgets('accessible shell ${dims.$1} at ${dims.$2}', (t) async {
      await shell(t, dims.$1, dims.$2);
      for (final tab in ['Today', 'Cases', 'Calendar', 'Assistant', 'More']) {
        final f = find.byKey(ValueKey('nav_$tab'));
        expect(t.getSize(f).shortestSide, greaterThanOrEqualTo(48));
        await nav(t, tab);
        expect(t.takeException(), isNull, reason: tab);
        if (tab == 'Today' || tab == 'Calendar') {
          await snap(t, '${tab}_${dims.$1.toInt()}_${dims.$2}x');
        }
      }
      await back(t);
      expect(find.text('Your Workspace'), findsOneWidget);
    });
  }

  for (final width in [320.0, 390.0, 420.0, 768.0]) {
    testWidgets('normal dashboard keeps court and adjacent metrics at $width', (
      t,
    ) async {
      await shell(t, width, 1);
      final art = find.byType(VdCourtIllustration).first;
      expect(art, findsOneWidget);
      final heroStack = find
          .ancestor(of: art, matching: find.byType(Stack))
          .first;
      expect(
        t.getTopLeft(art).dy,
        greaterThanOrEqualTo(t.getTopLeft(heroStack).dy),
      );
      final cards = find.byType(VdStatCard);
      expect(t.getTopLeft(cards.at(0)).dy, t.getTopLeft(cards.at(1)).dy);
      expect(
        t.getTopLeft(cards.at(0)).dx,
        lessThan(t.getTopLeft(cards.at(1)).dx),
      );
      await snap(t, 'Today_${width.toInt()}_1.0x');
      await nav(t, 'Calendar');
      await snap(t, 'Calendar_${width.toInt()}_1.0x');
      await tap(t, find.text('Day'));
      expect(find.text('Time not specified'), findsWidgets);
    });
  }
  testWidgets(
    'enlarged case and keyboard review require a reason, cancel safely',
    (t) async {
      await shell(t, 320, 2);
      final cards = find.byType(VdStatCard);
      expect(
        t.getTopLeft(cards.at(0)).dy,
        lessThan(t.getTopLeft(cards.at(1)).dy),
      );
      await nav(t, 'Cases');
      await t.scrollUntilVisible(
        find.text('104/2026'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(t, find.text('104/2026'));
      await snap(t, 'Case_320_2.0x');
      await t.scrollUntilVisible(
        find.text('Review & Approve'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(t, find.text('Review & Approve'));
      await snap(t, 'Twin_320_2.0x');
      await tap(t, find.text('Approve'));
      await snap(t, 'Review_320_2.0x');
      await t.ensureVisible(find.text('Record decision'));
      await t.pumpAndSettle();
      final label = find.text('Decision reason');
      expect(label, findsOneWidget);
      expect(
        t.getBottomLeft(label).dy,
        lessThanOrEqualTo(t.getTopLeft(find.byType(TextFormField)).dy),
      );
      expect(t.renderObject<RenderParagraph>(label).didExceedMaxLines, isFalse);
      await snap(t, 'Review_actions_320_2.0x');
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      await tap(t, find.text('Record decision'));
      expect(find.text('Give a reason'), findsOneWidget);
      await tap(t, find.text('Cancel'));
      final review = await workspace.load(id);
      expect(review.history, isEmpty);
      expect(review.state.local['hearingDate'], '28/12/2026');
    },
  );

  Future<void> showPage(WidgetTester t, Widget page) async {
    await shell(t, 390, 1);
    t
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    await t.pumpAndSettle();
  }

  testWidgets(
    'technical details and deferred history leave local hearing unchanged',
    (t) async {
      await showPage(t, JudicialReviewScreen(caseId: id, workspace: workspace));
      final before = await workspace.load(id);
      expect(find.textContaining(' IST'), findsWidgets);
      expect(find.textContaining(before.state.lastRetrieved!), findsNothing);
      await tap(t, find.text('Technical details'));
      await t.ensureVisible(find.text('Source snapshots'));
      await t.pumpAndSettle();
      expect(find.textContaining(before.state.lastRetrieved!), findsWidgets);
      await snap(t, '24_discrepancy_details');
      await tap(t, find.text('Technical details'));
      await tap(t, find.text('Defer'));
      await t.enterText(
        find.byType(TextFormField),
        'Check the cause list before rescheduling.',
      );
      await tap(t, find.text('Record decision'));
      final after = await workspace.load(id);
      expect(after.history.single['decisionStatus'], 'Deferred');
      expect(after.state.local['hearingDate'], '28/12/2026');
      await t.ensureVisible(find.text('Decision history'));
      await t.pumpAndSettle();
      await snap(t, '22_twin_decision_history');
    },
  );
  testWidgets(
    'source timestamps convert instants to IST and preserve civil dates',
    (t) async {
      await shell(t, 390, 1);
      final context = t.element(find.byType(VdStatCard).first);
      expect(
        PracticeLabels.timestamp(context, '2026-12-24T12:06:00Z'),
        '24 Dec 2026 · 5:36 PM IST',
      );
      expect(
        PracticeLabels.timestamp(context, '2026-12-24T23:45:00+02:00'),
        '25 Dec 2026 · 3:15 AM IST',
      );
      expect(PracticeLabels.timestamp(context, '2026-12-28'), '28 Dec 2026');
      expect(
        PracticeLabels.timestamp(context, '2026-12-28T00:01:00'),
        '28 Dec 2026 · 12:01 AM',
      );
    },
  );
  test('all presets compare distinct valid budgets reproducibly', () {
    for (final p in LabScenario.values) {
      final w = p.workload;
      expect(w.credits, isNot(p.otherCredits));
      expect(
        w.compare().map((r) => r.metrics),
        w.compare().map((r) => r.metrics),
      );
      expect(w.compare().map((r) => r.strategy), Strategy.values);
    }
  });
  testWidgets('computed results track scenario, zero budget and seed changes', (
    t,
  ) async {
    await showPage(t, const WorkflowLabScreen());
    await tap(t, find.text('Compare policies'));
    await t.ensureVisible(find.text('Failure-aware adaptive'));
    await Scrollable.ensureVisible(
      t.element(find.text('Results')),
      alignment: 0,
    );
    await t.pumpAndSettle();
    await snap(t, '21_simulation_results');
    await Scrollable.ensureVisible(
      t.element(find.text('Adaptive')),
      alignment: 0,
    );
    await t.pumpAndSettle();
    await snap(t, '27_adaptive_results');
    final m = const Workload().compare().first.metrics;
    expect(
      find.textContaining(
        "${m['requests']! - m['failures']!} successful · ${m['failures']} failed · ${m['requests']}/168 credits",
      ),
      findsWidgets,
    );
    await tap(t, find.text('Restricted budget'));
    expect(find.text('Results'), findsNothing);
    await tap(t, find.text('Compare policies'));
    expect(find.textContaining('0/0 credits'), findsNWidgets(4));
    expect(find.textContaining('NaN'), findsNothing);
    await tap(t, find.text('Advanced parameters'));
    await tap(t, find.byKey(const ValueKey('Seed')));
    await tap(t, find.text('2026').last);
    expect(find.text('Results'), findsNothing);
    expect(find.textContaining('Seed 2026'), findsOneWidget);
  });
}
