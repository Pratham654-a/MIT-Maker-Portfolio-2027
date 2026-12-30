import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';
import 'package:vakildesk/voice/vakildesk_voice_service.dart';
import 'package:vakildesk/voice/voice_assistant_screen.dart';
import 'package:vakildesk/voice/voice_results.dart';

import '../diary_migration/test_database.dart';

void main() {
  const channel = MethodChannel('vakildesk/speech');
  const proposal = '/task create due tomorrow case OS/17/2024 Review A-B';
  const number = 'O.S. १७/२०२४';
  final editor = find.byKey(const ValueKey('command'));
  final submit = find.byKey(const ValueKey('submit'));
  final confirm = find.byKey(const ValueKey('confirmTask'));
  final cancel = find.byKey(const ValueKey('cancelTask'));
  final results = find.byType(VoiceResults);
  late Directory root;
  late Database db;
  late DateTime now;
  late int caseId;
  late VakilDeskVoiceService commands;

  setUpAll(initializeDiaryTestDatabase);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('synthetic_voice_ui_');
    db = await openSyntheticDatabase(root);
    now = DateTime(2026, 12, 31, 10);
    commands = VakilDeskVoiceService(db, clock: () => now);
    caseId = await db.insert('cases', {
      'caseNumber': number,
      'clientName': 'Synthetic advocate fixture',
      'courtName': 'Test civil court',
      'hearingDate': '2026-12-31',
    });
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  Future<void> open(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      expect(
        call.method,
        'permission',
        reason: 'Typing must not activate speech.',
      );
      return 'denied';
    });
    await tester.pumpWidget(
      MaterialApp(home: VoiceAssistantScreen(commands: commands)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pump();
  }

  // The SQLite FFI worker replies on the real event loop. Advance Flutter's
  // fake clock between replies until the requested UI state is visible.
  Future<void> waitFor(WidgetTester tester, Finder target) async {
    for (var i = 0; i < 200 && target.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(target, findsWidgets);
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester, String text) async {
    await tester.ensureVisible(editor);
    await tester.enterText(editor, text);
    await tester.pumpAndSettle();
    await tap(tester, submit);
    await waitFor(tester, results);
  }

  Finder inResults(String value) =>
      find.descendant(of: results, matching: find.text(value));
  String draft(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText)).controller.text;
  Future<void> noTasks(WidgetTester tester) async {
    expect(await tester.runAsync(() => db.query('tasks')), isEmpty);
  }

  Future<void> duplicate(WidgetTester tester) async {
    await tester.runAsync(
      () => db.insert('cases', {
        'caseNumber': 'OS/17/2024',
        'clientName': 'Second synthetic fixture',
        'courtName': 'Second synthetic court',
      }),
    );
  }

  Future<void> prepare(WidgetTester tester) async {
    await open(tester);
    await send(tester, proposal);
    expect(confirm, findsOneWidget);
  }

  group('Typed local results with denied microphone permission', () {
    for (final text in [
      'आजच्या सुनावणी दाखवा',
      'आज की सुनवाई',
      "today's hearings",
    ]) {
      testWidgets('today’s hearing via $text', (tester) async {
        await open(tester);
        await send(tester, text);
        expect(inResults('Hearings'), findsOneWidget);
        expect(inResults(number), findsOneWidget);
        expect(inResults('2026-12-31'), findsOneWidget);
        expect(confirm, findsNothing);
      });
    }
    testWidgets('tomorrow omits today’s cases and shows an empty state', (
      tester,
    ) async {
      await open(tester);
      await send(tester, '/hearing tomorrow');
      expect(inResults('No results found.'), findsOneWidget);
      expect(inResults(number), findsNothing);
    });
    testWidgets('case lookup matches dotted prefix and Devanagari digits', (
      tester,
    ) async {
      await open(tester);
      await send(tester, '/case OS/17/2024');
      for (final field in [
        'Cases',
        number,
        'Synthetic advocate fixture',
        'Test civil court',
      ]) {
        expect(inResults(field), findsOneWidget);
      }
    });
    testWidgets('case search presents all matches without choosing a case', (
      tester,
    ) async {
      await duplicate(tester);
      await open(tester);
      await send(tester, '/search synthetic');
      expect(inResults('Synthetic advocate fixture'), findsOneWidget);
      expect(inResults('Second synthetic fixture'), findsOneWidget);
      expect(confirm, findsNothing);
    });
    testWidgets(
      'large case searches reveal additional matches only on request',
      (tester) async {
        await tester.runAsync(() async {
          final batch = db.batch();
          for (var i = 1; i <= 11; i++) {
            batch.insert('cases', {
              'caseNumber': 'ABC/$i/2024',
              'clientName': 'Synthetic group $i',
              'courtName': 'Civil court',
            });
          }
          await batch.commit();
        });
        await open(tester);
        await send(tester, '/search group');
        expect(inResults('11 results'), findsOneWidget);
        expect(inResults('Synthetic group 1'), findsNothing);
        await tap(tester, inResults('Show more'));
        expect(inResults('Synthetic group 1'), findsOneWidget);
        expect(inResults('Show more'), findsNothing);
        expect(confirm, findsNothing);
      },
    );
    testWidgets('task list excludes completed tasks', (tester) async {
      await tester.runAsync(() async {
        for (final status in ['Pending', 'Completed']) {
          await db.insert('tasks', {
            'caseId': caseId,
            'title': 'Fixture $status',
            'status': status,
            'createdAt': now.toIso8601String(),
          });
        }
      });
      await open(tester);
      await send(tester, '/tasks');
      expect(inResults('Fixture Pending'), findsOneWidget);
      expect(inResults('Fixture Completed'), findsNothing);
      expect(confirm, findsNothing);
    });
    testWidgets(
      'fee summary displays paise as rupees without altering the database',
      (tester) async {
        await tester.runAsync(() => seedV12Records(db));
        final before = await tester.runAsync(() => snapshotDatabase(db));
        await open(tester);
        await send(tester, '/payments');
        for (final field in [
          'Fee summary',
          '₹120.00',
          '₹30.00',
          '₹90.00',
          '₹0.00',
        ]) {
          expect(inResults(field), findsOneWidget);
        }
        expect(await tester.runAsync(() => snapshotDatabase(db)), before);
      },
    );
    testWidgets(
      'help example fills the editor without running the selected query',
      (tester) async {
        await open(tester);
        await send(tester, '/help');
        expect(inResults('Command help'), findsOneWidget);
        await tap(tester, inResults('/hearing tomorrow'));
        expect(draft(tester), '/hearing tomorrow');
        expect(inResults('Hearings'), findsNothing);
      },
    );
  });

  group('Clarification and safety', () {
    for (final entry in {
      'कल की सुनवाई': 'Clarify the date',
      'today tomorrow hearings': 'Clarify the date',
      '123/2024 and 456/2025': 'Clarify the case',
      '/task create case 91/2024 Call fixture': 'No matching case',
      '/task create Call fixture': 'Case required',
      '/task create due week case OS/17/2024 Call fixture': 'Clarify the date',
      'delete case 17/2024': 'Command unavailable',
      'pay 500': 'Command unavailable',
    }.entries) {
      testWidgets('blocks "${entry.key}" with guidance', (tester) async {
        await open(tester);
        await send(tester, entry.key);
        expect(inResults(entry.value), findsOneWidget);
        expect(confirm, findsNothing);
        await noTasks(tester);
      });
    }
    testWidgets('duplicate case identifiers cannot create a task review', (
      tester,
    ) async {
      await duplicate(tester);
      await open(tester);
      await send(tester, proposal);
      expect(inResults('Clarify the case'), findsOneWidget);
      expect(confirm, findsNothing);
      await noTasks(tester);
    });
    testWidgets('archived case requires a different target', (tester) async {
      await tester.runAsync(
        () => db.update('cases', {'archivedAt': '2026-12-28'}),
      );
      await open(tester);
      await send(tester, proposal);
      expect(inResults('Inactive case'), findsOneWidget);
      expect(confirm, findsNothing);
    });
  });

  group('Exact task review', () {
    testWidgets('review shows the exact proposal and no confirmation token', (
      tester,
    ) async {
      await prepare(tester);
      for (final field in [
        'Review task',
        'Review A-B',
        number,
        'Synthetic advocate fixture',
        'Test civil court',
        '2027-01-01',
      ]) {
        expect(inResults(field), findsOneWidget);
      }
      final review = tester.widget<VoiceResults>(results).result as TaskReview;
      expect(find.textContaining(review.challenge.token), findsNothing);
      await noTasks(tester);
    });
    testWidgets('an undated task is shown without a fabricated due date', (
      tester,
    ) async {
      await open(tester);
      await send(tester, '/task create case OS/17/2024 Review notes');
      expect(inResults('No due date'), findsOneWidget);
      await noTasks(tester);
    });
    testWidgets('only explicit approval creates the reviewed V13 task', (
      tester,
    ) async {
      await prepare(tester);
      await noTasks(tester);
      await tap(tester, confirm);
      await waitFor(tester, find.text('Task created.'));
      expect(confirm, findsNothing);
      expect(draft(tester), isEmpty);
      final rows = await tester.runAsync(() => db.query('tasks'));
      expect(rows!.single, containsPair('title', 'Review A-B'));
      expect(rows.single, containsPair('caseId', caseId));
      expect(rows.single, containsPair('dueDate', '2027-01-01'));
      expect(rows.single, containsPair('status', 'Pending'));
      expect(await tester.runAsync(db.getVersion), 13);
    });
    testWidgets('cancel clears the draft and revokes the original review', (
      tester,
    ) async {
      await prepare(tester);
      final review = tester.widget<VoiceResults>(results).result as TaskReview;
      await tap(tester, cancel);
      expect(find.text('Task cancelled.'), findsOneWidget);
      expect(draft(tester), isEmpty);
      expect(confirm, findsNothing);
      expect(
        await commands.confirm(
          review,
          token: review.challenge.token,
          reply: 'yes',
        ),
        TaskDecision.denied,
      );
      await noTasks(tester);
    });
    testWidgets('editing the reviewed command immediately removes approval', (
      tester,
    ) async {
      await prepare(tester);
      await tester.ensureVisible(editor);
      await tester.enterText(editor, 'yes');
      await tester.pump();
      expect(confirm, findsNothing);
      await noTasks(tester);
    });
    testWidgets('review timer clears the proposal and editor', (tester) async {
      await prepare(tester);
      await tester.pump(const Duration(minutes: 2, seconds: 1));
      expect(
        find.text('Review expired. Submit the command again.'),
        findsOneWidget,
      );
      expect(confirm, findsNothing);
      expect(draft(tester), isEmpty);
      await noTasks(tester);
    });
    testWidgets('service expiry is enforced before the next UI timer tick', (
      tester,
    ) async {
      await prepare(tester);
      now = now.add(const Duration(minutes: 2));
      await tap(tester, confirm);
      await waitFor(
        tester,
        find.text('Review expired. Submit the command again.'),
      );
      expect(confirm, findsNothing);
      await noTasks(tester);
    });
    testWidgets(
      'new duplicate after review blocks approval in the transaction',
      (tester) async {
        await prepare(tester);
        await duplicate(tester);
        await tap(tester, confirm);
        await waitFor(
          tester,
          find.text('Case changed. Review the command again.'),
        );
        expect(confirm, findsNothing);
        await noTasks(tester);
      },
    );
    testWidgets('backgrounding revokes approval and clears sensitive text', (
      tester,
    ) async {
      await prepare(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(confirm, findsNothing);
      expect(draft(tester), isEmpty);
      expect(find.text('Synthetic advocate fixture'), findsNothing);
      await noTasks(tester);
    });
  });
}
