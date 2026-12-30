import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vakildesk/app_config.dart';
import 'package:vakildesk/database_helper.dart';
import 'package:vakildesk/document_access.dart';
import 'package:vakildesk/financial_export_service.dart';

import 'package:vakildesk/master_a1_schema.dart';

import 'diary_migration/test_database.dart';

void main() {
  setUpAll(initializeDiaryTestDatabase);

  test('evaluation singleton selects only the synthetic file and rejects a mode mismatch', () async {
    final root = await Directory.systemTemp.createTemp('synthetic_identity_');
    final prior = await databaseFactoryFfi.getDatabasesPath();
    addTearDown(() async {
      await databaseFactoryFfi.setDatabasesPath(prior);
      await root.delete(recursive: true);
    });
    await databaseFactoryFfi.setDatabasesPath(root.path);
    AppConfig.overrideForTesting(AppConfig.evaluation);
    final db = await DatabaseHelper.instance.database;
    addTearDown(db.close);
    expect(db.path, p.join(root.path, 'vakildesk_synthetic_test.db'));
    expect(await db.getVersion(), 14);
    AppConfig.overrideForTesting(AppConfig.production);
    await expectLater(DatabaseHelper.instance.database, throwsStateError);
    expect(await File(p.join(root.path, 'vakildesk.db')).exists(), isFalse);
  });

  testWidgets('evaluation indicator remains above a pushed route', (
    tester,
  ) async {
    AppConfig.overrideForTesting(AppConfig.evaluation);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => EvaluationModeBanner(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const Scaffold(body: Text('Second')),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('EVALUATION BUILD'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsOneWidget);
    expect(find.textContaining('EVALUATION BUILD'), findsOneWidget);
  });

  test('Android identity must agree with resource and package', () {
    const id = 'com.vakildesk.vakildesk';
    for (final config in [
      null,
      <String, Object?>{},
      {'evaluation': false},
      {'evaluation': true, 'applicationId': id},
      {'evaluation': false, 'applicationId': '$id.evaluation'},
      {'evaluation': 'true', 'applicationId': '$id.evaluation'},
    ]) {
      expect(() => AppConfig.verifyAndroidBuild(config), throwsStateError);
    }
    expect(
      AppConfig.verifyAndroidBuild({
        'evaluation': true,
        'applicationId': '$id.evaluation',
      }),
      same(AppConfig.evaluation),
    );
    expect(
      AppConfig.verifyAndroidBuild({'evaluation': false, 'applicationId': id}),
      same(AppConfig.production),
    );
  });

  test(
    'test helper rejects both real file names and traversal before opening',
    () async {
      final dir = await Directory.systemTemp.createTemp('synthetic_guard_');
      addTearDown(() => dir.delete(recursive: true));
      for (final name in [
        AppConfig.productionDatabaseName,
        AppConfig.evaluationDatabaseName,
        '../synthetic_v14.db',
      ]) {
        await expectLater(
          DatabaseHelper.instance.openMigrationTestDatabase(
            name,
            directory: dir.path,
          ),
          throwsArgumentError,
        );
      }
      expect(await dir.list().isEmpty, isTrue);
    },
  );

  for (final version in [12, 13]) {
    test(
      'V$version conflict rolls back all DDL, retry preserves every row and reopens',
      () async {
        final dir = await Directory.systemTemp.createTemp('synthetic_upgrade_');
        final name = 'synthetic_v${version}_upgrade.db';
        Future<Database> open(int target) =>
            openSyntheticDatabase(dir, version: target, fileName: name);
        var db = await open(version);
        addTearDown(() async {
          if (db.isOpen) await db.close();
          await dir.delete(recursive: true);
        });
        final id = await seedV12Records(db);
        const stamp = '2026-12-20T00:00:00.000Z';
        if (version == 13) {
          await db.insert('diary_entries', {
            'caseId': id,
            'taskId': (await db.query('tasks')).single['id'],
            'sourceFingerprint': 'a' * 64,
            'entryIndex': 2,
            'hearingDate': '2027-03-02',
            'createdAt': stamp,
          });
        }
        final original = await snapshotDatabase(db);
        await db.execute('CREATE TABLE reminder_schedules (unexpected TEXT)');
        final conflicted = await snapshotDatabase(db);
        await db.close();
        await expectLater(
          open(14),
          throwsA(
            predicate(
              (e) => e.toString().contains('Conflicting database object'),
            ),
          ),
        );
        db = await open(version);
        expect(await db.getVersion(), version);
        expect(await snapshotDatabase(db), conflicted);
        await expectIntegrity(db);
        await db.execute(
          'ALTER TABLE reminder_schedules RENAME TO synthetic_conflict',
        );
        await db.close();
        db = await open(14);
        expect(await db.getVersion(), 14);
        for (final table in original.keys) {
          final rows = original[table]!;
          expect(
            await db.query(
              table,
              columns: rows.isEmpty ? null : rows.first.keys.toList(),
              orderBy: 'rowid',
            ),
            rows,
            reason: table,
          );
        }
        await db.insert('app_settings', {
          'key': 'practiceLocation',
          'value': 'Synthetic',
          'updatedAt': stamp,
        });
        await db.insert('notes', {
          'caseId': id,
          'title': 'Test',
          'content': 'नमस्ते',
          'language': 'hi-IN',
          'createdAt': stamp,
          'updatedAt': stamp,
        });
        await db.insert('reminder_schedules', {
          'kind': 'hearing',
          'recordId': id,
          'scheduledFor': stamp,
          'leadMinutes': 15,
          'notificationId': 4,
          'createdAt': stamp,
          'updatedAt': stamp,
        });
        final upgraded = await snapshotDatabase(db);
        await db.transaction(MasterA1Schema.createTables);
        await db.close();
        db = await open(14);
        expect(await snapshotDatabase(db), upgraded);
        await expectIntegrity(db);
      },
    );
  }

  tearDown(() => AppConfig.resetForTesting());
  test(
    'evaluation vault rejects a standard sibling and blocks CSV sharing',
    () async {
      AppConfig.overrideForTesting(AppConfig.evaluation);
      final root = await Directory.systemTemp.createTemp('synthetic_vaults_');
      addTearDown(() => root.delete(recursive: true));
      for (final config in [AppConfig.production, AppConfig.evaluation]) {
        final file = await File(
          '${root.path}/${config.documentVaultDirectoryName}/sample.pdf',
        ).create(recursive: true);
        expect(await isVaultFile(root, file), config.isEvaluation);
      }
      await expectLater(FinancialExportService.shareCsv([]), throwsStateError);
    },
  );

  test(
    'build configuration keeps production and evaluation databases apart',
    () {
      expect(AppConfig.production.databaseName, 'vakildesk.db');
      expect(AppConfig.evaluation.databaseName, 'vakildesk_synthetic_test.db');
      expect(AppConfig.production.isEvaluation, isFalse);
      expect(AppConfig.evaluation.isEvaluation, isTrue);

      expect(
        () => DatabaseHelper.validateDatabaseName(
          AppConfig.productionDatabaseName,
          AppConfig.evaluation,
        ),
        throwsStateError,
      );
      expect(
        () => DatabaseHelper.validateDatabaseName(
          AppConfig.evaluationDatabaseName,
          AppConfig.production,
        ),
        throwsStateError,
      );
      expect(
        () => DatabaseHelper.validateDatabaseName(
          'other.db',
          AppConfig.production,
        ),
        throwsArgumentError,
      );

      DatabaseHelper.validateDatabaseName(
        AppConfig.productionDatabaseName,
        AppConfig.production,
      );
      DatabaseHelper.validateDatabaseName(
        AppConfig.evaluationDatabaseName,
        AppConfig.evaluation,
      );
      DatabaseHelper.validateDatabaseName(
        'synthetic_v14.db',
        AppConfig.production,
      );
    },
  );

  test('evaluation override refuses production database and vault names', () {
    AppConfig.overrideForTesting(AppConfig.evaluation);
    expect(AppConfig.current.isEvaluation, isTrue);
    DatabaseHelper.instance.validateCurrentIsolation();
    expect(
      () => DatabaseHelper.validateDatabaseName(
        AppConfig.productionDatabaseName,
        AppConfig.current,
      ),
      throwsStateError,
    );
    expect(
      AppConfig.current.documentVaultDirectoryName,
      AppConfig.evaluationVaultDirectoryName,
    );
    expect(
      AppConfig.current.documentVaultDirectoryName,
      isNot(AppConfig.productionVaultDirectoryName),
    );
  });

  test(
    'fresh V14 creates Master A.1 tables, constraints and FK behavior',
    () async {
      final directory = await Directory.systemTemp.createTemp('synthetic_v14_');
      Database? db;
      addTearDown(() async {
        await db?.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });

      db = await openSyntheticDatabase(
        directory,
        version: 14,
        fileName: 'synthetic_v14.db',
      );
      final tables = await databaseTables(db);
      expect(
        tables,
        containsAll(['app_settings', 'notes', 'reminder_schedules']),
      );
      expect(
        (await db.rawQuery('PRAGMA user_version')).single.values.single,
        14,
      );
      await expectIntegrity(db);

      final noteForeignKeys = await db.rawQuery(
        'PRAGMA foreign_key_list(notes)',
      );
      expect(noteForeignKeys.any((row) => row['table'] == 'cases'), isTrue);
      expect(
        noteForeignKeys.any(
          (row) => row['from'] == 'caseId' && row['on_delete'] == 'SET NULL',
        ),
        isTrue,
      );

      final caseId = await db.insert('cases', {
        'caseNumber': 'SYN-14/2026',
        'clientName': 'Synthetic Client',
        'courtName': 'Synthetic Court',
        'hearingDate': '31/12/2026',
        'status': 'Pending',
      });
      final noteId = await db.insert('notes', {
        'title': 'Synthetic note',
        'content': 'Local synthetic content',
        'language': 'en-IN',
        'caseId': caseId,
        'createdAt': '2026-12-01T00:00:00.000Z',
        'updatedAt': '2026-12-01T00:00:00.000Z',
      });
      await db.insert('app_settings', {
        'key': 'synthetic',
        'value': 'true',
        'updatedAt': '2026-12-01T00:00:00.000Z',
      });
      await db.insert('reminder_schedules', {
        'kind': 'hearing',
        'recordId': caseId,
        'scheduledFor': '2026-12-31T03:30:00.000Z',
        'leadMinutes': 60,
        'notificationId': 1000000 + caseId,
        'createdAt': '2026-12-01T00:00:00.000Z',
        'updatedAt': '2026-12-01T00:00:00.000Z',
      });

      await expectLater(
        db.insert('notes', {
          'title': 'Bad language',
          'content': '',
          'language': 'fr-FR',
          'createdAt': '2026-12-01T00:00:00.000Z',
          'updatedAt': '2026-12-01T00:00:00.000Z',
        }),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.insert('notes', {
          'title': '   ',
          'content': '',
          'language': 'en-IN',
          'createdAt': '2026-12-01T00:00:00.000Z',
          'updatedAt': '2026-12-01T00:00:00.000Z',
        }),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.insert('reminder_schedules', {
          'kind': 'hearing',
          'recordId': caseId,
          'scheduledFor': '2026-12-31T03:30:00.000Z',
          'leadMinutes': 60,
          'notificationId': 2000000 + caseId,
          'createdAt': '2026-12-01T00:00:00.000Z',
          'updatedAt': '2026-12-01T00:00:00.000Z',
        }),
        throwsA(isA<DatabaseException>()),
      );

      await db.delete('cases', where: 'id = ?', whereArgs: [caseId]);
      final note = (await db.query(
        'notes',
        where: 'id = ?',
        whereArgs: [noteId],
      )).single;
      expect(note['caseId'], isNull);
      expect(note['title'], 'Synthetic note');
      await expectIntegrity(db);
    },
  );

  test(
    'V13 to V14 upgrade is additive and preserves existing records',
    () async {
      final directory = await Directory.systemTemp.createTemp('synthetic_v13_');
      Database? db;
      addTearDown(() async {
        await db?.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });

      db = await openSyntheticDatabase(
        directory,
        version: 13,
        fileName: 'synthetic_v13_upgrade.db',
      );
      final caseId = await seedV12Records(db);
      expect(await databaseTables(db), isNot(contains('notes')));
      final casesBefore = await db.query('cases');
      final tasksBefore = await db.query('tasks');
      await db.close();
      db = null;

      db = await DatabaseHelper.instance.openMigrationTestDatabase(
        'synthetic_v13_upgrade.db',
        directory: directory.path,
        version: 14,
      );
      expect(
        (await db.rawQuery('PRAGMA user_version')).single.values.single,
        14,
      );
      expect(
        await databaseTables(db),
        containsAll([
          'app_settings',
          'notes',
          'reminder_schedules',
          'diary_entries',
        ]),
      );
      expect(await db.query('cases'), casesBefore);
      expect(await db.query('tasks'), tasksBefore);
      expect(
        (await db.query(
          'cases',
          where: 'id = ?',
          whereArgs: [caseId],
        )).single['caseNumber'],
        'SYN-17/2024',
      );
      await expectIntegrity(db);
    },
  );

  test(
    'opening V14 data with a lower version does not destroy records',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'synthetic_rollback_',
      );
      Database? db;
      addTearDown(() async {
        await db?.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });

      db = await openSyntheticDatabase(
        directory,
        version: 14,
        fileName: 'synthetic_v14_rollback.db',
      );
      final caseId = await db.insert('cases', {
        'caseNumber': 'ROLLBACK-1/2026',
        'clientName': 'Synthetic',
        'courtName': 'Synthetic Court',
        'hearingDate': '30/12/2026',
        'status': 'Pending',
      });
      await db.insert('notes', {
        'title': 'Preserve me',
        'content': 'Synthetic content',
        'language': 'hi-IN',
        'caseId': caseId,
        'createdAt': '2026-12-01T00:00:00.000Z',
        'updatedAt': '2026-12-01T00:00:00.000Z',
      });
      await db.close();
      db = null;

      await expectLater(
        DatabaseHelper.instance.openMigrationTestDatabase(
          'synthetic_v14_rollback.db',
          directory: directory.path,
          version: 13,
        ),
        throwsA(
          predicate((e) => e.toString().contains('Database downgrade refused')),
        ),
      );
      final lower = await databaseFactoryFfi.openDatabase(
        '${directory.path}/synthetic_v14_rollback.db',
      );
      expect(await lower.getVersion(), 14);
      expect((await lower.query('notes')).single['title'], 'Preserve me');
      await lower.close();
      db = null;

      db = await openSyntheticDatabase(
        directory,
        version: 14,
        fileName: 'synthetic_v14_rollback.db',
      );
      expect((await db.query('notes')).single['title'], 'Preserve me');
      expect((await db.query('cases')).single['caseNumber'], 'ROLLBACK-1/2026');
      expect(
        (await db.rawQuery('PRAGMA user_version')).single.values.single,
        14,
      );
      await expectIntegrity(db);
    },
  );
}
