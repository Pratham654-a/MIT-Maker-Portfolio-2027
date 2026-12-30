import 'package:sqflite/sqflite.dart';

import 'database_helper.dart';

typedef SettingsDatabaseProvider = Future<Database> Function();

class AppSettings {
  const AppSettings({
    this.advocateName = '',
    this.practiceLocation = '',
    this.displayLanguage = 'en',
    this.preferredVoiceLanguage = 'en-IN',
    this.diaryScript = 'latin',
    this.diaryInputMode = 'printed',
    this.autoCrop = true,
    this.qualityWarnings = true,
    this.hearingReminders = true,
    this.taskReminders = true,
    this.reminderLeadMinutes = 60,
    this.hideNotificationDetails = true,
  });

  static const voiceLanguages = ['en-IN', 'hi-IN', 'mr-IN'];
  static const diaryScripts = ['latin', 'devanagari'];
  static const diaryInputModes = ['printed', 'handwritten'];
  static const leadTimeOptions = [0, 15, 60, 1440];

  final String advocateName;
  final String practiceLocation;
  final String displayLanguage;
  final String preferredVoiceLanguage;
  final String diaryScript;
  final String diaryInputMode;
  final bool autoCrop;
  final bool qualityWarnings;
  final bool hearingReminders;
  final bool taskReminders;
  final int reminderLeadMinutes;
  final bool hideNotificationDetails;

  AppSettings copyWith({
    String? advocateName,
    String? practiceLocation,
    String? preferredVoiceLanguage,
    String? displayLanguage,
    String? diaryScript,
    String? diaryInputMode,
    bool? autoCrop,
    bool? qualityWarnings,
    bool? hearingReminders,
    bool? taskReminders,
    int? reminderLeadMinutes,
    bool? hideNotificationDetails,
  }) => AppSettings(
    displayLanguage: displayLanguage ?? this.displayLanguage,
    advocateName: advocateName ?? this.advocateName,
    practiceLocation: practiceLocation ?? this.practiceLocation,
    preferredVoiceLanguage:
        preferredVoiceLanguage ?? this.preferredVoiceLanguage,
    diaryScript: diaryScript ?? this.diaryScript,
    diaryInputMode: diaryInputMode ?? this.diaryInputMode,
    autoCrop: autoCrop ?? this.autoCrop,
    qualityWarnings: qualityWarnings ?? this.qualityWarnings,
    hearingReminders: hearingReminders ?? this.hearingReminders,
    taskReminders: taskReminders ?? this.taskReminders,
    reminderLeadMinutes: reminderLeadMinutes ?? this.reminderLeadMinutes,
    hideNotificationDetails:
        hideNotificationDetails ?? this.hideNotificationDetails,
  );

  Map<String, String> toMap() => {
    'displayLanguage': displayLanguage,
    'advocateName': advocateName,
    'practiceLocation': practiceLocation,
    'preferredVoiceLanguage': preferredVoiceLanguage,
    'diaryScript': diaryScript,
    'diaryInputMode': diaryInputMode,
    'autoCrop': autoCrop.toString(),
    'qualityWarnings': qualityWarnings.toString(),
    'hearingReminders': hearingReminders.toString(),
    'taskReminders': taskReminders.toString(),
    'reminderLeadMinutes': reminderLeadMinutes.toString(),
    'hideNotificationDetails': hideNotificationDetails.toString(),
  };

  static AppSettings fromMap(Map<String, String> values) {
    bool readBool(String key, bool fallback) {
      final value = values[key];
      if (value == 'true') return true;
      if (value == 'false') return false;
      return fallback;
    }

    T readChoice<T>(String key, List<T> allowed, T fallback) {
      final value = values[key];
      for (final item in allowed) {
        if (item.toString() == value) return item;
      }
      return fallback;
    }

    return AppSettings(
      displayLanguage: readChoice('displayLanguage', const [
        'en',
        'hi',
        'mr',
      ], 'en'),
      advocateName: (values['advocateName'] ?? '').trim(),
      practiceLocation: (values['practiceLocation'] ?? '').trim(),
      preferredVoiceLanguage: readChoice(
        'preferredVoiceLanguage',
        voiceLanguages,
        'en-IN',
      ),
      diaryScript: readChoice('diaryScript', diaryScripts, 'latin'),
      diaryInputMode: readChoice('diaryInputMode', diaryInputModes, 'printed'),
      autoCrop: readBool('autoCrop', true),
      qualityWarnings: readBool('qualityWarnings', true),
      hearingReminders: readBool('hearingReminders', true),
      taskReminders: readBool('taskReminders', true),
      reminderLeadMinutes: readChoice(
        'reminderLeadMinutes',
        leadTimeOptions,
        60,
      ),
      hideNotificationDetails: readBool('hideNotificationDetails', true),
    );
  }
}

class SettingsService {
  SettingsService({SettingsDatabaseProvider? databaseProvider})
    : _databaseProvider =
          databaseProvider ?? (() => DatabaseHelper.instance.database);

  static final SettingsService instance = SettingsService();

  final SettingsDatabaseProvider _databaseProvider;

  Future<AppSettings> load() async {
    final db = await _databaseProvider();
    final rows = await db.query('app_settings', columns: ['key', 'value']);
    final values = <String, String>{
      for (final row in rows) row['key']! as String: row['value']! as String,
    };
    return AppSettings.fromMap(values);
  }

  Future<void> save(AppSettings settings) async {
    final db = await _databaseProvider();
    final now = DateTime.now().toUtc().toIso8601String();
    final values = settings.toMap();
    await db.transaction((txn) async {
      for (final entry in values.entries) {
        await txn.insert('app_settings', {
          'key': entry.key,
          'value': entry.value,
          'updatedAt': now,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }
}
