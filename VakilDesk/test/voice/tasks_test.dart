import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

import 'test_support.dart';

void main() {
  group('Pending task queries — Marathi', () {
    test('my tasks', () {
      expectIntent<PendingTasksIntent>('माझी कामे दाखवा');
    });

    test('remaining tasks', () {
      expectIntent<PendingTasksIntent>('बाकी कामे दाखवा');
    });

    test('pending karya', () {
      expectIntent<PendingTasksIntent>('प्रलंबित कार्ये');
    });

    test('bare plural is ambiguous', () {
      final outcome = expectAmbiguous('कामे');
      expect(outcome.reason, AmbiguityReason.bareTaskNoun);
    });

    test('bare singular is ambiguous', () {
      final outcome = expectAmbiguous('काम');
      expect(outcome.reason, AmbiguityReason.bareTaskNoun);
    });
  });

  group('Pending task queries — Hindi', () {
    test('my pending work', () {
      expectIntent<PendingTasksIntent>('मेरे पेंडिंग काम');
    });

    test('pending task', () {
      expectIntent<PendingTasksIntent>('पेंडिंग टास्क दिखाओ');
    });

    test('remaining kaam', () {
      expectIntent<PendingTasksIntent>('बाकी काम');
    });
  });

  group('Pending task queries — English', () {
    test('pending tasks', () {
      expectIntent<PendingTasksIntent>('pending tasks');
    });

    test('show my tasks', () {
      expectIntent<PendingTasksIntent>('show my tasks');
    });

    test('outstanding tasks means pending work', () {
      expectIntent<PendingTasksIntent>('outstanding tasks');
    });

    test('to-do phrase', () {
      expectIntent<PendingTasksIntent>('show to do tasks');
    });

    test('bare tasks are ambiguous', () {
      final outcome = expectAmbiguous('tasks');
      expect(outcome.reason, AmbiguityReason.bareTaskNoun);
    });
  });

  group('Pending task queries — mixed language', () {
    test('English cue with Marathi noun', () {
      expectIntent<PendingTasksIntent>('pending कामे दाखवा');
    });

    test('Marathi possessive with English noun', () {
      expectIntent<PendingTasksIntent>('माझी pending tasks');
    });

    test('outstanding with Marathi noun is not a money query', () {
      expectIntent<PendingTasksIntent>('outstanding कामे');
    });

    test('time window plus bare task is ambiguous', () {
      final outcome = expectAmbiguous('उद्या काम');
      expect(outcome.reason, AmbiguityReason.bareTaskNoun);
      expect(
        outcome.candidates
            .map((candidate) => candidate.intent)
            .whereType<CreateTaskIntent>()
            .any((intent) => intent.due == TimeWindow.tomorrow),
        isTrue,
      );
    });
  });

  group('Task creation proposals — Marathi', () {
    test('title and due date', () {
      final intent = expectIntent<CreateTaskIntent>(
        'उद्या क्लायंटला फोन करण्याचे काम जोडा',
      );
      expect(intent.title, 'क्लायंटला फोन करण्याचे');
      expect(intent.due, TimeWindow.tomorrow);
    });

    test('title without due date', () {
      final intent = expectIntent<CreateTaskIntent>(
        'क्लायंटला फोन करण्याचे काम तयार करा',
      );
      expect(intent.title, 'क्लायंटला फोन करण्याचे');
      expect(intent.due, isNull);
    });

    test('missing title is unsupported', () {
      expectUnsupported(
        'टास्क तयार करा',
        reason: UnsupportedReason.missingTaskTitle,
      );
    });

    test('two due windows are ambiguous', () {
      final outcome = expectAmbiguous('आज आणि उद्या फोन टास्क तयार करा');
      expect(outcome.reason, AmbiguityReason.conflictingTimeWindows);
    });
  });

  group('Task creation proposals — Hindi', () {
    test('title and due date', () {
      expectAmbiguous('कल मीटिंग के लिए टास्क बनाओ');
      final intent = expectIntent<CreateTaskIntent>(
        'आज मीटिंग के लिए टास्क बनाओ',
      );
      expect(intent.title, 'मीटिंग के लिए');
      expect(intent.due, TimeWindow.today);
    });

    test('title without due date', () {
      final intent = expectIntent<CreateTaskIntent>(
        'क्लायंट को फोन करने का टास्क जोड़ें',
      );
      expect(intent.title, 'क्लायंट को फोन करने का');
    });
  });

  group('Task creation proposals — English', () {
    test('add task with tomorrow', () {
      final intent = expectIntent<CreateTaskIntent>(
        'add task call client tomorrow',
      );
      expect(intent.title, 'call client');
      expect(intent.due, TimeWindow.tomorrow);
    });

    test('new task without due', () {
      final intent = expectIntent<CreateTaskIntent>('new task prepare draft');
      expect(intent.title, 'prepare draft');
      expect(intent.due, isNull);
    });

    test('create task with week', () {
      final intent = expectIntent<CreateTaskIntent>(
        'create task file reply this week',
      );
      expect(intent.title, 'file reply');
      expect(intent.due, TimeWindow.thisWeek);
    });

    test('missing title is unsupported', () {
      expectUnsupported(
        'create task',
        reason: UnsupportedReason.missingTaskTitle,
      );
    });

    test('task creation always requires confirmation', () {
      final outcome = expectRecognized('add task call client');
      expect(outcome.requiresConfirmation, isTrue);
      expect(outcome.intent.isMutation, isTrue);
    });
  });

  group('Task creation proposals — mixed language', () {
    test('Marathi due with English title', () {
      final intent = expectIntent<CreateTaskIntent>(
        'उद्या call client task add',
      );
      expect(intent.title, 'call client');
      expect(intent.due, TimeWindow.tomorrow);
    });

    test('English due with Hindi task noun', () {
      final intent = expectIntent<CreateTaskIntent>(
        'tomorrow क्लायंट को फोन टास्क जोड़ें',
      );
      expect(intent.due, TimeWindow.tomorrow);
      expect(intent.title, 'क्लायंट को फोन');
    });
  });

  group('Task creation safety and boundaries', () {
    test('a Marathi title word beginning with उद्या is not a due date', () {
      final task = expectIntent<CreateTaskIntent>('add task उद्यान भेट');
      expect(task.title, 'उद्यान भेट');
      expect(task.due, isNull);
    });
    test(
      'title keeps command words, punctuation, case and internal fillers',
      () {
        const title = "Review the New case of A.B. & Co. - client's task";
        for (final text in [
          'add task $title tomorrow',
          '/task create due tomorrow $title',
        ]) {
          expect(expectIntent<CreateTaskIntent>(text).title, title);
        }
      },
    );

    test('typed options cannot override or swallow earlier arguments', () {
      expectUnsupported('/task create due today due tomorrow file');
      expectUnsupported('/task create due nonsense tomorrow call');
      expectUnsupported('/task create call case 123/2024');
      expectAmbiguous('/task create due कल call');
    });

    test('negated and unsafe task proposals are rejected', () {
      for (final text in [
        "don't add task call client",
        'काम तयार करू नका टास्क जोडा',
        'टास्क मत बनाओ',
        '/task create purge cases',
        'add task भुगतान करो',
        'add task पैसे भेजो',
        'add task send ₹50',
        'create task record payment',
      ]) {
        expectUnsupported(text);
      }
    });

    test('unsupported relative dates never map to this week or tomorrow', () {
      expectUnsupported('next week hearings');
      expectUnsupported('add task call client yesterday');
      expectUnsupported('कालची सुनावणी');
      expectUnsupported('पुढच्या आठवड्यात सुनावणी');
      expectUnsupported('weekend hearings');
    });

    test('simultaneous task and hearing intents require clarification', () {
      expectAmbiguous('add task call client and today hearings');
    });
    test('create plus show is ambiguous', () {
      final outcome = expectAmbiguous('नवीन कामे दाखवा');
      expect(outcome.reason, AmbiguityReason.conflictingIntentKinds);
    });

    test('no deletion command is ever produced', () {
      expectUnsupported(
        'डिलीट काम',
        reason: UnsupportedReason.forbiddenDestructiveAction,
      );
    });
  });
}
