import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vakildesk/reminder_notifications.dart';
import 'package:vakildesk/reminder_scheduling.dart';
import 'package:vakildesk/settings_service.dart';

import 'diary_migration/test_database.dart';

class _FakeReminderGateway implements ReminderNotificationGateway {
  ReminderPermissionState state = ReminderPermissionState.enabled;
  bool grantOnRequest = true;
  bool requestResult = true;
  bool throwOnInitialize = false;
  bool throwOnSchedule = false;
  bool failCancel = false;
  int initializeCalls = 0;
  int permissionCalls = 0;
  int requestCalls = 0;
  final List<ReminderNotification> scheduled = [];
  final List<int> cancelled = [];
  final Map<int, ReminderNotification> active = {};

  @override
  Future<void> initialize() async {
    initializeCalls++;
    if (throwOnInitialize) throw StateError('unavailable');
  }

  @override
  Future<ReminderPermissionState> permissionState() async {
    permissionCalls++;
    return state;
  }

  @override
  Future<bool> requestPermission() async {
    requestCalls++;
    if (grantOnRequest) state = ReminderPermissionState.enabled;
    return requestResult;
  }

  @override
  Future<void> schedule(ReminderNotification notification) async {
    if (throwOnSchedule) throw StateError('schedule failed');
    scheduled.add(notification);
    active[notification.notificationId] = notification;
  }

  @override
  Future<void> cancel(int notificationId) async {
    if (failCancel) throw StateError('cannot cancel');
    cancelled.add(notificationId);
    active.remove(notificationId);
  }
}

class _PendingGateway extends _FakeReminderGateway
    implements PendingReminderSource {
  @override
  Future<Set<int>> matchingPending(
    List<ReminderNotification> desired,
  ) async => {
    for (final item in desired)
      if (active[item.notificationId]?.body == item.body) item.notificationId,
  };
}

void main() {
  setUpAll(initializeDiaryTestDatabase);

  test('tap destinations accept only an exact local list payload', () {
    expect(
      reminderDestination('{"kind":"hearing","recordId":1}'),
      ReminderKind.hearing,
    );
    expect(
      reminderDestination('{"kind":"task","recordId":4}'),
      ReminderKind.task,
    );
    for (final value in [
      null,
      'bad',
      '{}',
      '[]',
      '{"kind":"task","recordId":0}',
      '{"kind":"task","recordId":1,"route":"/edit"}',
      '{"kind":"payment","recordId":1}',
    ]) {
      expect(reminderDestination(value), isNull);
    }
  });

  group('ReminderPlanner', () {
    final now = DateTime(2026, 12, 1, 10, 0);

    test('parses supported date formats and rejects invalid dates', () {
      expect(
        ReminderPlanner.parseReminderDate('25/12/2026'),
        DateTime(2026, 12, 25, 9),
      );
      expect(
        ReminderPlanner.parseReminderDate('2026-12-25'),
        DateTime(2026, 12, 25, 9),
      );
      expect(
        ReminderPlanner.parseReminderDate('2026-12-25T14:30:00'),
        DateTime(2026, 12, 25, 14, 30),
      );
      expect(ReminderPlanner.parseReminderDate('31/02/2026'), isNull);
      expect(ReminderPlanner.parseReminderDate('2026-13-01'), isNull);
      expect(ReminderPlanner.parseReminderDate('2026-02-31T08:00:00'), isNull);
      expect(ReminderPlanner.parseReminderDate('2026-12-25T24:60:00'), isNull);
      expect(ReminderPlanner.parseReminderDate(''), isNull);
      expect(ReminderPlanner.parseReminderDate(null), isNull);
    });

    test('plans eligible hearing and task reminders with lead time', () {
      final planned = ReminderPlanner.plan(
        cases: [
          {
            'id': 7,
            'caseNumber': 'SYN-7/2026',
            'courtName': 'Synthetic Court',
            'hearingDate': '25/12/2026',
            'status': 'Pending',
            'archivedAt': null,
          },
          {
            'id': 8,
            'caseNumber': 'SYN-8/2026',
            'courtName': 'Synthetic Court',
            'hearingDate': '25/12/2026',
            'status': 'Disposed',
            'archivedAt': null,
          },
          {
            'id': 9,
            'caseNumber': 'SYN-9/2026',
            'courtName': 'Synthetic Court',
            'hearingDate': '25/12/2026',
            'status': 'Pending',
            'archivedAt': '2026-11-01T00:00:00.000Z',
          },
          {
            'id': 10,
            'caseNumber': 'SYN-10/2026',
            'courtName': 'Synthetic Court',
            'hearingDate': '31/02/2026',
            'status': 'Pending',
            'archivedAt': null,
          },
          {
            'id': 11,
            'caseNumber': 'SYN-11/2026',
            'courtName': 'Synthetic Court',
            'hearingDate': '01/12/2026',
            'status': 'Pending',
            'archivedAt': null,
          },
        ],
        tasks: [
          {
            'id': 3,
            'title': 'Synthetic filing',
            'dueDate': '2026-12-26',
            'status': 'Pending',
            'caseNumber': 'SYN-7/2026',
            'caseStatus': 'Pending',
            'caseArchivedAt': null,
          },
          {
            'id': 4,
            'title': 'Completed task',
            'dueDate': '2026-12-26',
            'status': 'Completed',
            'caseNumber': 'SYN-7/2026',
            'caseStatus': 'Pending',
            'caseArchivedAt': null,
          },
          {
            'id': 5,
            'title': 'Archived case task',
            'dueDate': '2026-12-26',
            'status': 'Pending',
            'caseNumber': 'SYN-9/2026',
            'caseStatus': 'Pending',
            'caseArchivedAt': '2026-11-01T00:00:00.000Z',
          },
        ],
        settings: const AppSettings(reminderLeadMinutes: 60),
        now: now,
      );

      expect(planned.map((item) => item.notificationId), [1000007, 2000003]);
      final hearing = planned.singleWhere(
        (item) => item.kind == ReminderKind.hearing,
      );
      expect(
        hearing.scheduledFor.toUtc(),
        DateTime(2026, 12, 25, 8, 0).toUtc(),
      );
      expect(hearing.leadMinutes, 60);
      expect(hearing.payload, {'kind': 'hearing', 'recordId': 7});
      final task = planned.singleWhere(
        (item) => item.kind == ReminderKind.task,
      );
      expect(task.scheduledFor.toUtc(), DateTime(2026, 12, 26, 8, 0).toUtc());
      expect(task.payload, {'kind': 'task', 'recordId': 3});
    });

    test('large SQLite keys cannot overwrite another Android reminder', () {
      final planned = ReminderPlanner.plan(
        cases: [
          for (final id in [1000003, 701000003, 9223372036854775807])
            {'id': id, 'hearingDate': '25/12/2026'},
        ],
        tasks: [
          {'id': 3, 'status': 'Pending', 'dueDate': '2026-12-25'},
        ],
        settings: const AppSettings(),
        now: now,
      );
      expect(planned.map((e) => e.notificationId).toSet(), hasLength(4));
      expect(
        planned.map((e) => e.notificationId),
        everyElement(inInclusiveRange(1, 2147483647)),
      );
    });

    test('default notification text hides case and task details', () {
      final planned = ReminderPlanner.plan(
        cases: [
          {
            'id': 7,
            'caseNumber': 'SYN-7/2026',
            'courtName': 'Synthetic Court',
            'hearingDate': '25/12/2026',
            'status': 'Pending',
            'archivedAt': null,
          },
        ],
        tasks: [
          {
            'id': 3,
            'title': 'Sensitive synthetic title',
            'dueDate': '2026-12-26',
            'status': 'Pending',
            'caseNumber': 'SYN-7/2026',
            'caseStatus': 'Pending',
            'caseArchivedAt': null,
          },
        ],
        settings: const AppSettings(hideNotificationDetails: true),
        now: now,
      );
      expect(planned, hasLength(2));
      for (final item in planned) {
        expect(item.title, 'VakilDesk reminder');
        expect(item.body, isNot(contains('SYN-7/2026')));
        expect(item.body, isNot(contains('Synthetic Court')));
        expect(item.body, isNot(contains('Sensitive synthetic title')));
        expect(item.body, contains('Open VakilDesk'));
      }
    });

    test(
      'visible detail mode shows case metadata but no client or chunk data',
      () {
        final planned = ReminderPlanner.plan(
          cases: [
            {
              'id': 7,
              'caseNumber': 'SYN-7/2026',
              'clientName': 'Sensitive Client',
              'courtName': 'Synthetic Court',
              'hearingDate': '25/12/2026',
              'status': 'Pending',
              'archivedAt': null,
            },
          ],
          tasks: [
            {
              'id': 3,
              'title': 'Synthetic filing',
              'dueDate': '2026-12-26',
              'status': 'Pending',
              'caseNumber': 'SYN-7/2026',
              'clientName': 'Sensitive Client',
              'caseStatus': 'Pending',
              'caseArchivedAt': null,
            },
          ],
          settings: const AppSettings(hideNotificationDetails: false),
          now: now,
        );
        final hearing = planned.singleWhere(
          (item) => item.kind == ReminderKind.hearing,
        );
        expect(hearing.title, 'Hearing reminder');
        expect(hearing.body, contains('SYN-7/2026'));
        expect(hearing.body, contains('Synthetic Court'));
        expect(hearing.body, isNot(contains('Sensitive Client')));
        final task = planned.singleWhere(
          (item) => item.kind == ReminderKind.task,
        );
        expect(task.title, 'Task deadline reminder');
        expect(task.body, contains('Synthetic filing'));
        expect(task.body, contains('SYN-7/2026'));
        expect(task.body, isNot(contains('Sensitive Client')));
      },
    );

    test('disabled channels and lead-day windows behave correctly', () {
      final cases = [
        {
          'id': 1,
          'caseNumber': 'SYN-1/2026',
          'courtName': 'Synthetic Court',
          'hearingDate': '26/12/2026',
          'status': 'Pending',
          'archivedAt': null,
        },
      ];
      expect(
        ReminderPlanner.plan(
          cases: cases,
          tasks: const [],
          settings: const AppSettings(
            hearingReminders: false,
            reminderLeadMinutes: 60,
          ),
          now: now,
        ),
        isEmpty,
      );
      final dayBefore = ReminderPlanner.plan(
        cases: cases,
        tasks: const [],
        settings: const AppSettings(reminderLeadMinutes: 1440),
        now: now,
      );
      expect(
        dayBefore.single.scheduledFor.toUtc(),
        DateTime(2026, 12, 25, 9, 0).toUtc(),
      );
    });
  });

  group('ReminderScheduler', () {
    late Directory directory;
    late Database db;
    late SettingsService settings;
    late _FakeReminderGateway gateway;
    late ReminderScheduler scheduler;
    final now = DateTime(2026, 12, 1, 10, 0);

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('master_a1_reminders_');
      db = await openSyntheticDatabase(
        directory,
        version: 14,
        fileName: 'synthetic_v14.db',
      );
      settings = SettingsService(databaseProvider: () async => db);
      gateway = _FakeReminderGateway();
      scheduler = ReminderScheduler(
        databaseProvider: () async => db,
        settingsService: settings,
        gateway: gateway,
        clock: () => now,
      );
    });

    tearDown(() async {
      await db.close();
      if (await directory.exists()) await directory.delete(recursive: true);
    });

    Future<int> addCase({
      String hearingDate = '25/12/2026',
      String status = 'Pending',
      String? archivedAt,
    }) => db.insert('cases', {
      'caseNumber': 'SCHED-${DateTime.now().microsecondsSinceEpoch}/2026',
      'clientName': 'Synthetic Client',
      'courtName': 'Synthetic Court',
      'hearingDate': hearingDate,
      'status': status,
      'archivedAt': archivedAt,
    });

    Future<int> addTask(int caseId, {String dueDate = '2026-12-26'}) =>
        db.insert('tasks', {
          'caseId': caseId,
          'title': 'Scheduled synthetic task',
          'description': '',
          'dueDate': dueDate,
          'priority': 'Medium',
          'status': 'Pending',
          'createdAt': '2026-12-01T00:00:00.000Z',
          'completedAt': null,
        });

    test(
      'diary dates deduplicate by case and day and survive restart',
      () async {
        final id = await addCase();
        for (final (index, date) in [
          '2026-12-25',
          '2026-12-28',
          '2026-12-28',
        ].indexed) {
          await db.insert('diary_entries', {
            'caseId': id,
            'entryIndex': index,
            'sourceFingerprint': 'a' * 64,
            'createdAt': now.toIso8601String(),
            'hearingDate': date,
          });
        }
        await Future.wait([scheduler.syncAll(), scheduler.syncAll()]);
        expect(gateway.active.length, 2);
        expect(
          gateway.active.values.map((e) => e.scheduledFor.day),
          unorderedEquals([25, 28]),
        );
        expect(await db.query('reminder_schedules'), hasLength(2));
        gateway.active.clear();
        final restarted = ReminderScheduler(
          databaseProvider: () async => db,
          gateway: gateway,
          clock: () => now,
        );
        await restarted.syncAll();
        expect(gateway.active.length, 2);
        await db.delete('diary_entries');
        await restarted.syncAll();
        expect(gateway.active.keys, [1000000 + id]);
      },
    );

    test(
      'failed cancellation after deletion stays tracked until retry',
      () async {
        final id = await addCase(hearingDate: '');
        await addTask(id);
        await scheduler.syncAll();
        await db.delete('tasks');
        gateway.failCancel = true;
        expect((await scheduler.syncAll()).failed, 1);
        expect(await db.query('reminder_schedules'), hasLength(1));
        gateway.failCancel = false;
        expect((await scheduler.syncAll()).cancelled, 1);
        expect(gateway.active, isEmpty);
        expect(await db.query('reminder_schedules'), isEmpty);
      },
    );

    test('metadata write failure prevents orphan platform alarms', () async {
      await addCase();
      await db.execute(
        "CREATE TRIGGER fail_write BEFORE INSERT ON reminder_schedules BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END",
      );
      expect((await scheduler.syncAll()).failed, 1);
      expect(gateway.scheduled, isEmpty);
      await db.execute('DROP TRIGGER fail_write');
      expect((await scheduler.syncAll()).scheduled, 1);
    });

    test(
      'verified pending reminders stay in place unless time or privacy changes',
      () async {
        final platform = _PendingGateway();
        final engine = ReminderScheduler(
          databaseProvider: () async => db,
          gateway: platform,
          clock: () => now,
        );
        await addCase();
        await engine.syncAll();
        await engine.syncAll();
        expect(platform.scheduled, hasLength(1));
        await settings.save(const AppSettings(hideNotificationDetails: false));
        await engine.syncAll();
        expect(platform.scheduled, hasLength(2));
        await db.update('cases', {'hearingDate': '27/12/2026'});
        await engine.syncAll();
        expect(platform.scheduled, hasLength(3));
        expect(platform.active.values.single.scheduledFor.day, 27);
      },
    );

    test('schedules eligible records and stores metadata', () async {
      final caseId = await addCase();
      final taskId = await addTask(caseId);
      final result = await scheduler.syncAll();

      expect(result.permission, ReminderPermissionState.enabled);
      expect(result.scheduled, 2);
      expect(result.failed, 0);
      expect(gateway.initializeCalls, 1);
      expect(gateway.active.keys, [1000000 + caseId, 2000000 + taskId]);
      expect(gateway.active[1000000 + caseId]!.title, 'VakilDesk reminder');

      final rows = await db.query(
        'reminder_schedules',
        orderBy: 'notificationId',
      );
      expect(rows, hasLength(2));
      expect(rows.first['kind'], 'hearing');
      expect(rows.first['recordId'], caseId);
      expect(rows.first['leadMinutes'], 60);
      expect(
        rows.first['scheduledFor'],
        DateTime(2026, 12, 25, 8, 0).toUtc().toIso8601String(),
      );
      expect(rows.last['kind'], 'task');
      expect(rows.last['recordId'], taskId);
    });

    test('reschedules changed dates and lead time in place', () async {
      final caseId = await addCase();
      final taskId = await addTask(caseId);
      await scheduler.syncAll();
      expect(gateway.scheduled, hasLength(2));

      await settings.save(const AppSettings(reminderLeadMinutes: 15));
      await db.update(
        'tasks',
        {'dueDate': '2026-12-27'},
        where: 'id = ?',
        whereArgs: [taskId],
      );
      final second = await scheduler.syncAll();

      expect(second.permission, ReminderPermissionState.enabled);
      expect(second.scheduled, 2);
      expect(second.cancelled, 2);
      expect(gateway.scheduled, hasLength(4));
      expect(
        gateway.cancelled,
        containsAll([1000000 + caseId, 2000000 + taskId]),
      );
      expect((await db.query('reminder_schedules')), hasLength(2));
      final taskRow = (await db.query(
        'reminder_schedules',
        where: 'notificationId = ?',
        whereArgs: [2000000 + taskId],
      )).single;
      expect(taskRow['leadMinutes'], 15);
      expect(
        taskRow['scheduledFor'],
        DateTime(2026, 12, 27, 8, 45).toUtc().toIso8601String(),
      );
      expect(
        gateway.active[2000000 + taskId]!.scheduledFor.toUtc(),
        DateTime(2026, 12, 27, 8, 45).toUtc(),
      );
    });

    test('cancels reminders when tasks and cases leave the schedule', () async {
      final caseId = await addCase();
      final taskId = await addTask(caseId);
      await scheduler.syncAll();

      await db.update(
        'tasks',
        {'status': 'Completed'},
        where: 'id = ?',
        whereArgs: [taskId],
      );
      final afterTask = await scheduler.syncAll();
      expect(afterTask.cancelled, 2);
      expect(afterTask.scheduled, 1);
      expect(gateway.active.keys, [1000000 + caseId]);
      expect((await db.query('reminder_schedules')).map((row) => row['kind']), [
        'hearing',
      ]);

      await db.update(
        'cases',
        {'archivedAt': '2026-12-02T00:00:00.000Z'},
        where: 'id = ?',
        whereArgs: [caseId],
      );
      final afterCase = await scheduler.syncAll();
      expect(afterCase.cancelled, 1);
      expect(gateway.active, isEmpty);
      expect(await db.query('reminder_schedules'), isEmpty);
    });

    test('disabling reminder settings removes existing schedules', () async {
      final caseId = await addCase();
      await addTask(caseId);
      await scheduler.syncAll();
      expect(gateway.active, hasLength(2));

      await settings.save(
        const AppSettings(hearingReminders: false, taskReminders: false),
      );
      final result = await scheduler.syncAll();
      expect(result.cancelled, 2);
      expect(gateway.active, isEmpty);
      expect(await db.query('reminder_schedules'), isEmpty);
    });

    test(
      'permission denial is reported and clears existing schedules',
      () async {
        final caseId = await addCase();
        await scheduler.syncAll();
        expect(gateway.active, hasLength(1));

        gateway.state = ReminderPermissionState.denied;
        final denied = await scheduler.syncAll();
        expect(denied.permission, ReminderPermissionState.denied);
        expect(denied.scheduled, 0);
        expect(gateway.active, isEmpty);
        expect(await db.query('reminder_schedules'), isEmpty);

        gateway.requestResult = false;
        gateway.grantOnRequest = false;
        final requestDenied = await scheduler.syncAll(requestPermission: true);
        expect(requestDenied.permission, ReminderPermissionState.denied);
        expect(gateway.requestCalls, 1);
        expect(gateway.active, isEmpty);

        gateway.requestResult = true;
        gateway.grantOnRequest = true;
        final granted = await scheduler.syncAll(requestPermission: true);
        expect(granted.permission, ReminderPermissionState.enabled);
        expect(granted.scheduled, 1);
        expect(gateway.active.keys, [1000000 + caseId]);
      },
    );

    test(
      'unavailable gateway and schedule failures do not crash sync',
      () async {
        final caseId = await addCase();
        gateway.throwOnInitialize = true;
        final unavailable = await scheduler.syncAll();
        expect(unavailable.permission, ReminderPermissionState.unavailable);
        expect(unavailable.scheduled, 0);
        expect(await db.query('reminder_schedules'), isEmpty);

        gateway.throwOnInitialize = false;
        gateway.throwOnSchedule = true;
        final failed = await scheduler.syncAll();
        expect(failed.permission, ReminderPermissionState.enabled);
        expect(failed.scheduled, 0);
        expect(failed.failed, 1);
        expect(await db.query('reminder_schedules'), isEmpty);

        gateway.throwOnSchedule = false;
        final recovered = await scheduler.syncAll();
        expect(recovered.scheduled, 1);
        expect(gateway.active.keys, [1000000 + caseId]);
      },
    );
  });

  group('ReminderTimeZone', () {
    test('uses IANA zones and keeps the same instant', () {
      final instant = DateTime.utc(2026, 12, 25, 3, 30);
      final kolkata = ReminderTimeZone.resolve(
        instant,
        timeZoneId: 'Asia/Kolkata',
      );
      expect(kolkata.location.name, 'Asia/Kolkata');
      expect(kolkata.year, 2026);
      expect(kolkata.month, 12);
      expect(kolkata.day, 25);
      expect(kolkata.hour, 9);
      expect(kolkata.minute, 0);
      expect(kolkata.timeZoneOffset, const Duration(hours: 5, minutes: 30));
      expect(kolkata.millisecondsSinceEpoch, instant.millisecondsSinceEpoch);

      final winter = ReminderTimeZone.resolve(
        DateTime.utc(2026, 12, 25, 3, 30),
        timeZoneId: 'America/New_York',
      );
      expect(winter.hour, 22);
      expect(winter.day, 24);
      expect(winter.timeZoneOffset, const Duration(hours: -5));

      final summer = ReminderTimeZone.resolve(
        DateTime.utc(2026, 7, 1, 12, 0),
        timeZoneId: 'America/New_York',
      );
      expect(summer.hour, 8);
      expect(summer.timeZoneOffset, const Duration(hours: -4));
    });

    test('falls back to a fixed offset zone for an unknown zone id', () {
      final instant = DateTime.utc(2026, 12, 25, 3, 30);
      final fallback = ReminderTimeZone.resolve(
        instant,
        timeZoneId: 'Invalid/Zone',
      );
      expect(fallback.millisecondsSinceEpoch, instant.millisecondsSinceEpoch);
      expect(fallback.timeZoneOffset, instant.toLocal().timeZoneOffset);
      expect(
        fallback.location.name == 'UTC' ||
            RegExp(r'^[+-]\d{2}:\d{2}$').hasMatch(fallback.location.name),
        isTrue,
      );
    });
  });
}
