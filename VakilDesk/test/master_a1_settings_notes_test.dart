import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vakildesk/notes_service.dart';
import 'package:vakildesk/settings_service.dart';

import 'diary_migration/test_database.dart';

void main() {
  setUpAll(initializeDiaryTestDatabase);

  late Directory directory;
  late Database db;
  late SettingsService settings;
  late NoteService notes;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('master_a1_data_');
    db = await openSyntheticDatabase(
      directory,
      version: 14,
      fileName: 'synthetic_v14.db',
    );
    settings = SettingsService(databaseProvider: () async => db);
    notes = NoteService(databaseProvider: () async => db);
  });

  tearDown(() async {
    await db.close();
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test(
    'settings load defaults, persist all choices and fall back safely',
    () async {
      final defaults = await settings.load();
      expect(defaults.preferredVoiceLanguage, 'en-IN');
      expect(defaults.diaryScript, 'latin');
      expect(defaults.diaryInputMode, 'printed');
      expect(defaults.autoCrop, isTrue);
      expect(defaults.qualityWarnings, isTrue);
      expect(defaults.hearingReminders, isTrue);
      expect(defaults.taskReminders, isTrue);
      expect(defaults.reminderLeadMinutes, 60);
      expect(defaults.hideNotificationDetails, isTrue);

      const saved = AppSettings(
        advocateName: 'Synthetic Advocate',
        practiceLocation: 'Nagpur, Maharashtra',
        preferredVoiceLanguage: 'mr-IN',
        diaryScript: 'devanagari',
        diaryInputMode: 'handwritten',
        autoCrop: false,
        qualityWarnings: false,
        hearingReminders: false,
        taskReminders: true,
        reminderLeadMinutes: 1440,
        hideNotificationDetails: false,
      );
      await settings.save(saved);
      final reloaded = await settings.load();
      expect(reloaded.toMap(), saved.toMap());
      expect(reloaded.advocateName, 'Synthetic Advocate');
      expect(reloaded.reminderLeadMinutes, 1440);

      await db.insert('app_settings', {
        'key': 'preferredVoiceLanguage',
        'value': 'xx-IN',
        'updatedAt': '2026-12-01T00:00:00.000Z',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await db.insert('app_settings', {
        'key': 'autoCrop',
        'value': 'not-a-bool',
        'updatedAt': '2026-12-01T00:00:00.000Z',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await db.insert('app_settings', {
        'key': 'reminderLeadMinutes',
        'value': '999',
        'updatedAt': '2026-12-01T00:00:00.000Z',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final malformed = await settings.load();
      expect(malformed.preferredVoiceLanguage, 'en-IN');
      expect(malformed.autoCrop, isTrue);
      expect(malformed.reminderLeadMinutes, 60);
      expect(malformed.diaryScript, 'devanagari');
    },
  );

  test('notes support CRUD, escaped search and optional case links', () async {
    final caseId = await db.insert('cases', {
      'caseNumber': 'NOTE-1/2026',
      'clientName': 'Synthetic Client',
      'courtName': 'Synthetic Court',
      'hearingDate': '20/12/2026',
      'status': 'Pending',
    });

    final firstId = await notes.create(
      title: '  Fees 100% synthetic_under  ',
      content: 'Discussion with client',
      language: 'en-IN',
      caseId: caseId,
    );
    final first = await notes.getById(firstId);
    expect(first, isNotNull);
    expect(first!.title, 'Fees 100% synthetic_under');
    expect(first.caseId, caseId);
    expect(first.language, 'en-IN');
    expect(DateTime.tryParse(first.createdAt), isNotNull);

    expect(await notes.list(query: '100%'), hasLength(1));
    expect(await notes.list(query: '_'), hasLength(1));
    expect(await notes.list(query: 'synthetic_'), hasLength(1));
    expect(await notes.list(query: 'syntheticXunder'), isEmpty);
    expect(await notes.list(query: 'client'), hasLength(1));
    expect(await notes.list(query: 'absent'), isEmpty);

    final secondId = await notes.create(
      title: 'Hindi note',
      content: 'Draft',
      language: 'hi-IN',
    );
    expect((await notes.list()).length, 2);
    final updated = await notes.update(
      secondId,
      title: 'Updated Hindi note',
      content: 'Updated content',
      language: 'mr-IN',
      caseId: caseId,
    );
    expect(updated, 1);
    final second = await notes.getById(secondId);
    expect(second!.title, 'Updated Hindi note');
    expect(second.language, 'mr-IN');
    expect(second.caseId, caseId);

    expect(
      await notes.update(
        secondId,
        title: 'Updated Hindi note',
        content: 'Updated content',
        language: 'mr-IN',
        caseId: null,
      ),
      1,
    );
    expect((await notes.getById(secondId))!.caseId, isNull);

    await db.delete('cases', where: 'id = ?', whereArgs: [caseId]);
    expect((await notes.getById(firstId))!.caseId, isNull);

    expect(await notes.delete(firstId), 1);
    expect(await notes.getById(firstId), isNull);
    expect(await notes.delete(999999), 0);
  });

  test('notes reject invalid input and nonexistent cases', () async {
    await expectLater(
      notes.create(title: '   ', content: 'x', language: 'en-IN'),
      throwsArgumentError,
    );
    await expectLater(
      notes.create(title: 'x' * 201, content: 'x', language: 'en-IN'),
      throwsArgumentError,
    );
    await expectLater(
      notes.create(title: 'Too long', content: 'x' * 100001, language: 'en-IN'),
      throwsArgumentError,
    );
    await expectLater(
      notes.create(title: 'Unsupported', content: 'x', language: 'fr-FR'),
      throwsArgumentError,
    );
    await expectLater(
      notes.create(
        title: 'Missing case',
        content: 'x',
        language: 'en-IN',
        caseId: 43210,
      ),
      throwsArgumentError,
    );
    await expectLater(
      notes.update(
        43210,
        title: 'Missing note',
        content: 'x',
        language: 'en-IN',
      ),
      throwsStateError,
    );
  });
}
