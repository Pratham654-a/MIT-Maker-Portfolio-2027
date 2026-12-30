import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

import 'test_database.dart';

void main() {
  setUpAll(initializeDiaryTestDatabase);

  test('populated V12 upgrades to V13 without changing prior rows', () async {
    final directory = await Directory.systemTemp.createTemp('diary-v12-test-');
    Database? database;
    try {
      database = await openSyntheticDatabase(
        directory,
        version: 12,
        fileName: 'synthetic_v12.db',
      );
      final preservedCaseId = await seedV12Records(database);
      final before = await snapshotDatabase(database);
      expect(before, hasLength(15));
      await expectIntegrity(database);
      await database.close();
      database = null;

      database = await openSyntheticDatabase(
        directory,
        version: 13,
        fileName: 'synthetic_v12.db',
      );
      expect(await database.getVersion(), 13);
      final tablesAfter = await databaseTables(database);
      expect(tablesAfter, {...before.keys, 'diary_entries'});

      for (final entry in before.entries) {
        final afterRows = await database.query(entry.key, orderBy: 'rowid');
        expect(afterRows, hasLength(entry.value.length), reason: entry.key);
        for (var rowIndex = 0; rowIndex < entry.value.length; rowIndex++) {
          final original = entry.value[rowIndex];
          final migrated = afterRows[rowIndex];
          for (final field in original.entries) {
            expect(
              migrated[field.key],
              field.value,
              reason: '${entry.key}.${field.key}',
            );
          }
        }
      }

      final columns = await database.rawQuery('PRAGMA table_info(cases)');
      final addedColumns = columns
          .map((column) => column['name'])
          .where((name) => {'caseType', 'caseYear', 'cnrNumber'}.contains(name))
          .toSet();
      expect(addedColumns, {'caseType', 'caseYear', 'cnrNumber'});
      final preservedCase = (await database.query(
        'cases',
        where: 'id = ?',
        whereArgs: [preservedCaseId],
      )).single;
      expect(preservedCase['caseType'], isNull);
      expect(preservedCase['caseYear'], isNull);
      expect(preservedCase['cnrNumber'], isNull);
      expect(await database.query('diary_entries'), isEmpty);
      await expectIntegrity(database);
    } finally {
      await database?.close();
      await directory.delete(recursive: true);
    }
  });

  test('fresh V13 creates the additive schema and empty diary table', () async {
    final directory = await Directory.systemTemp.createTemp('diary-v13-test-');
    Database? database;
    try {
      database = await openSyntheticDatabase(directory);
      expect(await database.getVersion(), 13);
      final columns = await database.rawQuery('PRAGMA table_info(cases)');
      final nullableColumns = columns
          .where(
            (column) =>
                {'caseType', 'caseYear', 'cnrNumber'}.contains(column['name']),
          )
          .toList();
      expect(nullableColumns, hasLength(3));
      expect(nullableColumns.every((column) => column['notnull'] == 0), isTrue);
      expect(await database.query('diary_entries'), isEmpty);
      final diaryForeignKeys = await database.rawQuery(
        'PRAGMA foreign_key_list(diary_entries)',
      );
      expect(diaryForeignKeys.map((row) => row['table']).toSet(), {
        'cases',
        'tasks',
      });
      await expectIntegrity(database);
    } finally {
      await database?.close();
      await directory.delete(recursive: true);
    }
  });

  test(
    'failed V13 migration rolls back its columns and table creation',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'diary-v13-rollback-',
      );
      Database? database;
      try {
        database = await openSyntheticDatabase(
          directory,
          version: 12,
          fileName: 'synthetic_v12.db',
        );
        final preservedCaseId = await seedV12Records(database);
        final before = await snapshotDatabase(database);
        await database.execute(
          'CREATE TABLE diary_entries (syntheticCollision INTEGER)',
        );
        await database.close();
        database = null;

        await expectLater(
          openSyntheticDatabase(
            directory,
            version: 13,
            fileName: 'synthetic_v12.db',
          ),
          throwsA(isA<DatabaseException>()),
        );

        database = await openSyntheticDatabase(
          directory,
          version: 12,
          fileName: 'synthetic_v12.db',
        );
        expect(await database.getVersion(), 12);
        final columns = await database.rawQuery('PRAGMA table_info(cases)');
        expect(
          columns.map((column) => column['name']),
          isNot(contains('caseType')),
        );
        final restoredCase = (await database.query(
          'cases',
          where: 'id = ?',
          whereArgs: [preservedCaseId],
        )).single;
        for (final field in before['cases']!.single.entries) {
          expect(restoredCase[field.key], field.value);
        }
        for (final table in before.keys) {
          expect(
            await database.query(table, orderBy: 'rowid'),
            before[table],
            reason: table,
          );
        }
        await expectIntegrity(database);
      } finally {
        await database?.close();
        await directory.delete(recursive: true);
      }
    },
  );
}
