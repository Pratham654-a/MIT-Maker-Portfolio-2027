import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vakildesk/notes_service.dart';
import 'package:vakildesk/settings_service.dart';
import 'package:vakildesk/voice/note_speech_service.dart';
import 'package:vakildesk/voice/speech_recognition_service.dart';
import 'package:vakildesk/voice_notes_screen.dart';

class _MemorySettingsService extends SettingsService {
  _MemorySettingsService(this.value)
    : super(databaseProvider: () async => throw StateError('unused'));

  AppSettings value;

  @override
  Future<AppSettings> load() async => value;

  @override
  Future<void> save(AppSettings settings) async {
    value = settings;
  }
}

class _MemoryNoteService extends NoteService {
  _MemoryNoteService()
    : super(databaseProvider: () async => throw StateError('unused'));

  final List<VoiceNote> items = [];
  int _nextId = 1;

  @override
  Future<List<VoiceNote>> list({String query = ''}) async {
    final trimmed = query.trim().toLowerCase();
    final filtered = trimmed.isEmpty
        ? items.toList()
        : items
              .where(
                (note) =>
                    note.title.toLowerCase().contains(trimmed) ||
                    note.content.toLowerCase().contains(trimmed),
              )
              .toList();
    filtered.sort((a, b) {
      final byDate = b.updatedAt.compareTo(a.updatedAt);
      return byDate != 0 ? byDate : b.id.compareTo(a.id);
    });
    return filtered;
  }

  @override
  Future<VoiceNote?> getById(int id) async {
    for (final note in items) {
      if (note.id == id) return note;
    }
    return null;
  }

  @override
  Future<int> create({
    required String title,
    required String content,
    required String language,
    int? caseId,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final note = VoiceNote(
      id: _nextId++,
      title: title.trim(),
      content: content,
      language: language,
      caseId: caseId,
      createdAt: now,
      updatedAt: now,
    );
    items.add(note);
    return note.id;
  }

  @override
  Future<int> update(
    int id, {
    required String title,
    required String content,
    required String language,
    int? caseId,
  }) async {
    final index = items.indexWhere((note) => note.id == id);
    if (index < 0) throw StateError('Note no longer exists');
    items[index] = VoiceNote(
      id: id,
      title: title.trim(),
      content: content,
      language: language,
      caseId: caseId,
      createdAt: items[index].createdAt,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    return 1;
  }

  @override
  Future<int> delete(int id) async {
    final before = items.length;
    items.removeWhere((note) => note.id == id);
    return before - items.length;
  }
}

class _FakeNoteSpeech extends ChangeNotifier implements NoteSpeechService {
  SpeechStatus _status = SpeechStatus.idle;
  String _partial = '';
  String? _transcript;
  SpeechLanguage? _language;
  MicrophonePermission permissionResult = MicrophonePermission.granted;
  SpeechStatus availabilityResult = SpeechStatus.available;
  Completer<MicrophonePermission>? pendingPermission;
  int starts = 0;
  int cancels = 0;
  int clears = 0;

  @override
  SpeechStatus get status => _status;
  @override
  String get partial => _partial;
  @override
  String? get transcriptText => _transcript;
  @override
  SpeechLanguage? get transcriptLanguage => _language;

  @override
  Future<MicrophonePermission> permission({bool request = false}) async =>
      pendingPermission?.future ?? permissionResult;

  @override
  Future<SpeechStatus> availability(SpeechLanguage language) async =>
      availabilityResult;

  @override
  Future<void> start(SpeechLanguage language) async {
    starts++;
    _language = language;
    _status = SpeechStatus.listening;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    _status = SpeechStatus.idle;
    notifyListeners();
  }

  @override
  void cancel() {
    cancels++;
    _status = SpeechStatus.idle;
    notifyListeners();
  }

  @override
  void clearTranscript() {
    clears++;
    _transcript = null;
    _language = null;
    _status = SpeechStatus.idle;
    notifyListeners();
  }

  void finish(String text, SpeechLanguage language) {
    _transcript = text.trim();
    _language = language;
    _partial = '';
    _status = SpeechStatus.awaitingReview;
    notifyListeners();
  }
}

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  late _MemoryNoteService notes;
  late _MemorySettingsService settings;
  late _FakeNoteSpeech speech;

  setUp(() {
    notes = _MemoryNoteService();
    settings = _MemorySettingsService(const AppSettings());
    speech = _FakeNoteSpeech();
  });

  tearDown(() {
    speech.dispose();
  });

  Widget app() => MaterialApp(
    home: VoiceNotesScreen(
      noteService: notes,
      settingsService: settings,
      speechService: speech,
      existingCases: const [],
    ),
  );

  Future<void> openNewNote(WidgetTester tester) async {
    _useTallViewport(tester);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-note')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'a closed editor cannot start speech after a late permission result',
    (tester) async {
      await openNewNote(tester);
      speech.pendingPermission = Completer();
      await tester.tap(find.byKey(const ValueKey('dictate-note')));
      await tester.pump();
      await tester.tap(find.byTooltip('Close editor'));
      await tester.pump();
      speech.pendingPermission!.complete(MicrophonePermission.granted);
      await tester.pumpAndSettle();
      expect(speech.starts, 0);
      expect(notes.items, isEmpty);
    },
  );

  testWidgets(
    'missing offline model offers typing and deletion requires approval',
    (tester) async {
      speech.availabilityResult = SpeechStatus.modelMissing;
      await openNewNote(tester);
      await tester.tap(find.byKey(const ValueKey('dictate-note')));
      await tester.pumpAndSettle();
      expect(speech.starts, 0);
      expect(
        find.textContaining('offline speech is not installed'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('note-title')),
        'Synthetic',
      );
      await tester.tap(find.byKey(const ValueKey('save-note')));
      await tester.pumpAndSettle();
      for (final action in ['Cancel', 'Delete']) {
        expect(notes.items, hasLength(1));
        await tester.tap(find.byKey(const ValueKey('delete-note-1')));
        await tester.pumpAndSettle();
        expect(notes.items, hasLength(1));
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
      }
      expect(notes.items, isEmpty);
    },
  );

  for (final language in SpeechLanguage.values) {
    testWidgets(
      'isolated ${language.tag} bridge ignores late events and keeps command text inert',
      (tester) async {
        const channel = MethodChannel('vakildesk/note_speech');
        const commands = MethodChannel('vakildesk/speech');
        final messenger = tester.binding.defaultBinaryMessenger;
        final starts = <int>[];
        var commandsSent = 0;
        messenger.setMockMethodCallHandler(commands, (call) async {
          commandsSent++;
          return null;
        });
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'start') {
            expect(call.arguments['language'], language.tag);
            starts.add(call.arguments['id'] as int);
          }
          return null;
        });
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final service = AndroidNoteSpeechService();
        addTearDown(() {
          service.dispose();
          messenger.setMockMethodCallHandler(channel, null);
          messenger.setMockMethodCallHandler(commands, null);
        });
        const text =
            '/task create due tomorrow case 104/2026 Prepare documents';
        Future<void> finish(int id) async {
          await messenger.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(
              MethodCall('event', {'type': 'final', 'id': id, 'text': text}),
            ),
            null,
          );
        }

        await service.start(language);
        service.cancel();
        await service.start(language);
        expect(starts, hasLength(2));
        await finish(starts.first);
        expect(service.transcriptText, isNull);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        expect(service.status, SpeechStatus.interrupted);
        await finish(starts.last);
        expect(service.transcriptText, isNull);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await service.start(language);
        expect(starts, hasLength(3));
        await finish(starts.last);
        expect(service.status, SpeechStatus.awaitingReview);
        expect(service.transcriptText, text);
        expect(service.transcriptLanguage, language);
        expect(commandsSent, 0);
        expect(notes.items, isEmpty);
      },
    );
  }

  testWidgets('dictation is reviewed before it is added or saved', (
    tester,
  ) async {
    await openNewNote(tester);
    expect(
      find.textContaining('Audio recordings are never kept'),
      findsNothing,
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-title')),
      'Dictated note',
    );
    await tester.tap(find.byKey(const ValueKey('dictate-note')));
    await tester.pumpAndSettle();
    expect(speech.starts, 1);
    expect(await notes.list(), isEmpty);

    speech.finish(
      '  client called about synthetic hearing  ',
      SpeechLanguage.hindi,
    );
    await tester.pump();
    expect(find.text('Review transcription before using'), findsOneWidget);
    expect(find.text('client called about synthetic hearing'), findsOneWidget);
    expect(await notes.list(), isEmpty);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('note-content')))
          .controller!
          .text,
      isEmpty,
    );

    await tester.tap(find.byKey(const ValueKey('use-transcription')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('note-content')))
          .controller!
          .text,
      'client called about synthetic hearing',
    );
    expect(await notes.list(), isEmpty);

    await tester.tap(find.byKey(const ValueKey('save-note')));
    await tester.pumpAndSettle();
    final saved = (await notes.list()).single;
    expect(saved.title, 'Dictated note');
    expect(saved.content, 'client called about synthetic hearing');
    expect(saved.language, 'hi-IN');
    expect(find.text('Dictated note'), findsOneWidget);
  });

  testWidgets('discarding a transcription keeps the draft unsaved', (
    tester,
  ) async {
    await openNewNote(tester);
    await tester.tap(find.byKey(const ValueKey('dictate-note')));
    await tester.pumpAndSettle();
    speech.finish('unwanted draft words', SpeechLanguage.marathi);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('discard-transcription')));
    await tester.pump();
    expect(find.text('Review transcription before using'), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('note-content')))
          .controller!
          .text,
      isEmpty,
    );
    expect(await notes.list(), isEmpty);
  });

  testWidgets('typed notes work when the microphone is blocked', (
    tester,
  ) async {
    speech.permissionResult = MicrophonePermission.blocked;
    await openNewNote(tester);
    await tester.tap(find.byKey(const ValueKey('dictate-note')));
    await tester.pumpAndSettle();
    expect(speech.starts, 0);
    expect(
      find.textContaining('Microphone permission is blocked'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-title')),
      'Typed note',
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-content')),
      'Typed content remains available',
    );
    await tester.tap(find.byKey(const ValueKey('save-note')));
    await tester.pumpAndSettle();
    final saved = (await notes.list()).single;
    expect(saved.title, 'Typed note');
    expect(saved.content, 'Typed content remains available');
    expect(saved.language, 'en-IN');
  });

  testWidgets(
    'new note uses preferred language and existing note can be edited',
    (tester) async {
      _useTallViewport(tester);
      settings.value = const AppSettings(preferredVoiceLanguage: 'mr-IN');
      final id = await notes.create(
        title: 'Existing note',
        content: 'Original content',
        language: 'en-IN',
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('new-note')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('note-language-mr-IN')), findsOneWidget);
      expect(speech.starts, 0);
      await tester.tap(find.byTooltip('Close editor'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Existing note'));
      await tester.pumpAndSettle();
      expect(find.text('Edit note'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('note-title')))
            .controller!
            .text,
        'Existing note',
      );
      expect(speech.starts, 0);
      await tester.enterText(
        find.byKey(const ValueKey('note-title')),
        'Updated note',
      );
      await tester.tap(find.byKey(const ValueKey('save-note')));
      await tester.pumpAndSettle();
      final updated = await notes.getById(id);
      expect(updated!.title, 'Updated note');
      expect(updated.language, 'en-IN');
    },
  );
}
