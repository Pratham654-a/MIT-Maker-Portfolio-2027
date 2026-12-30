import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/speech_recognition_service.dart';
import 'package:vakildesk/voice/vakildesk_voice_service.dart';

import '../diary_migration/test_database.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const channel = MethodChannel('vakildesk/speech');
  const en = SpeechLanguage.english;
  late AndroidSpeechService service;
  final calls = <MethodCall>[];
  final reviewed = <String>[];
  final answers = <String, Object?>{};
  int session() =>
      (calls.lastWhere((c) => c.method == 'start').arguments as Map)['id']
          as int;
  Future<void> event(
    String type, {
    Object? text = 'fixture',
    String? code,
    int? id,
  }) async {
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('event', {
          'id': id ?? session(),
          'type': type,
          'text': text,
          'code': code,
        }),
      ),
      null,
    );
  }

  AndroidSpeechService create() =>
      AndroidSpeechService.forTesting((text) async {
        reviewed.add(text);
        return const CommandHelp();
      }, () {});
  setUp(() {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    calls.clear();
    reviewed.clear();
    answers.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final reply = answers[call.method];
      if (reply is Exception) throw reply;
      return reply;
    });
    service = create();
  });
  tearDown(() {
    service.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  for (final entry in {
    SpeechLanguage.marathi: ('mr-IN', 'आजच्या सुनावण्या'),
    SpeechLanguage.hindi: ('hi-IN', 'आज की सुनवाई'),
    en: ('en-IN', 'today hearings'),
  }.entries) {
    test(
      'explicit ${entry.value.$1} passed independently to probe and start',
      () async {
        answers['availability'] = 'available';
        expect(await service.availability(entry.key), SpeechStatus.available);
        expect(calls.single.method, 'availability');
        await service.start(entry.key);
        expect(calls.last.method, 'start');
        expect(
          calls.map((c) => c.arguments['language']),
          everyElement(entry.value.$1),
        );
        expect(calls.first.arguments['id'], isNot(session()));
      },
    );
    test(
      '${entry.value.$1} final requires distinct review before submission',
      () async {
        await service.start(entry.key);
        await event('partial', text: entry.value.$2);
        expect(service.partial, entry.value.$2);
        expect(service.transcript, isNull);
        await event('final', text: entry.value.$2);
        expect(service.partial, isEmpty);
        expect(service.status, SpeechStatus.awaitingReview);
        expect(reviewed, isEmpty);
        final draft = service.transcript!;
        expect(draft.language, entry.key);
        expect(draft.toString(), isNot(contains(entry.value.$2)));
        expect(await service.submitReviewed(draft), isA<CommandHelp>());
        expect(await service.submitReviewed(draft), isNull);
        expect(reviewed, [entry.value.$2]);
      },
    );
  }
  for (final permission in MicrophonePermission.values) {
    test(
      'explicit permission response ${permission.name} never starts capture',
      () async {
        answers['requestPermission'] = permission.name;
        expect(await service.permission(request: true), permission);
        expect(calls.single.method, 'requestPermission');
      },
    );
  }
  test('permission check does not prompt', () async {
    answers['permission'] = 'denied';
    expect(await service.permission(), MicrophonePermission.denied);
    expect(calls.single.method, 'permission');
  });
  test('permission dialog prevents duplicate prompts and starts', () async {
    final reply = Completer<String>();
    answers['requestPermission'] = reply.future;
    final pending = service.permission(request: true);
    await service.start(en);
    expect(
      await service.permission(request: true),
      MicrophonePermission.unavailable,
    );
    reply.complete('granted');
    expect(await pending, MicrophonePermission.granted);
    expect(calls, hasLength(1));
  });
  for (final status in [
    SpeechStatus.unavailable,
    SpeechStatus.modelMissing,
    SpeechStatus.permissionDenied,
    SpeechStatus.busy,
    SpeechStatus.error,
  ]) {
    test('probe ${status.name} leaves typed fallback usable', () async {
      answers['availability'] = status.name;
      expect(await service.availability(en), status);
      await service.submitTyped('/help');
      expect(reviewed, ['/help']);
      expect(calls.single.method, 'availability');
    });
  }
  test('unknown capability fails closed', () async {
    answers['availability'] = 'onlineOnly';
    expect(await service.availability(en), SpeechStatus.error);
  });
  test('missing platform plugin permits typed commands', () async {
    messenger.setMockMethodCallHandler(channel, null);
    await service.start(en);
    expect(service.status, SpeechStatus.unavailable);
    await service.submitTyped('/tasks');
    expect(reviewed, ['/tasks']);
  });
  test('positive probe cannot bypass newly denied permission', () async {
    answers['availability'] = 'available';
    answers['start'] = PlatformException(
      code: 'permissionDenied',
      message: 'sensitive fixture',
    );
    await service.availability(en);
    await service.start(en);
    expect(service.status, SpeechStatus.permissionDenied);
    await event('final');
    expect(service.transcript, isNull);
  });
  for (final error in [
    SpeechStatus.modelMissing,
    SpeechStatus.permissionDenied,
    SpeechStatus.interrupted,
    SpeechStatus.noMatch,
    SpeechStatus.timeout,
    SpeechStatus.busy,
    SpeechStatus.unavailable,
    SpeechStatus.error,
  ]) {
    test(
      'terminal ${error.name} clears partial and rejects late final',
      () async {
        await service.start(en);
        await event('partial', text: 'add task');
        await event('error', code: error.name);
        await event('final');
        expect(service.status, error);
        expect(service.partial, isEmpty);
        expect(service.transcript, isNull);
        expect(reviewed, isEmpty);
      },
    );
  }
  for (final state in AppLifecycleState.values.where(
    (s) => s != AppLifecycleState.resumed,
  )) {
    test('${state.name} revokes capture without restart', () async {
      await service.start(en);
      await event('partial');
      binding.handleAppLifecycleStateChanged(state);
      await service.start(en);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await event('final');
      expect(service.status, SpeechStatus.interrupted);
      expect(service.partial, isEmpty);
      expect(calls.map((c) => c.method), ['start', 'cancel']);
    });
  }
  test('backgrounding discards an unsubmitted final', () async {
    await service.start(en);
    await event('final');
    final draft = service.transcript!;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(await service.submitReviewed(draft), isNull);
  });
  test(
    'duplicate start and concurrent probe cannot replace a capture',
    () async {
      await service.start(en);
      await service.start(SpeechLanguage.hindi);
      expect(await service.availability(en), SpeechStatus.busy);
      expect(calls, hasLength(1));
    },
  );
  test(
    'stop drains one final and ignores further partial and terminal events',
    () async {
      await service.start(en);
      await service.stop();
      await service.stop();
      await event('partial');
      expect(service.partial, isEmpty);
      await event('final', text: 'first');
      await event('final', text: 'second');
      await event('error');
      expect(service.transcript!.text, 'first');
      expect(calls.map((c) => c.method), ['start', 'stop', 'cancel']);
    },
  );
  test(
    'cancel before start acknowledgment cannot resurrect listening',
    () async {
      final pending = Completer<void>();
      answers['start'] = pending.future;
      final starting = service.start(en);
      service.cancel();
      pending.complete();
      await starting;
      await event('final');
      expect(service.status, SpeechStatus.idle);
    },
  );
  test('old callbacks cannot replace current partial', () async {
    await service.start(en);
    final old = session();
    service.cancel();
    await service.start(en);
    await event('partial', text: 'new');
    await event('final', id: old);
    expect(service.partial, 'new');
    expect(service.transcript, isNull);
  });
  test('identical text from another session cannot authorize review', () async {
    await service.start(en);
    await event('final');
    final old = service.transcript!;
    service.cancel();
    await service.start(en);
    await event('final');
    expect(await service.submitReviewed(old), isNull);
    expect(reviewed, isEmpty);
  });
  test('typed submission supersedes live speech', () async {
    await service.start(en);
    await event('partial');
    await service.submitTyped('/tasks');
    await event('final');
    expect(service.transcript, isNull);
    expect(reviewed, ['/tasks']);
    expect(calls.last.method, 'cancel');
  });
  test('disposal cancels native work and isolates a new owner', () async {
    await service.start(en);
    final old = session();
    expect(create, throwsStateError);
    service.dispose();
    expect(calls.last.method, 'cancel');
    service = create();
    await service.start(en);
    await event('final', id: old);
    expect(service.transcript, isNull);
  });
  test('empty final never promotes partial', () async {
    await service.start(en);
    await event('partial');
    await event('final', text: '  ');
    expect(service.status, SpeechStatus.noMatch);
    expect(service.transcript, isNull);
  });
  test('oversized final rejected without truncation', () async {
    await service.start(en);
    await event('final', text: 'x' * 1025);
    expect(service.status, SpeechStatus.error);
    expect(service.transcript, isNull);
  });
  test('malformed final cannot produce a draft', () async {
    await service.start(en);
    await event('final', text: 123);
    expect(service.status, SpeechStatus.error);
  });
  test('final before native start acknowledgment is rejected', () async {
    final reply = Completer<void>();
    answers['start'] = reply.future;
    final started = service.start(en);
    await event('final');
    reply.complete();
    await started;
    expect(service.status, SpeechStatus.error);
    expect(service.transcript, isNull);
    expect(reviewed, isEmpty);
  });
  test(
    'duplicate partial events do not trigger another notification',
    () async {
      await service.start(en);
      var notifications = 0;
      service.addListener(() => notifications++);
      await event('partial');
      await event('partial');
      expect(notifications, 1);
      expect(reviewed, isEmpty);
    },
  );
  test('an interrupted async review cannot publish stale results', () async {
    service.dispose();
    final result = Completer<VoiceResult>();
    service = AndroidSpeechService.forTesting((_) => result.future, () {});
    await service.start(en);
    await event('final');
    final review = service.submitReviewed(service.transcript!);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    result.complete(const CommandHelp());
    expect(await review, isNull);
  });
  testWidgets('a late support reply cannot reverse a probe timeout', (
    tester,
  ) async {
    final reply = Completer<String>();
    answers['availability'] = reply.future;
    final probe = service.availability(en);
    await tester.pump(const Duration(seconds: 9));
    expect(await probe, SpeechStatus.timeout);
    reply.complete('available');
    await tester.pump();
    expect(service.status, SpeechStatus.timeout);
    expect(calls.map((c) => c.method), ['availability', 'cancel']);
  });
  testWidgets('capture watchdog cancels without receiving events', (
    tester,
  ) async {
    await service.start(en);
    await tester.pump(const Duration(seconds: 31));
    expect(service.status, SpeechStatus.timeout);
    expect(calls.last.method, 'cancel');
  });
  testWidgets('stop deadline never promotes last partial', (tester) async {
    await service.start(en);
    await event('partial');
    await service.stop();
    await tester.pump(const Duration(seconds: 6));
    expect(service.status, SpeechStatus.timeout);
    expect(service.transcript, isNull);
  });
  test(
    'V13 speech review remains inert until separate task confirmation',
    () async {
      initializeDiaryTestDatabase();
      final root = await Directory.systemTemp.createTemp('synthetic_speech_');
      final db = await openSyntheticDatabase(root);
      addTearDown(() async {
        await db.close();
        await root.delete(recursive: true);
      });
      await db.insert('cases', {
        'caseNumber': '17/2024',
        'courtName': 'Fixture',
        'clientName': 'Synthetic',
      });
      final commands = VakilDeskVoiceService(db);
      service.dispose();
      service = AndroidSpeechService(commands);
      final before = await snapshotDatabase(db);
      await service.start(en);
      const text = 'add task review file case 17/2024';
      await event('partial', text: text);
      await event('final', text: text);
      final review =
          await service.submitReviewed(service.transcript!) as TaskReview;
      expect(await snapshotDatabase(db), before);
      Future<TaskDecision> confirm() =>
          commands.confirm(review, token: review.challenge.token, reply: 'yes');
      expect(await confirm(), TaskDecision.created);
      expect(await confirm(), TaskDecision.denied);
      expect(await db.query('tasks'), hasLength(1));
      final next = await service.submitTyped(
        '/task create case 17/2024 Check notes',
      ) as TaskReview;
      await service.start(en);
      await event('final', text: 'yes');
      expect(
        await commands.confirm(next, token: next.challenge.token, reply: 'yes'),
        TaskDecision.denied,
      );
      expect(await db.query('tasks'), hasLength(1));
    },
  );
}
