import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:vakildesk/diary_migration/diary_import_service.dart';
import 'package:vakildesk/diary_migration/diary_models.dart';

import 'test_database.dart';

void main() {
  late Directory directory;
  late Database database;
  late DiaryImportService service;

  setUpAll(initializeDiaryTestDatabase);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('diary-import-test-');
    database = await openSyntheticDatabase(directory);
    service = DiaryImportService(databaseProvider: () async => database);
  });

  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  test('refuses writes unless an explicit approval is supplied', () async {
    var providerCalled = false;
    final guarded = DiaryImportService(
      databaseProvider: () async {
        providerCalled = true;
        return database;
      },
    );

    await expectLater(
      guarded.importApproved([_entry()], approvalConfirmed: false),
      throwsA(isA<StateError>()),
    );
    expect(providerCalled, isFalse);
    expect(await database.query('cases'), isEmpty);
    expect(await database.query('clients'), isEmpty);
  });

  test(
    'approved import creates linked client, case, task and diary entry',
    () async {
      final result = await service.importApproved([
        _entry(),
      ], approvalConfirmed: true);

      expect(result.caseIds, hasLength(1));
      expect(result.createdClientIds, hasLength(1));
      expect(result.createdTaskIds, hasLength(1));
      expect(result.diaryEntryIds, hasLength(1));

      final client = (await database.query('clients')).single;
      final caseData = (await database.query('cases')).single;
      final task = (await database.query('tasks')).single;
      final diaryEntry = (await database.query('diary_entries')).single;
      expect(client['name'], 'Synthetic Client');
      expect(caseData['clientId'], client['id']);
      expect(caseData['caseNumber'], '23');
      expect(caseData['caseType'], 'CIV');
      expect(caseData['caseYear'], 2024);
      expect(caseData['cnrNumber'], 'MHCT010000012024');
      expect(caseData['hearingDate'], '15/01/2027');
      expect(task['caseId'], caseData['id']);
      expect(task['title'], 'File reply');
      expect(task['dueDate'], '2027-01-16');
      expect(task['description'], 'Bring the signed affidavit');
      expect(diaryEntry['caseId'], caseData['id']);
      expect(diaryEntry['taskId'], task['id']);
      expect(diaryEntry['hearingDate'], '2027-01-15');
      expect(diaryEntry['notes'], 'Bring the signed affidavit');
      expect(await database.query('fees'), isEmpty);
      expect(await database.query('payments'), isEmpty);
      expect(await database.query('judicial_api_usage'), isEmpty);
      expect(await database.query('judicial_twins'), hasLength(1));
      final snapshot = await database.rawQuery(
        '''
        SELECT judicial_state_snapshots.stateData
        FROM judicial_state_snapshots
        INNER JOIN judicial_twins
          ON judicial_twins.id = judicial_state_snapshots.twinId
        WHERE judicial_twins.caseId = ?
        ORDER BY judicial_state_snapshots.stateVersion DESC
        LIMIT 1
      ''',
        [result.caseIds.single],
      );
      final twinState = jsonDecode(
        snapshot.single['stateData'] as String,
      ) as Map<String, dynamic>;
      expect(twinState['caseInformation']['cnrNumber'], 'MHCT010000012024');
      expect(twinState['diaryInformation']['totalEntries'], 1);
      expect(
        twinState['diaryInformation']['entries'].single['notes'],
        'Bring the signed affidavit',
      );
      await expectIntegrity(database);
    },
  );

  test(
    'transaction rolls back all earlier records after a later duplicate',
    () async {
      final repeatedEntry = _entry();

      await expectLater(
        service.importApproved([
          repeatedEntry,
          repeatedEntry,
        ], approvalConfirmed: true),
        throwsA(isA<DiaryDuplicateImportException>()),
      );

      expect(await database.query('clients'), isEmpty);
      expect(await database.query('cases'), isEmpty);
      expect(await database.query('tasks'), isEmpty);
      expect(await database.query('diary_entries'), isEmpty);
      expect(await database.query('judicial_twins'), isEmpty);
      await expectIntegrity(database);
    },
  );

  test('same approved source entry cannot be imported twice', () async {
    final entry = _entry();
    await service.importApproved([entry], approvalConfirmed: true);

    await expectLater(
      service.importApproved([entry], approvalConfirmed: true),
      throwsA(isA<DiaryDuplicateImportException>()),
    );
    expect(await database.query('clients'), hasLength(1));
    expect(await database.query('cases'), hasLength(1));
    expect(await database.query('tasks'), hasLength(1));
    expect(await database.query('diary_entries'), hasLength(1));
  });

  test(
    'existing case, client and financial rows are never overwritten',
    () async {
      const now = '2026-12-10T00:00:00.000Z';
      final clientId = await database.insert('clients', {
        'name': 'Existing Client',
      });
      final caseId = await database.insert('cases', {
        'caseNumber': 'OLD-1',
        'clientName': 'Existing Client',
        'courtName': 'Existing Court',
        'hearingDate': '12/12/2026',
        'status': 'Ongoing',
        'clientId': clientId,
      });
      final feeId = await database.insert('fees', {
        'caseId': caseId,
        'description': 'Existing fee',
        'amount': 9000,
        'createdAt': now,
      });
      final paymentId = await database.insert('payments', {
        'feeId': feeId,
        'amount': 1000,
        'paymentDate': now,
        'paymentMethod': 'Synthetic',
      });
      final oldCase = (await database.query('cases')).single;
      final oldClient = (await database.query('clients')).single;
      final oldFee = (await database.query('fees')).single;
      final oldPayment = (await database.query('payments')).single;

      final draft = DiaryEntryDraft(
        caseNumber: 'SHOULD NOT REPLACE',
        clientName: 'Should Not Replace',
        courtName: 'Should Not Replace',
        hearingDate: DateTime(2027, 2, 1),
        taskTitle: 'Prepare hearing note',
        notes: 'Approved new diary note',
      );
      await service.importApproved([
        ApprovedDiaryEntry(
          draft: draft,
          sourceFingerprint: _fingerprint('existing source'),
          entryIndex: 4,
          existingCaseId: caseId,
        ),
      ], approvalConfirmed: true);

      expect((await database.query('cases')).single, oldCase);
      expect((await database.query('clients')).single, oldClient);
      expect((await database.query('fees')).single, oldFee);
      expect((await database.query('payments')).single, oldPayment);
      expect((await database.query('payments')).single['id'], paymentId);
      expect(
        (await database.query('diary_entries')).single['hearingDate'],
        '2027-02-01',
      );
      expect(await database.query('tasks'), hasLength(1));
      await expectIntegrity(database);
    },
  );

  test(
    'ambiguous duplicates block new cases unless explicitly resolved',
    () async {
      final clientId = await database.insert('clients', {
        'name': 'Another Client',
      });
      await database.insert('cases', {
        'caseNumber': '23',
        'clientName': 'Another Client',
        'courtName': 'Other Court',
        'status': 'Pending',
        'clientId': clientId,
      });
      final entry = _entry();

      await expectLater(
        service.importApproved([entry], approvalConfirmed: true),
        throwsA(isA<DiaryDuplicateImportException>()),
      );
      expect(await database.query('cases'), hasLength(1));

      await service.importApproved([
        ApprovedDiaryEntry(
          draft: entry.draft,
          sourceFingerprint: entry.sourceFingerprint,
          entryIndex: entry.entryIndex,
          createClient: true,
          confirmNewCaseDespiteDuplicate: true,
        ),
      ], approvalConfirmed: true);
      expect(await database.query('cases'), hasLength(2));
    },
  );

  test(
    'invalid client foreign key is rejected without partial writes',
    () async {
      await expectLater(
        service.importApproved([
          ApprovedDiaryEntry(
            draft: _draft(),
            sourceFingerprint: _fingerprint('bad client'),
            entryIndex: 0,
            existingClientId: 9999,
          ),
        ], approvalConfirmed: true),
        throwsA(isA<StateError>()),
      );
      expect(await database.query('clients'), isEmpty);
      expect(await database.query('cases'), isEmpty);
    },
  );
}

ApprovedDiaryEntry _entry() => ApprovedDiaryEntry(
  draft: _draft(),
  sourceFingerprint: _fingerprint('synthetic diary photo'),
  entryIndex: 0,
  createClient: true,
);

DiaryEntryDraft _draft() => DiaryEntryDraft(
  caseNumber: '23',
  caseType: 'CIV',
  caseYear: 2024,
  cnrNumber: 'MHCT010000012024',
  clientName: 'Synthetic Client',
  courtName: 'Synthetic Court',
  hearingDate: DateTime(2027, 1, 15),
  taskTitle: 'File reply',
  taskDeadline: DateTime(2027, 1, 16),
  notes: 'Bring the signed affidavit',
);

String _fingerprint(String value) =>
    sha256.convert(utf8.encode(value)).toString();
