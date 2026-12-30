import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vakildesk/reminder_scheduling.dart';
import 'package:vakildesk/settings_screen.dart';
import 'package:vakildesk/settings_service.dart';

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

class _FakeReminderScheduler extends ReminderScheduler {
  _FakeReminderScheduler(this.settings)
    : super(databaseProvider: () async => throw StateError('unused'));

  final _MemorySettingsService settings;
  ReminderPermissionState state = ReminderPermissionState.enabled;
  bool requestResult = true;
  int requestCalls = 0;
  int activeCount = 0;

  @override
  Future<ReminderSyncResult> syncAll({bool requestPermission = false}) async {
    if (requestPermission) {
      requestCalls++;
      if (requestResult) state = ReminderPermissionState.enabled;
    }
    if (state != ReminderPermissionState.enabled) {
      activeCount = 0;
      return ReminderSyncResult(permission: state);
    }
    final enabled =
        settings.value.hearingReminders || settings.value.taskReminders;
    activeCount = enabled ? 1 : 0;
    return ReminderSyncResult(permission: state, scheduled: enabled ? 1 : 0);
  }
}

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  late _MemorySettingsService settings;
  late _FakeReminderScheduler scheduler;

  setUp(() {
    settings = _MemorySettingsService(const AppSettings());
    scheduler = _FakeReminderScheduler(settings);
  });

  Widget app() => MaterialApp(
    home: SettingsScreen(settingsService: settings, reminders: scheduler),
  );

  testWidgets('shows saved values and persists edited profile and options', (
    tester,
  ) async {
    _useTallViewport(tester);
    settings.value = const AppSettings(
      advocateName: 'Existing Advocate',
      practiceLocation: 'Existing Court',
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(
      find.text('Notifications are allowed on this device.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-allow-notifications')),
      findsNothing,
    );
    final nameField = tester.widget<TextField>(
      find.byKey(const ValueKey('settings-advocate-name')),
    );
    expect(nameField.controller!.text, 'Existing Advocate');

    await tester.enterText(
      find.byKey(const ValueKey('settings-advocate-name')),
      'Synthetic Advocate',
    );
    await tester.enterText(
      find.byKey(const ValueKey('settings-practice-location')),
      'Nagpur, Maharashtra',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-hide-notification-details')),
    );
    await tester.tap(
      find.byKey(const ValueKey('settings-hide-notification-details')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('settings-save')));
    await tester.tap(find.byKey(const ValueKey('settings-save')));
    await tester.pumpAndSettle();

    final saved = settings.value;
    expect(saved.advocateName, 'Synthetic Advocate');
    expect(saved.practiceLocation, 'Nagpur, Maharashtra');
    expect(saved.hideNotificationDetails, isFalse);
    expect(find.text('Settings saved on this device.'), findsOneWidget);
  });

  testWidgets('requests notification permission when allowing', (tester) async {
    _useTallViewport(tester);
    scheduler.state = ReminderPermissionState.denied;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.textContaining('Notifications are blocked.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('settings-allow-notifications')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('settings-allow-notifications')),
    );
    await tester.pumpAndSettle();
    expect(scheduler.requestCalls, 1);
    expect(
      find.text('Notifications are allowed on this device.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-allow-notifications')),
      findsNothing,
    );
  });

  testWidgets('reports denial and keeps reminders available inside the app', (
    tester,
  ) async {
    _useTallViewport(tester);
    scheduler.state = ReminderPermissionState.denied;
    scheduler.requestResult = false;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.textContaining('Notifications are blocked.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('settings-save')));
    await tester.tap(find.byKey(const ValueKey('settings-save')));
    await tester.pumpAndSettle();
    expect(scheduler.requestCalls, 1);
    expect(
      find.text(
        'Settings saved. Notifications are blocked; reminders stay in the app only.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Notifications are blocked.'), findsOneWidget);
  });

  testWidgets('turning reminder switches off cancels scheduled notifications', (
    tester,
  ) async {
    _useTallViewport(tester);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(scheduler.activeCount, 1);

    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-hearing-reminders')),
    );
    await tester.tap(find.byKey(const ValueKey('settings-hearing-reminders')));
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-task-reminders')),
    );
    await tester.tap(find.byKey(const ValueKey('settings-task-reminders')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('settings-save')));
    await tester.tap(find.byKey(const ValueKey('settings-save')));
    await tester.pumpAndSettle();

    final saved = settings.value;
    expect(saved.hearingReminders, isFalse);
    expect(saved.taskReminders, isFalse);
    expect(scheduler.activeCount, 0);
    expect(
      find.text('Settings saved on this device. Local reminders are off.'),
      findsOneWidget,
    );
    expect(scheduler.requestCalls, 0);
  });
}
