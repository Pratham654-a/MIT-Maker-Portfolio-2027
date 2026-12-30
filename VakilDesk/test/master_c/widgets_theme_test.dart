import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vakildesk/master_c/theme/vd_theme.dart';
import 'package:vakildesk/master_c/widgets/vd_widgets.dart';

Future<void> pumpVd(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = false,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: VdTheme.light(),
      builder: (context, inner) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: inner!,
        );
      },
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pump();
}

void main() {
  group('C1 design system tokens and theme', () {
    test('approved lavender palette and spacing tokens', () {
      expect(VdColors.primary, const Color(0xFF6952CE));
      expect(VdColors.deep, const Color(0xFF49369D));
      expect(VdColors.secondary, const Color(0xFF9078EF));
      expect(VdColors.lavender, const Color(0xFFEFEBFF));
      expect(VdColors.background, const Color(0xFFF8F8FC));
      expect(VdColors.surface, const Color(0xFFFFFFFF));
      expect(VdColors.textPrimary, const Color(0xFF20203A));
      expect(VdColors.textSecondary, const Color(0xFF72728A));
      expect(VdColors.success, const Color(0xFF238B68));
      expect(VdColors.warning, const Color(0xFFC98220));
      expect(VdColors.error, const Color(0xFFC9475C));
      expect(VdColors.border, const Color(0xFFE9E7F2));
      expect(VdSpace.md, 16);
      expect(VdRadii.card, 20);
    });

    test('theme applies Material 3, white surfaces and 48dp targets', () {
      final theme = VdTheme.light();
      expect(theme.useMaterial3, isTrue);
      expect(theme.brightness, Brightness.light);
      expect(theme.colorScheme.primary, VdColors.primary);
      expect(theme.colorScheme.surface, VdColors.surface);
      expect(theme.colorScheme.onSurface, VdColors.textPrimary);
      expect(theme.scaffoldBackgroundColor, VdColors.background);
      expect(theme.cardTheme.color, VdColors.surface);
      final filled = theme.filledButtonTheme.style!;
      expect(filled.minimumSize!.resolve({})!.height, greaterThanOrEqualTo(48));
      expect(filled.minimumSize!.resolve({})!.width, greaterThanOrEqualTo(48));
      final outlined = theme.outlinedButtonTheme.style!;
      expect(outlined.minimumSize!.resolve({})!.height, 48);
      final iconButton = theme.iconButtonTheme.style!;
      expect(iconButton.minimumSize!.resolve({}), const Size.square(48));
      expect(theme.inputDecorationTheme.filled, isTrue);
    });

    testWidgets('reduced motion collapses VdMotion to zero', (tester) async {
      Duration? duration;
      await pumpVd(
        tester,
        Builder(
          builder: (context) {
            duration = VdMotion.of(context);
            return const SizedBox.shrink();
          },
        ),
        disableAnimations: true,
      );
      expect(duration, Duration.zero);
      await pumpVd(
        tester,
        Builder(
          builder: (context) {
            duration = VdMotion.of(context);
            return const SizedBox.shrink();
          },
        ),
      );
      expect(duration, const Duration(milliseconds: 200));
    });
  });

  group('C13 shared accessible widgets', () {
    testWidgets('section header stacks at 320px with 2x text and stays a row otherwise',
        (tester) async {
      var taps = 0;
      await pumpVd(
        tester,
        SizedBox(
          width: 320,
          child: VdSectionHeader(
            title: 'Practice at a glance',
            subtitle: 'Live counts from this on-device workspace',
            actionLabel: 'Refresh',
            onAction: () => taps++,
          ),
        ),
        size: const Size(360, 700),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      final narrowTitle = tester.getTopLeft(find.text('Practice at a glance'));
      final narrowAction = tester.getTopLeft(find.text('Refresh'));
      expect(narrowAction.dy, greaterThan(narrowTitle.dy + 10));
      expect(narrowAction.dx, lessThan(narrowTitle.dx + 40));
      await tester.tap(find.text('Refresh'));
      expect(taps, 1);

      await pumpVd(
        tester,
        SizedBox(
          width: 420,
          child: VdSectionHeader(
            title: 'Practice at a glance',
            subtitle: 'Live counts from this on-device workspace',
            actionLabel: 'Refresh',
            onAction: () => taps++,
          ),
        ),
        size: const Size(460, 700),
      );
      final wideTitle = tester.getTopLeft(find.text('Practice at a glance'));
      final wideAction = tester.getTopLeft(find.text('Refresh'));
      expect(wideAction.dx, greaterThan(wideTitle.dx + 100));
      expect(wideAction.dy, lessThan(wideTitle.dy + 80));
    });

    testWidgets('cards, badges and banners render their content', (tester) async {
      var tapped = 0;
      await pumpVd(
        tester,
        Column(
          children: [
            VdCard(
              onTap: () => tapped++,
              child: const Column(
                children: [
                  VdStatusBadge(label: 'Pending', tone: VdTone.warning),
                  VdValueRow(label: 'Outstanding', value: '₹600.00'),
                ],
              ),
            ),
            const VdInfoBanner(
              title: 'Hearing clash review',
              message: 'Potential same-day conflict.',
              tone: VdTone.warning,
            ),
            const VdActionTile(
              icon: Icons.people_outline,
              title: 'Client 360',
              subtitle: 'Matters, documents, tasks and balances',
            ),
          ],
        ),
      );
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Outstanding'), findsOneWidget);
      expect(find.text('₹600.00'), findsOneWidget);
      expect(find.text('Hearing clash review'), findsOneWidget);
      expect(find.text('Client 360'), findsOneWidget);
      await tester.tap(find.text('₹600.00'));
      expect(tapped, 1);
    });

    testWidgets('filter chips, search field and retry/empty states work', (tester) async {
      String? query;
      String? chosen;
      var retries = 0;
      await pumpVd(
        tester,
        Column(
          children: [
            VdSearchField(
              hintText: 'Search cases',
              onChanged: (value) => query = value,
            ),
            VdFilterChips(
              options: const ['All', 'Active', 'Pending'],
              selected: 'All',
              onSelected: (value) => chosen = value,
            ),
            const VdEmptyState(
              title: 'No matching cases',
              message: 'Try another case number.',
            ),
            VdErrorState(
              message: 'Could not read local records.',
              onRetry: () => retries++,
            ),
            const VdLoadingState(message: 'Reading local records…'),
          ],
        ),
      );
      await tester.enterText(find.byType(TextField), '104/2026');
      expect(query, '104/2026');
      await tester.tap(find.text('Pending'));
      expect(chosen, 'Pending');
      await tester.tap(find.text('Retry'));
      expect(retries, 1);
      expect(find.text('No matching cases'), findsOneWidget);
      expect(find.text('Reading local records…'), findsOneWidget);
    });

    testWidgets('stat cards expose value, caption and tap action', (tester) async {
      var taps = 0;
      await pumpVd(
        tester,
        VdStatCard(
          label: 'Active Cases',
          value: '3',
          caption: '5 total records',
          icon: Icons.folder_copy_rounded,
          onTap: () => taps++,
        ),
      );
      expect(find.text('Active Cases'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('5 total records'), findsOneWidget);
      await tester.tap(find.text('Active Cases'));
      expect(taps, 1);
    });

    testWidgets('charts render exact values, empty states and scale down', (tester) async {
      await pumpVd(
        tester,
        const Column(
          children: [
            VdBarChart(
              entries: [
                VdChartEntry('Jul 26', 0),
                VdChartEntry('Dec 26', 4),
              ],
              semanticsLabel: 'Hearing dates per month',
            ),
            VdDonutChart(
              entries: [
                VdChartEntry('Pending', 2),
                VdChartEntry('Active', 1),
              ],
              centerValue: '3',
              centerLabel: 'active',
            ),
            VdBarChart(entries: []),
            VdDonutChart(entries: []),
          ],
        ),
        size: const Size(320, 800),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('Dec 26'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('No chart data recorded yet.'), findsNWidgets(2));
    });

    testWidgets('Devanagari labels lay out at 320px with 2x text', (tester) async {
      await pumpVd(
        tester,
        const Column(
          children: [
            VdCard(
              child: VdValueRow(label: 'शेष शुल्क', value: '₹६००.००'),
            ),
            VdActionTile(
              icon: Icons.gavel_rounded,
              title: 'केस व्यवस्थापन',
              subtitle: 'न्यायालयीन तारखा आणि कामे',
            ),
            VdStatusBadge(label: 'लंबित', tone: VdTone.warning),
          ],
        ),
        size: const Size(320, 700),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('शेष शुल्क'), findsOneWidget);
      expect(find.text('केस व्यवस्थापन'), findsOneWidget);
      expect(find.text('लंबित'), findsOneWidget);
    });

    testWidgets('brand mark and court illustration are decorative and safe',
        (tester) async {
      await pumpVd(
        tester,
        const Row(
          children: [
            VdBrandMark(size: 36),
            VdCourtIllustration(width: 96, height: 82),
          ],
        ),
        size: const Size(320, 400),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(VdBrandMark), findsOneWidget);
      expect(find.byType(VdCourtIllustration), findsOneWidget);
    });
  });

  group('C13 confirmation dialog and sheet helpers', () {
    testWidgets('showVdConfirmation returns chosen result', (tester) async {
      bool? confirmed;
      await pumpVd(
        tester,
        Builder(
          builder: (context) => FilledButton(
            onPressed: () async {
              confirmed = await showVdConfirmation(
                context,
                title: 'Delete draft?',
                message: 'This action cannot be undone.',
                confirmLabel: 'Delete',
                cancelLabel: 'Keep',
              );
            },
            child: const Text('Open dialog'),
          ),
        ),
      );
      await tester.tap(find.text('Open dialog'));
      await tester.pumpAndSettle();
      expect(find.text('Delete draft?'), findsOneWidget);
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(confirmed, isFalse);

      await tester.tap(find.text('Open dialog'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
    });
  });
}
