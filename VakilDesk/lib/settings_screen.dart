import 'master_c/labels.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_config.dart';
import 'reminder_scheduling.dart';
import 'settings_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.settingsService, this.reminders});

  final SettingsService? settingsService;
  final ReminderScheduler? reminders;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final SettingsService _service;
  late final ReminderScheduler _reminders;
  final _nameController = TextEditingController();
  final _locationController = TextEditingController();

  AppSettings _settings = const AppSettings();
  ReminderPermissionState? _permission;
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _service = widget.settingsService ?? SettingsService.instance;
    _reminders = widget.reminders ?? ReminderScheduler.instance;
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final settings = await _service.load();
      if (!mounted) return;
      _nameController.text = settings.advocateName;
      _locationController.text = settings.practiceLocation;
      setState(() {
        _settings = settings;
        _loading = false;
      });
      unawaited(_refreshNotificationPermission());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _refreshNotificationPermission() async {
    ReminderSyncResult? result;
    try {
      result = await _reminders.syncAll();
    } catch (_) {
      result = null;
    }
    if (!mounted) return;
    setState(() {
      _permission = result?.permission ?? ReminderPermissionState.unavailable;
    });
  }

  Future<void> _requestNotifications() async {
    if (_saving || _loading) return;
    ReminderSyncResult? result;
    try {
      result = await _reminders.syncAll(requestPermission: true);
    } catch (_) {
      result = null;
    }
    if (!mounted) return;
    setState(() {
      _permission = result?.permission ?? ReminderPermissionState.unavailable;
    });
  }

  Future<void> _save() async {
    if (_saving || _loading) return;
    final next = _settings.copyWith(
      advocateName: _nameController.text.trim(),
      practiceLocation: _locationController.text.trim(),
    );
    setState(() => _saving = true);
    try {
      await _service.save(next);
      final remindersEnabled = next.hearingReminders || next.taskReminders;
      ReminderSyncResult? sync;
      try {
        sync = await _reminders.syncAll(requestPermission: remindersEnabled);
      } catch (_) {
        sync = null;
      }
      if (!mounted) return;
      setState(() {
        _settings = next;
        _permission = sync?.permission ?? ReminderPermissionState.unavailable;
        _saving = false;
      });
      final message = sync == null || sync.hasFailures
          ? 'Settings saved. Some reminders could not be updated. Reopen Settings to retry and check dates manually.'
          : !remindersEnabled
          ? 'Settings saved on this device. Local reminders are off.'
          : sync.permission == ReminderPermissionState.denied
          ? 'Settings saved. Notifications are blocked; reminders stay in the app only.'
          : sync.permission == ReminderPermissionState.unavailable
          ? 'Settings saved. Notifications are unavailable; reminders stay in the app only.'
          : 'Settings saved on this device.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Settings could not be saved. No changes were stored.'),
        ),
      );
    }
  }

  void _update(AppSettings settings) => setState(() => _settings = settings);

  static String _languageLabel(String tag) => switch (tag) {
    'hi-IN' => 'Hindi',
    'mr-IN' => 'Marathi',
    _ => 'English (India)',
  };

  static String _leadLabel(int minutes) => switch (minutes) {
    0 => 'At 9 AM',
    15 => '15 minutes before',
    60 => '1 hour before',
    1440 => '1 day before',
    _ => '$minutes minutes before',
  };

  String _voiceSummary(AppSettings s) {
    final name = _nameController.text.trim().isEmpty
        ? 'Advocate'
        : _nameController.text.trim();
    final location = _locationController.text.trim().isEmpty
        ? 'location not configured'
        : _locationController.text.trim();
    final greeting = s.preferredVoiceLanguage == 'hi-IN'
        ? 'नमस्ते $name'
        : s.preferredVoiceLanguage == 'mr-IN'
        ? 'नमस्कार $name'
        : 'Hello $name';
    return '$greeting · $location · ${_languageLabel(s.preferredVoiceLanguage)}';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final evaluation = AppConfig.current.isEvaluation;
    return Scaffold(
      appBar: AppBar(title: Text(PracticeLabels.of(context, 'Settings'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadFailed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Settings could not be loaded.'),
                  const SizedBox(height: 8),
                  OutlinedButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (evaluation)
                  Card(
                    color: const Color(0xFFFFF3D6),
                    child: const ListTile(
                      leading: Icon(Icons.science_outlined),
                      title: Text('Evaluation build'),
                      subtitle: Text(
                        'VakilDesk Test uses a separate application ID, '
                        'synthetic database and private storage. Do not enter '
                        'real client information.',
                      ),
                    ),
                  ),
                DropdownButtonFormField<String>(
                  key: const ValueKey('displayLanguage'),
                  isExpanded: true,
                  initialValue: _settings.displayLanguage,
                  decoration: const InputDecoration(
                    labelText: 'Display language',
                    helperText:
                        'Selected labels only. Other text stays in English.',
                    helperMaxLines: 3,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'en', child: Text('English')),
                    DropdownMenuItem(value: 'hi', child: Text('हिन्दी')),
                    DropdownMenuItem(value: 'mr', child: Text('मराठी')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      _update(_settings.copyWith(displayLanguage: v));
                    }
                  },
                ),
                _section('Advocate profile'),
                TextField(
                  key: const ValueKey('settings-advocate-name'),
                  controller: _nameController,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Advocate display name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('settings-practice-location'),
                  controller: _locationController,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Configured practice location',
                    hintText: 'For example: Nagpur, Maharashtra',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _voiceSummary(_settings),
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 16),
                _section('Voice and diary'),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  key: ValueKey(
                    'settings-voice-language-${_settings.preferredVoiceLanguage}',
                  ),
                  initialValue: _settings.preferredVoiceLanguage,
                  decoration: const InputDecoration(
                    labelText: 'Preferred voice language',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final tag in AppSettings.voiceLanguages)
                      DropdownMenuItem(
                        value: tag,
                        child: Text(_languageLabel(tag)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      _update(
                        _settings.copyWith(preferredVoiceLanguage: value),
                      );
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  key: ValueKey(
                    'settings-diary-script-${_settings.diaryScript}',
                  ),
                  initialValue: _settings.diaryScript,
                  decoration: const InputDecoration(
                    labelText: 'Default diary OCR script',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'latin',
                      child: Text('Latin (English)'),
                    ),
                    DropdownMenuItem(
                      value: 'devanagari',
                      child: Text('Devanagari (Hindi / Marathi)'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      _update(_settings.copyWith(diaryScript: value));
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  key: ValueKey(
                    'settings-diary-input-${_settings.diaryInputMode}',
                  ),
                  initialValue: _settings.diaryInputMode,
                  decoration: const InputDecoration(
                    labelText: 'Default diary input type',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'printed',
                      child: Text('Printed text'),
                    ),
                    DropdownMenuItem(
                      value: 'handwritten',
                      child: Text('Handwriting (manual review workflow)'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      _update(_settings.copyWith(diaryInputMode: value));
                    }
                  },
                ),
                SwitchListTile(
                  key: const ValueKey('settings-auto-crop'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Automatic page cropping'),
                  subtitle: const Text(
                    'Suggest a conservative crop for diary images.',
                  ),
                  value: _settings.autoCrop,
                  onChanged: (value) =>
                      _update(_settings.copyWith(autoCrop: value)),
                ),
                SwitchListTile(
                  key: const ValueKey('settings-quality-warnings'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show image quality warnings'),
                  subtitle: const Text(
                    'Blur, resolution, contrast and lighting hints.',
                  ),
                  value: _settings.qualityWarnings,
                  onChanged: (value) =>
                      _update(_settings.copyWith(qualityWarnings: value)),
                ),
                const SizedBox(height: 16),
                _section('Local reminders'),
                const Text(
                  'Dates without a time use 9 AM in the phone’s local time zone. Delivery may be delayed or missed.',
                ),
                SwitchListTile(
                  key: const ValueKey('settings-hearing-reminders'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hearing reminders'),
                  subtitle: const Text(
                    'Schedule local notifications for saved hearing dates.',
                  ),
                  value: _settings.hearingReminders,
                  onChanged: (value) =>
                      _update(_settings.copyWith(hearingReminders: value)),
                ),
                SwitchListTile(
                  key: const ValueKey('settings-task-reminders'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Task deadline reminders'),
                  subtitle: const Text(
                    'Schedule local notifications for pending task deadlines.',
                  ),
                  value: _settings.taskReminders,
                  onChanged: (value) =>
                      _update(_settings.copyWith(taskReminders: value)),
                ),
                const SizedBox(height: 8),
                _notificationStatusCard(),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  key: ValueKey(
                    'settings-lead-time-${_settings.reminderLeadMinutes}',
                  ),
                  initialValue: _settings.reminderLeadMinutes,
                  decoration: const InputDecoration(
                    labelText: 'Default reminder lead time',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final minutes in AppSettings.leadTimeOptions)
                      DropdownMenuItem(
                        value: minutes,
                        child: Text(_leadLabel(minutes)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      _update(_settings.copyWith(reminderLeadMinutes: value));
                    }
                  },
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  key: const ValueKey('settings-hide-notification-details'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hide reminder details'),
                  subtitle: const Text(
                    'Keep text generic. Turning this off can reveal case numbers, courts and task titles on your device.',
                  ),
                  value: _settings.hideNotificationDetails,
                  onChanged: (value) => _update(
                    _settings.copyWith(hideNotificationDetails: value),
                  ),
                ),
                const SizedBox(height: 16),
                _section('Application information'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('VakilDesk 2.0'),
                  subtitle: const Text(
                    'Independent student-built legal practice prototype. '
                    'Version 1.0.0. No judicial endorsement is implied.',
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Build mode'),
                  subtitle: Text(
                    evaluation
                        ? 'Evaluation build · separate test application ID'
                        : 'Standard build',
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Privacy and storage'),
                  subtitle: Text(
                    'Local only. SQLite database file: '
                    '${AppConfig.current.databaseName}. '
                    'Documents are stored in the private app folder '
                    '${AppConfig.current.documentVaultDirectoryName}. '
                    'The database is not encrypted; device lock and the app '
                    'sandbox are the current protection. No cloud service, '
                    'live judicial API or external AI service is used.',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('settings-save'),
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(
                    _saving
                        ? 'Saving...'
                        : PracticeLabels.of(context, 'Save settings'),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
    );
  }

  Widget _notificationStatusCard() {
    final permission = _permission;
    final status = switch (permission) {
      ReminderPermissionState.enabled =>
        'Notifications are allowed on this device.',
      ReminderPermissionState.denied => 'Notifications are blocked. Reminders remain available inside the app only.',
      ReminderPermissionState.unavailable => 'Notifications are unavailable. Reminders remain available inside the app only.',
      null => 'Checking notification permission...',
    };
    final icon = permission == ReminderPermissionState.enabled
        ? Icons.notifications_active_outlined
        : permission == ReminderPermissionState.denied
        ? Icons.notifications_off_outlined
        : Icons.notifications_none_outlined;
    return Card(
      key: const ValueKey('settings-notification-status'),
      color: const Color(0xFFF4F6FA),
      child: ListTile(
        leading: Icon(icon, color: const Color(0xFF10243D)),
        title: Text(status),
        subtitle: const Text(
          'Reminders are scheduled locally. Generic lock-screen text is used by default.',
        ),
        trailing: permission == ReminderPermissionState.enabled
            ? null
            : TextButton(
                key: const ValueKey('settings-allow-notifications'),
                onPressed: _saving ? null : _requestNotifications,
                child: const Text('Allow notifications'),
              ),
      ),
    );
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: Color(0xFF10243D),
      ),
    ),
  );
}
