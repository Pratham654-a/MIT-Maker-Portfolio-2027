import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'app_config.dart';
import 'reminder_scheduling.dart';

ReminderKind? reminderDestination(String? payload) {
  if (payload == null || payload.length > 128) return null;
  try {
    final data = jsonDecode(payload);
    if (data is! Map ||
        data.length != 2 ||
        data['recordId'] is! int ||
        (data['recordId'] as int) <= 0) {
      return null;
    }
    return switch (data['kind']) {
      'hearing' => ReminderKind.hearing,
      'task' => ReminderKind.task,
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

class ReminderTimeZone {
  static bool _initialized = false;

  static void ensureInitialized() {
    if (_initialized) return;
    tzdata.initializeTimeZones();
    _initialized = true;
  }

  static tz.TZDateTime resolve(
    DateTime scheduledInstant, {
    String? timeZoneId,
  }) {
    ensureInitialized();
    final utc = scheduledInstant.toUtc();
    if (timeZoneId != null && timeZoneId.trim().isNotEmpty) {
      try {
        final location = tz.getLocation(timeZoneId.trim());
        return tz.TZDateTime.from(utc, location);
      } catch (_) {
        // Fall back to the device offset below when an IANA zone is absent.
      }
    }
    final local = scheduledInstant.toLocal();
    final offset = local.timeZoneOffset;
    if (offset == Duration.zero) {
      return tz.TZDateTime.from(utc, tz.UTC);
    }
    final zoneName = _offsetZoneName(offset);
    final location = tz.Location(
      zoneName,
      const [],
      const [0],
      [tz.TimeZone(offset, isDst: false, abbreviation: zoneName)],
    );
    return tz.TZDateTime.from(utc, location);
  }

  static String _offsetZoneName(Duration offset) {
    final sign = offset.isNegative ? '-' : '+';
    final totalMinutes = offset.inMinutes.abs();
    final hours = (totalMinutes ~/ 60).toString().padLeft(2, '0');
    final minutes = (totalMinutes % 60).toString().padLeft(2, '0');
    return '$sign$hours:$minutes';
  }
}

class FlutterReminderGateway
    implements ReminderNotificationGateway, PendingReminderSource {
  FlutterReminderGateway({
    FlutterLocalNotificationsPlugin? plugin,
    Future<String?> Function()? timeZoneIdProvider,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _timeZoneIdProvider = timeZoneIdProvider ?? _defaultTimeZoneId;

  static const _channel = MethodChannel('vakildesk/app_config');
  static void Function(ReminderKind)? onTap;
  static String get channelId => AppConfig.current.isEvaluation
      ? 'vakildesk_evaluation_reminders'
      : 'vakildesk_reminders';

  static void _handleResponse(NotificationResponse response) {
    final kind = reminderDestination(response.payload);
    if (kind != null) onTap?.call(kind);
  }

  static const channelName = 'VakilDesk reminders';
  static const channelDescription =
      'Local hearing and task deadline reminders stored on this device.';

  final FlutterLocalNotificationsPlugin _plugin;
  final Future<String?> Function() _timeZoneIdProvider;
  bool _pluginInitialized = false;

  static Future<String?> _defaultTimeZoneId() async {
    try {
      return await _channel.invokeMethod<String>('localTimeZone');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> initialize() async {
    ReminderTimeZone.ensureInitialized();
    if (_pluginInitialized) return;
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('ic_notification'),
    );
    if (await _plugin.initialize(
          settings: settings,
          onDidReceiveNotificationResponse: _handleResponse,
        ) !=
        true) {
      throw StateError('Notifications unavailable');
    }
    await _android?.createNotificationChannel(
      AndroidNotificationChannel(
        channelId,
        channelName,
        description: channelDescription,
        playSound: false,
        enableVibration: false,
        showBadge: false,
      ),
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final response = launch?.notificationResponse;
    if (launch?.didNotificationLaunchApp == true && response != null) {
      _handleResponse(response);
    }
    _pluginInitialized = true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<ReminderPermissionState> permissionState() async {
    try {
      final android = _android;
      if (android == null) return ReminderPermissionState.unavailable;
      final enabled = await android.areNotificationsEnabled();
      if (enabled == true) return ReminderPermissionState.enabled;
      if (enabled == false) return ReminderPermissionState.denied;
      return ReminderPermissionState.unavailable;
    } catch (_) {
      return ReminderPermissionState.unavailable;
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      final android = _android;
      if (android == null) return false;
      final granted = await android.requestNotificationsPermission();
      return granted == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> schedule(ReminderNotification notification) async {
    await initialize();
    final zoneId = await _timeZoneIdProvider();
    final scheduledDate = ReminderTimeZone.resolve(
      notification.scheduledFor,
      timeZoneId: zoneId,
    );
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        visibility: NotificationVisibility.private,
        playSound: false,
        enableVibration: false,
        channelShowBadge: false,
      ),
    );
    await _plugin.zonedSchedule(
      id: notification.notificationId,
      title: notification.title,
      body: notification.body,
      scheduledDate: scheduledDate,
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: jsonEncode(notification.payload),
    );
  }

  @override
  Future<Set<int>> matchingPending(List<ReminderNotification> desired) async {
    final pending = {
      for (final item in await _plugin.pendingNotificationRequests())
        item.id: item,
    };
    return {
      for (final item in desired)
        if (pending[item.notificationId]?.title == item.title &&
            pending[item.notificationId]?.body == item.body &&
            pending[item.notificationId]?.payload == jsonEncode(item.payload))
          item.notificationId,
    };
  }

  @override
  Future<void> cancel(int notificationId) async {
    await initialize();
    await _plugin.cancel(id: notificationId);
  }
}
