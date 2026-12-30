import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vakildesk/main.dart';
import 'package:vakildesk/voice/voice_assistant_screen.dart';

void main() {
  const channel = MethodChannel('vakildesk/speech');
  final shortcut = find.byTooltip('Open Voice Assistant');
  final screen = find.byType(VoiceAssistantScreen);
  final calls = <String>[];

  Future<void> home(WidgetTester tester, {bool compact = false}) async {
    calls.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      return call.method == 'permission' ? 'denied' : null;
    });
    if (compact) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
    }
    await tester.pumpWidget(const VakilDeskApp());
    await tester.pumpAndSettle();
  }

  testWidgets('workspace tile opens voice without starting a capture', (
    tester,
  ) async {
    await home(tester);
    final tile = find.text('Voice Assistant');
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    expect(calls, isNot(contains('requestPermission')));
    expect(calls, isNot(contains('start')));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('app bar shortcut stays reachable on a small phone', (
    tester,
  ) async {
    await home(tester, compact: true);
    expect(shortcut.hitTestable(), findsOneWidget);
    expect(tester.getSize(shortcut).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(shortcut, findsOneWidget);
  });

  testWidgets('system back and reopening discard the previous draft', (
    tester,
  ) async {
    await home(tester);
    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('command'));
    await tester.ensureVisible(field);
    await tester.enterText(field, 'Synthetic draft');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    expect(find.text('Synthetic draft'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
  });

  testWidgets('rapid taps open only one speech owner', (tester) async {
    await home(tester);
    final position = tester.getCenter(shortcut);
    await tester.tapAt(position);
    await tester.tapAt(position);
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('large accessibility text wraps on narrow workspace tiles', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await home(tester, compact: true);
    final tile = find.text('Voice Assistant');
    await tester.scrollUntilVisible(tile, 240);
    await tester.pumpAndSettle();
    expect(tile.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
