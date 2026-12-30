import 'package:sqflite/sqflite.dart';

import 'database_helper.dart';
import 'hearing_schedule_service.dart';
import 'reminder_notifications.dart';
import 'settings_service.dart';

enum ReminderKind { hearing, task }

enum ReminderPermissionState { enabled, denied, unavailable }

class ReminderNotification {
  const ReminderNotification({
    required this.notificationId,
    required this.kind,
    required this.recordId,
    required this.scheduledFor,
    required this.leadMinutes,
    required this.title,
    required this.body,
  });

  final int notificationId;
  final ReminderKind kind;
  final int recordId;
  final DateTime scheduledFor;
  final int leadMinutes;
  final String title;
  final String body;

  Map<String, Object?> get payload => {'kind': kind.name, 'recordId': recordId};

  Map<String, Object?> toScheduleRow(DateTime now) => {
    'kind': kind.name,
    'recordId': recordId,
    'scheduledFor': scheduledFor.toUtc().toIso8601String(),
    'leadMinutes': leadMinutes,
    'notificationId': notificationId,
    'createdAt': now.toUtc().toIso8601String(),
    'updatedAt': now.toUtc().toIso8601String(),
  };
}

class ReminderSyncResult {
  const ReminderSyncResult({
    required this.permission,
    this.scheduled = 0,
    this.cancelled = 0,
    this.failed = 0,
  });

  final ReminderPermissionState permission;
  final int scheduled;
  final int cancelled;
  final int failed;

  bool get hasFailures => failed > 0;
}

abstract class ReminderNotificationGateway {
  Future<void> initialize();

  Future<ReminderPermissionState> permissionState();

  Future<bool> requestPermission();

  Future<void> schedule(ReminderNotification notification);

  Future<void> cancel(int notificationId);
}

/// Optional reconciliation with the native pending queue after initial repair.
abstract interface class PendingReminderSource {
  Future<Set<int>> matchingPending(List<ReminderNotification> desired);
}

class ReminderPlanner {
  static const hearingNotificationOffset = 1000000;
  static const taskNotificationOffset = 2000000;
  static const defaultReminderHour = 9;

  // Retain existing IDs for small records. Larger keys and diary entries
  // share a bounded overflow range, with collisions resolved by the planner.
  static int notificationIdFor(ReminderKind kind, int recordId) {
    if (recordId >= 1000000) {
      return 3000000 + (recordId % 700000000) * 3 + kind.index;
    }
    return (kind == ReminderKind.hearing
            ? hearingNotificationOffset
            : taskNotificationOffset) +
        recordId;
  }

  static DateTime? parseReminderDate(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    if (text.isEmpty) return null;

    final slash = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
    if (slash != null) {
      final day = int.parse(slash.group(1)!);
      final month = int.parse(slash.group(2)!);
      final year = int.parse(slash.group(3)!);
      final parsed = DateTime(year, month, day, defaultReminderHour);
      if (parsed.day != day || parsed.month != month || parsed.year != year) {
        return null;
      }
      return parsed;
    }

    final dateOnly = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    if (dateOnly != null) {
      final year = int.parse(dateOnly.group(1)!);
      final month = int.parse(dateOnly.group(2)!);
      final day = int.parse(dateOnly.group(3)!);
      final parsed = DateTime(year, month, day, defaultReminderHour);
      if (parsed.day != day || parsed.month != month || parsed.year != year) {
        return null;
      }
      return parsed;
    }

    // DateTime.tryParse normalizes impossible dates and times.
    final stamp = RegExp(
      r'^(\d{4}-\d{2}-\d{2})[T ](?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d+)?)?(?:Z|[+-](?:[01]\d|2[0-3]):?[0-5]\d)?$',
    ).firstMatch(text);
    if (stamp == null || parseReminderDate(stamp.group(1)) == null) return null;
    final parsed = DateTime.tryParse(text);
    if (parsed == null) return null;
    return parsed.isUtc ? parsed.toLocal() : parsed;
  }

  static List<ReminderNotification> plan({
    required List<Map<String, dynamic>> cases,
    required List<Map<String, dynamic>> tasks,
    required AppSettings settings,
    required DateTime now,
  }) {
    final planned = <int, ReminderNotification>{};

    int allocate(int candidate) {
      while (planned.containsKey(candidate)) {
        candidate = candidate == 0x7fffffff ? 3000000 : candidate + 1;
      }
      return candidate;
    }

    final seen = <(ReminderKind, int, DateTime)>{};
    if (settings.hearingReminders) {
      for (final row in cases) {
        if (row['archivedAt'] != null) continue;
        final status = (row['status']?.toString() ?? '').trim().toLowerCase();
        if (status == 'disposed') continue;
        final recordId = row['id'];
        if (recordId is! int || recordId <= 0) continue;
        final hearingDate = parseReminderDate(row['hearingDate']);
        if (hearingDate == null) continue;
        final scheduled = hearingDate.subtract(
          Duration(minutes: settings.reminderLeadMinutes),
        );
        if (!scheduled.isAfter(now)) continue;
        if (!seen.add((ReminderKind.hearing, recordId, hearingDate))) continue;
        final diaryId = row['diaryEntryId'];
        final id = allocate(
          diaryId is int
              ? 3000002 + (diaryId % 700000000) * 3
              : notificationIdFor(ReminderKind.hearing, recordId),
        );
        final caseNumber = (row['caseNumber']?.toString() ?? '').trim();
        final courtName = (row['courtName']?.toString() ?? '').trim();
        final title = settings.hideNotificationDetails
            ? 'VakilDesk reminder'
            : 'Hearing reminder';
        final body = settings.hideNotificationDetails
            ? 'A hearing reminder is due. Open VakilDesk to review.'
            : [
                if (caseNumber.isNotEmpty) 'Case $caseNumber',
                if (courtName.isNotEmpty) 'at $courtName',
              ].join(' ').trim().isEmpty
            ? 'A hearing reminder is due. Open VakilDesk to review.'
            : [
                if (caseNumber.isNotEmpty) 'Case $caseNumber',
                if (courtName.isNotEmpty) 'at $courtName',
              ].join(' ');
        planned[id] = ReminderNotification(
          notificationId: id,
          kind: ReminderKind.hearing,
          recordId: recordId,
          scheduledFor: scheduled,
          leadMinutes: settings.reminderLeadMinutes,
          title: title,
          body: body,
        );
      }
    }

    if (settings.taskReminders) {
      for (final row in tasks) {
        final status = (row['status']?.toString() ?? '').trim().toLowerCase();
        if (status != 'pending') continue;
        if (row['caseArchivedAt'] != null) continue;
        final caseStatus = (row['caseStatus']?.toString() ?? '')
            .trim()
            .toLowerCase();
        if (caseStatus == 'disposed') continue;
        final recordId = row['id'];
        if (recordId is! int || recordId <= 0) continue;
        final dueDate = parseReminderDate(row['dueDate']);
        if (dueDate == null) continue;
        final scheduled = dueDate.subtract(
          Duration(minutes: settings.reminderLeadMinutes),
        );
        if (!scheduled.isAfter(now)) continue;
        if (!seen.add((ReminderKind.task, recordId, dueDate))) continue;
        final id = allocate(notificationIdFor(ReminderKind.task, recordId));
        final taskTitle = (row['title']?.toString() ?? '').trim();
        final caseNumber = (row['caseNumber']?.toString() ?? '').trim();
        final title = settings.hideNotificationDetails
            ? 'VakilDesk reminder'
            : 'Task deadline reminder';
        final body = settings.hideNotificationDetails
            ? 'A task reminder is due. Open VakilDesk to review.'
            : [
                if (taskTitle.isNotEmpty) taskTitle,
                if (caseNumber.isNotEmpty) 'Case $caseNumber',
              ].isNotEmpty
            ? [
                if (taskTitle.isNotEmpty) taskTitle,
                if (caseNumber.isNotEmpty) 'Case $caseNumber',
              ].join(' · ')
            : 'A task reminder is due. Open VakilDesk to review.';
        planned[id] = ReminderNotification(
          notificationId: id,
          kind: ReminderKind.task,
          recordId: recordId,
          scheduledFor: scheduled,
          leadMinutes: settings.reminderLeadMinutes,
          title: title,
          body: body,
        );
      }
    }

    final result = planned.values.toList()
      ..sort((a, b) => a.notificationId.compareTo(b.notificationId));
    return result;
  }
}

class ReminderScheduler {
  ReminderScheduler({
    Future<Database> Function()? databaseProvider,
    SettingsService? settingsService,
    ReminderNotificationGateway? gateway,
    DateTime Function()? clock,
  }) : _databaseProvider =
           databaseProvider ?? (() => DatabaseHelper.instance.database),
       _settingsService =
           settingsService ??
           (databaseProvider == null
               ? SettingsService.instance
               : SettingsService(databaseProvider: databaseProvider)),
       _gateway = gateway ?? FlutterReminderGateway(),
       _clock = clock ?? DateTime.now;

  static final ReminderScheduler instance = ReminderScheduler();

  final Future<Database> Function() _databaseProvider;
  final SettingsService _settingsService;
  final ReminderNotificationGateway _gateway;
  final DateTime Function() _clock;
  bool _initialized = false;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await _gateway.initialize();
    _initialized = true;
  }

  bool _reconciled = false;
  Future<void> _tail = Future.value();

  Future<ReminderSyncResult> _serialize(
    Future<ReminderSyncResult> Function() work,
  ) {
    final result = _tail.then((_) => work());
    // Pass errors to the caller without poisoning future retries.
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<ReminderSyncResult> syncAll({bool requestPermission = false}) =>
      _serialize(() => _sync(requestPermission));

  Future<ReminderSyncResult> _sync(bool requestPermission) async {
    ReminderPermissionState permission;
    try {
      await _ensureInitialized();
      if (requestPermission) {
        final granted = await _gateway.requestPermission();
        permission = granted
            ? ReminderPermissionState.enabled
            : ReminderPermissionState.denied;
        if (permission != ReminderPermissionState.enabled) {
          permission = await _gateway.permissionState();
        }
      } else {
        permission = await _gateway.permissionState();
      }
    } catch (_) {
      permission = ReminderPermissionState.unavailable;
    }

    // Take a fresh snapshot after any permission dialog.
    final settings = await _settingsService.load();
    final db = await _databaseProvider();
    final now = _clock();
    final snapshot = await db.transaction(
      (txn) async => (
        cases: await txn.query(
          'cases',
          columns: [
            'id',
            'caseNumber',
            'courtName',
            'hearingDate',
            'status',
            'archivedAt',
          ],
          orderBy: 'id',
        ),
        diary: await txn.query(
          'diary_entries',
          columns: ['id', 'caseId', 'hearingDate'],
          where: 'hearingDate IS NOT NULL',
          orderBy: 'id',
        ),
        tasks: await txn.rawQuery('''
        SELECT tasks.id, tasks.title, tasks.dueDate, tasks.status,
               cases.caseNumber, cases.status AS caseStatus,
               cases.archivedAt AS caseArchivedAt
        FROM tasks INNER JOIN cases ON tasks.caseId = cases.id ORDER BY tasks.id
      '''),
      ),
      exclusive: false,
    );
    final desired = ReminderPlanner.plan(
      cases: HearingScheduleService.build(
        cases: snapshot.cases,
        diary: snapshot.diary,
        referenceDate: now,
      ),
      tasks: snapshot.tasks,
      settings: settings,
      now: now,
    );
    final oldRows = await db.query('reminder_schedules');
    final oldById = <int, Map<String, Object?>>{
      for (final row in oldRows)
        if (row['notificationId'] is int) row['notificationId']! as int: row,
    };
    final desiredById = {for (final item in desired) item.notificationId: item};

    var cancelled = 0;
    var scheduled = 0;
    var failed = 0;

    Future<void> cancelAndRemove(Map<String, Object?> row) async {
      final id = row['notificationId']! as int;
      try {
        await _gateway.cancel(id);
        await db.delete(
          'reminder_schedules',
          where: 'notificationId = ?',
          whereArgs: [id],
        );
        cancelled++;
      } catch (_) {
        failed++;
      }
    }

    for (final row in oldRows) {
      final id = row['notificationId']! as int;
      if (!desiredById.containsKey(id)) {
        await cancelAndRemove(row);
      }
    }

    if (permission != ReminderPermissionState.enabled) {
      for (final row in oldRows) {
        final id = row['notificationId']! as int;
        if (desiredById.containsKey(id)) {
          await cancelAndRemove(row);
        }
      }
      return ReminderSyncResult(
        permission: permission,
        cancelled: cancelled,
        failed: failed,
      );
    }

    var matching = <int>{};
    if (_gateway case final PendingReminderSource source when _reconciled) {
      try {
        matching = await source.matchingPending(desired);
      } catch (_) {
        // A missing native snapshot requires a complete rebuild.
      }
    }
    for (final item in desired) {
      final previous = oldById[item.notificationId];
      if (previous != null &&
          matching.contains(item.notificationId) &&
          previous['kind'] == item.kind.name &&
          previous['recordId'] == item.recordId &&
          previous['leadMinutes'] == item.leadMinutes &&
          previous['scheduledFor'] ==
              item.scheduledFor.toUtc().toIso8601String()) {
        continue;
      }
      if (previous != null) {
        final before = failed;
        await cancelAndRemove(previous);
        if (failed != before) continue;
      }

      // Record intent first. If the process dies during scheduling we can
      // still cancel this ID even when its source record has since gone.
      final row = item.toScheduleRow(now);
      try {
        await db.insert('reminder_schedules', row);
      } catch (_) {
        failed++;
        continue;
      }
      try {
        await _gateway.schedule(item);
        scheduled++;
      } catch (_) {
        failed++;
        await cancelAndRemove(row);
      }
    }

    _reconciled = failed == 0;
    return ReminderSyncResult(
      permission: permission,
      scheduled: scheduled,
      cancelled: cancelled,
      failed: failed,
    );
  }

  Future<ReminderSyncResult> cancelAllScheduled() => _serialize(_cancelAll);

  Future<ReminderSyncResult> _cancelAll() async {
    final db = await _databaseProvider();
    final rows = await db.query('reminder_schedules');
    var cancelled = 0;
    var failed = 0;
    try {
      await _ensureInitialized();
    } catch (_) {
      return ReminderSyncResult(
        permission: ReminderPermissionState.unavailable,
        failed: rows.length,
      );
    }
    for (final row in rows) {
      final id = row['notificationId']! as int;
      try {
        await _gateway.cancel(id);
        await db.delete(
          'reminder_schedules',
          where: 'notificationId = ?',
          whereArgs: [id],
        );
        cancelled++;
      } catch (_) {
        failed++;
      }
    }
    return ReminderSyncResult(
      permission: ReminderPermissionState.enabled,
      cancelled: cancelled,
      failed: failed,
    );
  }
}

Future<ReminderSyncResult?> safeSyncLocalReminders({
  bool requestPermission = false,
}) async {
  try {
    return await ReminderScheduler.instance.syncAll(
      requestPermission: requestPermission,
    );
  } catch (_) {
    return null;
  }
}
