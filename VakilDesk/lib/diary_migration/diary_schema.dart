import 'package:sqflite/sqflite.dart';

class DiarySchema {
  static Future<void> createTables(DatabaseExecutor db) async {
    await db.execute('ALTER TABLE cases ADD COLUMN caseType TEXT');
    await db.execute('ALTER TABLE cases ADD COLUMN caseYear INTEGER');
    await db.execute('ALTER TABLE cases ADD COLUMN cnrNumber TEXT');
    await db.execute('''
      CREATE TABLE diary_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        caseId INTEGER NOT NULL REFERENCES cases(id) ON DELETE RESTRICT,
        hearingDate TEXT,
        notes TEXT,
        taskId INTEGER REFERENCES tasks(id) ON DELETE SET NULL,
        sourceFingerprint TEXT NOT NULL CHECK(length(sourceFingerprint) = 64),
        entryIndex INTEGER NOT NULL CHECK(entryIndex >= 0),
        createdAt TEXT NOT NULL,
        UNIQUE(sourceFingerprint, entryIndex)
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_diary_entries_case_date
      ON diary_entries(caseId, hearingDate)
    ''');
  }

  static Future<void> upgradeToV13(DatabaseExecutor db) async {
    await createTables(db);
  }
}
