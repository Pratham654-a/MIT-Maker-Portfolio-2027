import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/hearing_schedule_service.dart';

import 'diary_migration/test_database.dart';

import 'package:vakildesk/hearing_preparation_service.dart';

void main() {
  final service = HearingPreparationService.instance;
  final today = DateTime(2026, 12, 9);

  test('Client 360 combines dates within one client and keeps canonical navigation', () async {
    initializeDiaryTestDatabase();
    final root = await Directory.systemTemp.createTemp('master_a_calendar_');
    final db = await openSyntheticDatabase(root);
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    for (final id in [1, 2]) {
      await db.insert('clients', {'id': id, 'name': 'Fixture $id'});
      await db.insert('cases', {
        'id': id,
        'clientId': id,
        'clientName': 'Fixture $id',
        'caseNumber': '104',
        'courtName': 'Synthetic',
        'hearingDate': '13/12/2026',
      });
      for (final day in [8, 9, 13]) {
        await db.insert('diary_entries', {
          'caseId': id,
          'hearingDate': '2026-12-${day.toString().padLeft(2, "0")}',
          'entryIndex': day,
          'sourceFingerprint': '$id' * 64,
          'createdAt': '2026-11-30',
        });
      }
    }
    final events = await HearingScheduleService.clientCalendar(db, 1, today);
    expect(events.map((e) => e['hearingDate']), ['2026-12-09', '13/12/2026']);
    expect(events.first['canonicalCase']['hearingDate'], '13/12/2026');
    expect(events.every((e) => e['clientId'] == 1), isTrue);
  });

  String classify(dynamic date) {
    return service.classifyHearing(date, referenceDate: today);
  }

  bool include(
    dynamic date, {
    bool archived = false,
    String status = 'Ongoing',
  }) {
    return service.shouldIncludeInSchedule({
      'hearingDate': date,
      'status': status,
      'archivedAt': archived ? '2026-12-08' : null,
    }, referenceDate: today);
  }

  group('Hearing schedule classification', () {
    test('01 - Today hearing', () {
      expect(classify('09/12/2026'), 'Today');
    });

    test('02 - Upcoming hearing', () {
      expect(classify('10/12/2026'), 'Upcoming');
    });

    test('03 - Past hearing', () {
      expect(classify('08/12/2026'), 'Past');
    });

    test('04 - ISO hearing date', () {
      expect(classify('2026-12-09'), 'Today');
    });

    test('05 - Missing hearing date', () {
      expect(classify(null), 'Needs Review');
    });

    test('06 - Empty hearing date', () {
      expect(classify(''), 'Needs Review');
    });

    test('07 - Invalid hearing date', () {
      expect(classify('31/02/2026'), 'Needs Review');
    });
  });

  group('Hearing schedule safety', () {
    test('08 - Active today hearing remains visible', () {
      expect(include('09/12/2026'), isTrue);
    });

    test('09 - Active upcoming hearing remains visible', () {
      expect(include('10/12/2026'), isTrue);
    });

    test('10 - Active past hearing remains visible', () {
      expect(include('08/12/2026'), isTrue);
    });

    test('11 - Archived today hearing remains visible', () {
      expect(include('09/12/2026', archived: true), isTrue);
    });

    test('12 - Archived upcoming hearing remains visible', () {
      expect(include('10/12/2026', archived: true), isTrue);
    });

    test('13 - Archived past hearing is excluded', () {
      expect(include('08/12/2026', archived: true), isFalse);
    });

    test('14 - Archived missing date remains visible', () {
      expect(include(null, archived: true), isTrue);
    });

    test('15 - Archived invalid date remains visible', () {
      expect(include('invalid', archived: true), isTrue);
    });

    test('16 - Disposed case is excluded', () {
      expect(include('10/12/2026', status: 'Disposed'), isFalse);
    });
  });
}
