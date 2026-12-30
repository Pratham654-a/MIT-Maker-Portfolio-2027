import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:vakildesk/voice/vakildesk_voice_service.dart';

import '../diary_migration/test_database.dart';

void main() {
  late Database db;
  late Directory root;
  late DateTime now;
  late VakilDeskVoiceService service;
  const command = '/task create due tomorrow case OS/17/2024 Review A-B';
  Future<TaskReview> prepare() async =>
      await service.review(command) as TaskReview;
  Future<TaskDecision> accept(TaskReview review) =>
      service.confirm(review, token: review.challenge.token, reply: 'होय');
  Future<int> addCase(String number) => db.insert('cases', {
    'caseNumber': number,
    'clientName': 'Fixture',
    'courtName': 'Test Court',
    'hearingDate': '2027-01-01',
  });

  setUpAll(initializeDiaryTestDatabase);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('synthetic_voice_');
    db = await openSyntheticDatabase(root);
    now = DateTime(2026, 12, 31, 23, 59, 30);
    service = VakilDeskVoiceService(db, clock: () => now);
    await addCase('O.S. १७/२०२४');
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  test(
    'all reads and proposal review leave every V13 table unchanged',
    () async {
      await seedV12Records(db);
      final before = await snapshotDatabase(db);
      for (final query in [
        '/case OS/17/2024',
        '/search fixture',
        '/tasks',
        '/hearing tomorrow case OS/17/2024',
      ]) {
        expect(
          (await service.review(query) as LocalResults).rows,
          hasLength(1),
          reason: query,
        );
      }
      final totals = await service.review('/payments') as PaymentTotals;
      expect(totals.balance.outstanding, 9000);
      expect(await service.review('/help'), isA<CommandHelp>());
      await prepare();
      expect(await snapshotDatabase(db), before);
    },
  );

  test('one concurrent approval wins, preserving reviewed local date across midnight', () async {
    final review = await prepare();
    expect(review.dueDate, '2027-01-01');
    now = now.add(const Duration(seconds: 45));
    expect(await Future.wait([accept(review), accept(review)]), [
      TaskDecision.created,
      TaskDecision.denied,
    ]);
    expect(await accept(review), TaskDecision.denied);
    final row = (await db.query('tasks')).single;
    expect(row['title'], 'Review A-B');
    expect(row['dueDate'], review.dueDate);
    expect(row['caseId'], review.caseId);
    expect(row['status'], 'Pending');
    expect(row['priority'], 'Medium');
    expect(await db.getVersion(), 13);
    await expectIntegrity(db);
  });

  test(
    'new reviews and foreign session reviews cannot authorize old actions',
    () async {
      final old = await prepare();
      final current = await prepare();
      expect(await accept(old), TaskDecision.denied);
      expect(
        await service.confirm(
          current,
          token: old.challenge.token,
          reply: 'yes',
        ),
        TaskDecision.denied,
      );
      expect(
        await VakilDeskVoiceService(db)
            .confirm(current, token: current.challenge.token, reply: 'yes'),
        TaskDecision.denied,
      );
      expect(
        await service.confirm(
          current,
          token: current.challenge.token,
          reply: 'no',
        ),
        TaskDecision.denied,
      );
      expect(await accept(current), TaskDecision.denied);
      expect(await db.query('tasks'), isEmpty);
    },
  );

  test(
    'a bare number cannot silently select among different case types',
    () async {
      await addCase('17/2024');
      await addCase('SYN-17/2024');
      final result = await service.review(
        '/task create case 17/2024 Review file',
      );
      expect((result as ReviewBlocked).issue, ReviewIssue.multipleMatches);
      final scoped = await service.review('/case SYN-17/2024') as LocalResults;
      expect(scoped.rows.single['caseNumber'], 'SYN-17/2024');
    },
  );

  test('expiry is exclusive', () async {
    final review = await prepare();
    now = review.challenge.expiresAt;
    expect(await accept(review), TaskDecision.expired);
    expect(await db.query('tasks'), isEmpty);
  });

  test(
    'duplicate number introduced after review blocks task and scoped reads',
    () async {
      final review = await prepare();
      await addCase('OS/17/2024');
      final before = await snapshotDatabase(db);
      expect(await accept(review), TaskDecision.caseChanged);
      for (final query in [
        command,
        '/case OS/17/2024',
        '/hearing week case OS/17/2024',
      ]) {
        expect(
          (await service.review(query) as ReviewBlocked).issue,
          ReviewIssue.multipleMatches,
        );
      }
      expect(await snapshotDatabase(db), before);
    },
  );

  test('changed case details require a new review', () async {
    final review = await prepare();
    await db.update('cases', {'clientName': 'Changed fixture'});
    expect(await accept(review), TaskDecision.caseChanged);
    expect(await accept(review), TaskDecision.denied);
    expect(await db.query('tasks'), isEmpty);
  });

  test(
    'missing, inactive and imprecise targets cannot create a challenge',
    () async {
      await db.update('cases', {'archivedAt': '2026-12-01'});
      for (final entry in {
        command: ReviewIssue.inactiveCase,
        '/task create draft note': ReviewIssue.caseRequired,
        '/task create case 99/2024 draft note': ReviewIssue.noMatch,
        '/task create due week case OS/17/2024 draft note':
            ReviewIssue.specificDayRequired,
      }.entries) {
        expect(
          (await service.review(entry.key) as ReviewBlocked).issue,
          entry.value,
        );
      }
      expect(await db.query('tasks'), isEmpty);
    },
  );

  test('local week spans the year boundary and excludes next Monday', () async {
    await addCase('98/2024');
    await db.update(
      'cases',
      {'hearingDate': '2027-01-04'},
      where: 'caseNumber = ?',
      whereArgs: ['98/2024'],
    );
    expect(
      (await service.review('/hearing week') as LocalResults).rows,
      hasLength(1),
    );
    expect(
      (await service.review('/hearing today') as LocalResults).rows,
      isEmpty,
    );
  });

  test(
    'unsafe, contradictory or ambiguous input cancels earlier consent',
    () async {
      for (final command in [
        'कल सुनवाई',
        'delete case 17/2024',
        'pay 500',
        '/hearing today tomorrow',
      ]) {
        final review = await prepare();
        expect(await service.review(command), isA<UnresolvedCommand>());
        expect(await accept(review), TaskDecision.denied);
      }
      expect(await db.query('tasks'), isEmpty);
    },
  );
}
