import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vakildesk/voice/voice_assistant_screen.dart';
import 'package:vakildesk/voice/voice_results.dart';

void main() {
  const channel = MethodChannel('vakildesk/speech');
  final calls = <MethodCall>[];
  Finder key(String name) => find.byKey(ValueKey(name));
  final field = key('command');
  String text(WidgetTester tester) =>
      tester.widget<TextField>(field).controller!.text;
  Future<void> open(
    WidgetTester tester, {
    String permission = 'granted',
    String request = 'granted',
    String model = 'available',
    bool compact = false,
  }) async {
    calls.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    if (compact) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      return switch (call.method) {
        'permission' => permission,
        'requestPermission' => request,
        'availability' => model,
        _ => null,
      };
    });
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [voiceRouteObserver],
        home: const VoiceAssistantScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    await open(tester);
    await tap(tester, key('mic'));
    expect(find.text('Listening…'), findsOneWidget);
  }

  Future<void> event(
    WidgetTester tester,
    String type, [
    String value = '/help',
  ]) async {
    final id = calls.lastWhere((c) => c.method == 'start').arguments['id'];
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('event', {
          'id': id,
          'type': type,
          'text': value,
          'code': value,
        }),
      ),
      null,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the initial probe never prompts or starts capture', (
    tester,
  ) async {
    await open(tester);
    expect(calls.map((c) => c.method), ['permission', 'availability']);
    expect(find.text('On-device recognition ready'), findsOneWidget);
  });
  testWidgets(
    'permission explanation precedes prompt and grant needs another tap',
    (tester) async {
      await open(tester, permission: 'denied');
      expect(find.textContaining('saves no audio'), findsOneWidget);
      expect(calls.single.method, 'permission');
      await tap(tester, key('mic'));
      expect(calls.map((c) => c.method), [
        'permission',
        'requestPermission',
        'availability',
      ]);
      expect(find.text('Start listening'), findsOneWidget);
    },
  );
  for (final response in ['denied', 'blocked', 'unavailable']) {
    testWidgets('permission $response preserves typed help', (tester) async {
      await open(tester, permission: 'denied', request: response);
      await tap(tester, key('mic'));
      expect(
        find.textContaining(switch (response) {
          'blocked' => 'Android app settings',
          'denied' => 'Microphone access',
          _ => 'unavailable',
        }),
        findsOneWidget,
      );
      await tester.enterText(field, '/help');
      await tester.pump();
      await tap(tester, key('submit'));
      expect(find.text('Command help'), findsOneWidget);
      expect(calls.map((c) => c.method), isNot(contains('start')));
    });
  }
  for (final tag in ['mr-IN', 'hi-IN', 'en-IN']) {
    testWidgets('selected $tag controls probe and explicit capture', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, key(tag));
      expect(calls.last.arguments['language'], tag);
      await tap(tester, key('mic'));
      expect(calls.last.method, 'start');
      expect(calls.last.arguments['language'], tag);
      await tap(tester, key('cancelSpeech'));
      expect(calls.last.method, 'cancel');
    });
  }
  for (final example in {
    'mr-IN': 'उद्याची सुनावणी',
    'hi-IN': 'आज की सुनवाई',
    'en-IN': 'Payment summary',
  }.entries) {
    testWidgets('example for ${example.key} only populates the editor', (
      tester,
    ) async {
      await open(tester, model: 'modelMissing');
      await tap(tester, key(example.key));
      expect(find.textContaining('No installed'), findsOneWidget);
      await tap(tester, find.text(example.value));
      expect(text(tester), example.value);
      expect(find.byType(VoiceResults), findsNothing);
      expect(calls.map((c) => c.method), isNot(contains('start')));
    });
  }
  testWidgets('unavailable provider can only be rechecked', (tester) async {
    await open(tester, model: 'unavailable');
    await tap(tester, key('mic'));
    expect(calls.map((c) => c.method), [
      'permission',
      'availability',
      'permission',
      'availability',
    ]);
  });
  testWidgets('partial text cannot enter the editor or enable submission', (
    tester,
  ) async {
    await start(tester);
    await event(tester, 'partial');
    expect(key('partial'), findsOneWidget);
    expect(text(tester), isEmpty);
    expect(tester.widget<FilledButton>(key('submit')).onPressed, isNull);
    await tap(tester, key('cancelSpeech'));
    await event(tester, 'final');
    expect(key('partial'), findsNothing);
    expect(text(tester), isEmpty);
  });
  testWidgets('stop requires a final and a user submission', (tester) async {
    await start(tester);
    await tap(tester, key('mic'));
    expect(calls.last.method, 'stop');
    expect(find.text('Finishing transcription…'), findsOneWidget);
    await event(tester, 'final');
    expect(find.text('Review transcription'), findsOneWidget);
    expect(find.byType(VoiceResults), findsNothing);
    await tap(tester, key('submit'));
    expect(find.text('Command help'), findsOneWidget);
  });
  testWidgets('edited final overrides speech and duplicate callbacks', (
    tester,
  ) async {
    await start(tester);
    await event(tester, 'final', 'delete case');
    await tester.enterText(field, '/help');
    await event(tester, 'final', 'yes');
    expect(text(tester), '/help');
    await tap(tester, key('submit'));
    expect(find.text('Command help'), findsOneWidget);
  });
  testWidgets('spoken confirmation is not a task authorization', (
    tester,
  ) async {
    await start(tester);
    await event(tester, 'final', 'yes');
    expect(find.byType(VoiceResults), findsNothing);
    await tap(tester, key('submit'));
    expect(key('confirmTask'), findsNothing);
    expect(find.text('Command unavailable'), findsOneWidget);
  });
  testWidgets('discard clears the final transcript and editor', (tester) async {
    await start(tester);
    await event(tester, 'final');
    await tap(tester, find.text('Discard changes'));
    expect(text(tester), isEmpty);
    expect(find.text('Review transcription'), findsNothing);
  });
  testWidgets('typing while listening cancels speech and ignores late final', (
    tester,
  ) async {
    await start(tester);
    await tester.enterText(field, '/help');
    await event(tester, 'final', 'late');
    expect(text(tester), '/help');
    expect(calls.last.method, 'cancel');
  });
  testWidgets('language change cancels microphone and clears partial', (
    tester,
  ) async {
    await start(tester);
    await event(tester, 'partial');
    await tap(tester, key('hi-IN'));
    expect(key('partial'), findsNothing);
    expect(calls.map((c) => c.method), contains('cancel'));
    expect(calls.last.arguments['language'], 'hi-IN');
  });
  for (final error in {
    'timeout': 'timed out',
    'modelMissing': 'No installed',
    'noMatch': 'No speech',
    'interrupted': 'interrupted',
    'busy': 'busy',
    'error': 'Recognition failed',
  }.entries) {
    testWidgets(
      'recognizer ${error.key} clears live speech and explains recovery',
      (tester) async {
        await start(tester);
        await event(tester, 'partial');
        await event(tester, 'error', error.key);
        expect(key('partial'), findsNothing);
        expect(find.textContaining(error.value), findsOneWidget);
        expect(tester.widget<TextField>(field).enabled, isTrue);
      },
    );
  }
  testWidgets('background clears final text and resume does not listen', (
    tester,
  ) async {
    await start(tester);
    await event(tester, 'final');
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(text(tester), isEmpty);
    expect(calls.where((c) => c.method == 'start'), hasLength(1));
  });
  testWidgets('covering the assistant route stops capture immediately', (
    tester,
  ) async {
    await start(tester);
    await event(tester, 'partial');
    final nav = Navigator.of(tester.element(field));
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'cancel');
    nav.pop();
    await tester.pumpAndSettle();
    expect(key('partial'), findsNothing);
    expect(calls.where((c) => c.method == 'start'), hasLength(1));
  });
  testWidgets('large text on 320px screen supports capture and lengthy edits', (
    tester,
  ) async {
    await open(tester, compact: true);
    await tap(tester, key('mic'));
    await event(tester, 'partial', 'synthetic words ' * 22);
    await event(tester, 'final', 'synthetic words ' * 22);
    await tester.enterText(field, '/help');
    await tester.pump();
    await tap(tester, key('submit'));
    expect(find.text('Command help'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('microphone exposes a named action with a large touch target', (
    tester,
  ) async {
    await open(tester);
    final action = find.bySemanticsLabel('Start listening');
    expect(action, findsOneWidget);
    expect(
      tester.getSemantics(action),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(tester.getSize(key('mic')).shortestSide, greaterThanOrEqualTo(48));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });
}
