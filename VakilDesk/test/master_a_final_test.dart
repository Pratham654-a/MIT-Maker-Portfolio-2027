import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vakildesk/app_config.dart';
import 'package:vakildesk/database_helper.dart';
import 'package:vakildesk/document_access.dart';
import 'package:vakildesk/ecourts/models/judicial_case_record.dart';
import 'package:vakildesk/ecourts/services/judicial_api_client.dart';
import 'package:vakildesk/hearing_preparation_service.dart';
import 'package:vakildesk/hearing_schedule_service.dart';
import 'package:vakildesk/judicial_sync_service.dart';
import 'package:vakildesk/judicial_twin_service.dart';
import 'package:vakildesk/settings_service.dart';

import 'device_qa/workflows.dart';
import 'diary_migration/test_database.dart';

const source = 'TEST-CASE-104-2026';
final now = DateTime.utc(2026, 12, 22, 10);

class SyntheticSource implements JudicialApiClient {
  int calls = 0;
  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) async {
    calls++;
    expect(externalCaseId, source);
    return JudicialCaseRecord(
      externalCaseId: source,
      caseNumber: fixtures.first.number,
      courtName: fixtures.first.court,
      caseStatus: 'Pending',
      sourceName: source,
      fetchedAt: now,
      nextHearingDate: DateTime(2026, 12, 30),
    );
  }
}

void main() {
  final helper = DatabaseHelper.instance;
  late Directory dir;
  late Database db;
  setUpAll(initializeDiaryTestDatabase);
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vd_final_');
    final prior = await databaseFactoryFfi.getDatabasesPath();
    addTearDown(() async {
      await databaseFactoryFfi.setDatabasesPath(prior);
      AppConfig.resetForTesting();
      await dir.delete(recursive: true);
    });
    await databaseFactoryFfi.setDatabasesPath(dir.path);
    AppConfig.overrideForTesting(AppConfig.evaluation);
    db = await helper.database;
    addTearDown(() async {
      await (await helper.database).close();
    });
    expect(db.path, p.join(dir.path, 'vakildesk_synthetic_test.db'));
    expect(await db.getVersion(), 14);
    expect(await db.rawQuery('PRAGMA foreign_keys'), [
      {'foreign_keys': 1},
    ]);
  });

  Future<(int, int)> seed(int index) async {
    final f = fixtures[index];
    final id = await helper.insertClient({
      'name': f.name,
      'email': f.email,
      'phone': '',
      'notes': f.notes,
      'address': f.address,
    });
    final caseId = await helper.insertCase({
      'caseNumber': f.number,
      'courtName': f.court,
      'hearingDate': '${f.day}/12/2026',
      'status': 'Pending',
      'clientName': f.name,
      'clientId': '$id',
    });
    return (id, caseId);
  }

  Future<void> reopen() async {
    await db.close();
    db = await helper.database;
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect(
      (await db.rawQuery('PRAGMA integrity_check')).single.values.single,
      'ok',
    );
  }

  for (final version in [10, 11]) {
    test(
      'AF-M$version supported synthetic V$version to V14 direct upgrade',
      () async {
        final name = version == 10 ? 'synthetic_v10.db' : 'synthetic_v11.db';
        Future<Database> open(int target) =>
            openSyntheticDatabase(dir, version: target, fileName: name);
        var legacy = await open(version);
        addTearDown(() async {
          if (legacy.isOpen) await legacy.close();
        });
        final id = await legacy.insert('clients', {
          'name': 'Synthetic V$version',
          'notes': 'नोंद • समीक्षा',
        });
        final caseId = await legacy.insert('cases', {
          'clientId': id,
          'clientName': 'Synthetic V$version',
          'caseNumber': 'QA/$version',
          'courtName': 'QA',
          'hearingDate': '28/12/2026',
        });
        await legacy.insert('fees', {
          'caseId': caseId,
          'description': 'QA',
          'amount': 10001,
          'createdAt': now.toIso8601String(),
        });
        await legacy.close();
        legacy = await open(14);
        expect(await legacy.getVersion(), 14);
        expect(
          (await legacy.query('clients')).single['notes'],
          'नोंद • समीक्षा',
        );
        expect((await legacy.query('fees')).single['amount'], 10001);
        for (final table in [
          'judicial_api_budgets',
          'diary_entries',
          'app_settings',
          'notes',
          'reminder_schedules',
        ]) {
          expect(await legacy.query(table), isEmpty);
        }
        expect(await legacy.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        await legacy.close();
        legacy = await open(14);
        expect((await legacy.query('cases')).single['clientId'], id);
      },
    );
  }

  test('AF-01 linked client edit, deletion protection and client calendar isolation', () async {
    final (a, caseA) = await seed(0);
    final (b, caseB) = await seed(1);
    await expectLater(
      helper.deleteClient(a),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(helper.deleteCase(caseA), throwsStateError);
    const mixed = '  Test • सुनवाई, उद्या!  ';
    expect(
      await helper.updateClient(a, {'name': 'Aarav Test QA', 'notes': mixed}),
      1,
    );
    expect(
      await helper.updateCase(caseA, {
        'hearingDate': '29/12/2026',
        'status': 'Ongoing',
      }),
      1,
    );
    await reopen();
    final clients = await helper.getClients();
    expect(clients.singleWhere((c) => c['id'] == a)['notes'], mixed);
    final first = (await HearingScheduleService.clientCalendar(
      db,
      a,
      now,
    )).single;
    expect(first['id'], caseA);
    expect(first['clientName'], 'Aarav Test QA');
    expect(first['hearingDate'], '29/12/2026');
    expect(first['status'], 'Ongoing');
    expect(
      (await HearingScheduleService.clientCalendar(db, b, now)).single['id'],
      caseB,
    );
    expect(
      (await helper.getCasesByClient(b)).single['clientName'],
      fixtures.last.name,
    );
    final extra = await helper.insertClient({'name': fixtures.last.name});
    expect(
      (await helper.getClients()).where((r) => r['name'] == fixtures.last.name),
      hasLength(2),
    );
    expect(await helper.deleteClient(extra), 1);
    expect(await helper.getClients(), hasLength(2));
    final duplicate = await helper.insertCase({
      'caseNumber': fixtures.last.number,
      'clientId': '$b',
      'clientName': fixtures.last.name,
      'courtName': fixtures.last.court,
      'status': 'Pending',
    });
    expect(duplicate, isNot(caseB));
    expect(await helper.getCasesByClient(b), hasLength(2));
  });

  test(
    'AF-02 V14 interrupted transaction rollback and invalid foreign key',
    () async {
      final (id, caseId) = await seed(0);
      await expectLater(
        db.transaction<void>((tx) async {
          await tx.update(
            'cases',
            {'hearingDate': '30/12/2026'},
            where: 'id=?',
            whereArgs: [caseId],
          );
          await tx.insert('tasks', {
            'caseId': caseId,
            'title': 'Interrupted synthetic task',
            'createdAt': now.toIso8601String(),
          });
          throw StateError('synthetic interruption');
        }),
        throwsStateError,
      );
      await expectLater(
        helper.insertTask({
          'caseId': caseId + 1,
          'title': 'Orphan',
          'createdAt': now.toIso8601String(),
        }),
        throwsA(isA<DatabaseException>()),
      );
      await reopen();
      expect(await db.query('tasks'), isEmpty);
      expect(
        (await helper.getCasesByClient(id)).single['hearingDate'],
        '28/12/2026',
      );
    },
  );

  test(
    'AF-03 generated private document, duplicate name, rename and missing file',
    () async {
      final (a, caseA) = await seed(0);
      final (b, _) = await seed(1);
      final vault = await Directory(
        p.join(dir.path, AppConfig.current.documentVaultDirectoryName),
      ).create();
      final file = File(p.join(vault.path, 'synthetic.pdf'));
      await file.writeAsString(
        '%PDF-1.4\n% Synthetic metadata test only\n%%EOF',
      );
      final duplicate = await file.copy(p.join(vault.path, 'copy.pdf'));
      final outside = await File(p.join(dir.path, 'outside.pdf'))
          .writeAsString('synthetic');
      expect(await isVaultFile(dir, file), isTrue);
      expect(
        await isVaultFile(
          dir,
          File(p.join(vault.path, '..', p.basename(outside.path))),
        ),
        isFalse,
      );
      Future<int> insert(File f) => helper.insertDocument({
        'caseId': caseA,
        'name': 'synthetic.pdf',
        'filePath': f.path,
        'category': 'Court Order',
        'addedAt': now.toIso8601String(),
      });
      final id = await insert(file);
      final copyId = await insert(duplicate);
      expect(await helper.renameDocument(id, '  आदेश.pdf '), 1);
      await reopen();
      final rows = await helper.getDocumentsByClient(a);
      expect(rows, hasLength(2));
      final row = rows.singleWhere((d) => d['id'] == id);
      expect(row['name'], 'आदेश.pdf');
      expect(
        await File(row['filePath'] as String).readAsBytes(),
        await duplicate.readAsBytes(),
      );
      expect(await helper.getDocumentsByClient(b), isEmpty);
      await duplicate.delete();
      expect(await isVaultFile(dir, duplicate), isFalse);
      expect(await helper.deleteDocument(copyId), 1);
      expect((await helper.getDocumentsByClient(a)).single['id'], id);
      expect(await file.exists(), isTrue);
    },
  );

  for (final decision in ['Rejected', 'Approved']) {
    test(
      'AF-04 simulated hearing discrepancy $decision with evidence replay',
      () async {
        final (_, caseId) = await seed(0);
        final client = SyntheticSource();
        final sync = JudicialSyncService(
          database: () => helper.database,
          provider: 'QA simulation',
          client: client,
          clock: () => now,
        );
        final twin = JudicialTwinService.instance;
        await sync.associate(caseId, source);
        final result = await sync.refresh(caseId);
        expect(result.externalId, source);
        expect(result.conflicts, ['nextHearingDate']);
        expect(result.values['nextHearingDate'], '30/12/2026');
        await sync.refresh(caseId);
        expect(client.calls, 1);
        final entry = (await twin.getCaseDataSources(caseId)).singleWhere(
          (s) =>
              s['sourceName'] == source && s['fieldName'] == 'nextHearingDate',
        );
        expect(entry['verificationStatus'], 'Unverified');
        final sourceId = entry['id'] as int;
        Future<int> request() => twin.createReconciliationRequest(
          caseId: caseId,
          selectedSourceId: sourceId,
        );
        await expectLater(request(), throwsStateError);
        await twin.updateSourceVerification(
          caseId: caseId,
          sourceId: sourceId,
          status: 'Verified',
          verifiedBy: 'Synthetic reviewer',
        );
        final requestId = await request();
        expect((await helper.getCases()).single['hearingDate'], '28/12/2026');
        Future<void> approve() => twin.approveReconciliation(
          caseId: caseId,
          reconciliationId: requestId,
          reason: 'Synthetic review',
          reviewedBy: 'Synthetic reviewer',
        );
        if (decision == 'Approved') {
          await approve();
        } else {
          await twin.recordReconciliationDecision(
            caseId: caseId,
            reconciliationId: requestId,
            decision: decision,
            reason: 'Synthetic review',
            reviewedBy: 'Synthetic reviewer',
          );
        }
        await expectLater(approve(), throwsStateError);
        await reopen();
        final history = (await twin.getReconciliationHistory(caseId)).single;
        expect(history['decisionStatus'], decision);
        expect(history['previousValue'], '28/12/2026');
        expect(history['proposedValue'], '30/12/2026');
        expect(
          (await helper.getCases()).single['hearingDate'],
          decision == 'Approved' ? '30/12/2026' : '28/12/2026',
        );
      },
    );
  }

  test('AF-05 preferences, case and task changes with network disabled in test zone', () async {
    final denied = _NoNetwork();
    await HttpOverrides.runZoned(() async {
      final (_, id) = await seed(0);
      final settings = SettingsService.instance;
      await settings.save(
        const AppSettings(
          advocateName: 'Test Advocate',
          practiceLocation: 'Dhule',
          preferredVoiceLanguage: 'mr-IN',
          diaryScript: 'devanagari',
        ),
      );
      final task = await helper.insertTask({
        'caseId': id,
        'title': 'QA deadline',
        'dueDate': '2026-12-21',
        'createdAt': now.toIso8601String(),
      });
      expect(
        await helper.updateTask(task, {
          'title': 'उद्या • कल',
          'priority': 'High',
          'dueDate': '2026-12-23',
        }),
        1,
      );
      await reopen();
      final value = await settings.load();
      expect(value.preferredVoiceLanguage, 'mr-IN');
      expect(value.practiceLocation, 'Dhule');
      final row = (await helper.getTasks()).single;
      expect(row['title'], 'उद्या • कल');
      expect(row['priority'], 'High');
      expect(row['caseNumber'], fixtures.first.number);
      expect(await helper.deleteTask(task), 1);
      expect(await helper.getTasksByCase(id), isEmpty);
      await settings.save(const AppSettings());
      expect((await settings.load()).toMap(), const AppSettings().toMap());
    }, createHttpClient: denied.createHttpClient);
    expect(denied.attempts, 0);
  });

  test('AF-06 bounded V14 calendar read and client search at three sizes', () async {
    final service = HearingPreparationService.instance;
    for (final d in [-1, 0, 1, 7]) {
      final date = now.add(Duration(days: d));
      expect(
        service.classifyHearing(
          '${date.day}/${date.month}/${date.year}',
          referenceDate: now,
        ),
        d < 0
            ? 'Past'
            : d == 0
            ? 'Today'
            : 'Upcoming',
      );
    }
    var count = 0;
    for (final size in [25, 250, 1000]) {
      final batch = db.batch();
      for (var i = count + 1; i <= size; i++) {
        batch.insert('clients', {'id': i, 'name': 'Synthetic $i'});
        batch.insert('cases', {
          'id': i,
          'caseNumber': 'QA-$i',
          'clientId': i,
          'clientName': 'Synthetic $i',
          'courtName': 'QA',
          'hearingDate': '23/12/2026',
        });
      }
      await batch.commit(noResult: true);
      count = size;
      final timings = <int>[];
      final searches = <int>[];
      for (var pass = 0; pass < 4; pass++) {
        final watch = Stopwatch()..start();
        final data = await HearingScheduleService.read(db);
        final events = HearingScheduleService.build(
          cases: data.cases,
          diary: data.diary,
          referenceDate: now,
        );
        if (pass > 0) timings.add(watch.elapsedMicroseconds);
        expect(events, hasLength(size));
        watch.reset();
        final found = (await helper.getClients())
            .where(
              (c) => c['name'].toString().toLowerCase().contains(
                'synthetic $size',
              ),
            )
            .single;
        if (pass > 0) searches.add(watch.elapsedMicroseconds);
        expect(found['id'], size);
      }
      timings.sort();
      searches.sort();
      debugPrint(
        'AF_SCALE $size median_us calendar=${timings[1]} clientReadFilter=${searches[1]}',
      );
    }
    await reopen();
  });
}

class _NoNetwork extends HttpOverrides {
  int attempts = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts++;
    throw const SocketException('Synthetic offline test');
  }
}
