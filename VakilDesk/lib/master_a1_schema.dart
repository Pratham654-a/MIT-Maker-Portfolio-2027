import 'package:sqflite/sqflite.dart';

/// Additive V14 schema for settings, notes and reminder scheduling metadata.
///
/// All statements are inside the sqflite `onUpgrade` transaction, so a partial
/// migration is rolled back by SQLite. `IF NOT EXISTS` protects a repeated
/// migration attempt from failing on already-created objects.
class MasterA1Schema {
  static const version = 14;

  // IF NOT EXISTS alone would silently adopt a conflicting legacy table.
  static Future<void> _ensure(
    DatabaseExecutor db,
    String name,
    String ddl,
  ) async {
    await db.execute(ddl);
    final row = await db.rawQuery(
      'SELECT sql FROM sqlite_master WHERE name = ?',
      [name],
    );
    String canonical(String sql) => sql
        .replaceFirst('IF NOT EXISTS ', '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (row.length != 1 ||
        canonical(row.single['sql'] as String) != canonical(ddl)) {
      throw StateError('Conflicting database object $name');
    }
  }

  static Future<void> createTables(DatabaseExecutor db) async {
    await _ensure(db, 'app_settings', '''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updatedAt TEXT NOT NULL
      )
    ''');
    await _ensure(db, 'notes', '''
      CREATE TABLE IF NOT EXISTS notes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL CHECK(length(trim(title)) > 0),
        content TEXT NOT NULL,
        language TEXT NOT NULL CHECK(language IN ('en-IN','hi-IN','mr-IN')),
        caseId INTEGER REFERENCES cases(id) ON DELETE SET NULL,
        createdAt TEXT NOT NULL,
        updatedAt TEXT NOT NULL
      )
    ''');
    await _ensure(db, 'idx_notes_caseId', '''
      CREATE INDEX IF NOT EXISTS idx_notes_caseId ON notes(caseId)
    ''');
    await _ensure(db, 'idx_notes_updatedAt', '''
      CREATE INDEX IF NOT EXISTS idx_notes_updatedAt ON notes(updatedAt)
    ''');
    await _ensure(db, 'reminder_schedules', '''
      CREATE TABLE IF NOT EXISTS reminder_schedules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL CHECK(kind IN ('hearing','task')),
        recordId INTEGER NOT NULL,
        scheduledFor TEXT NOT NULL,
        leadMinutes INTEGER NOT NULL CHECK(leadMinutes >= 0),
        notificationId INTEGER NOT NULL UNIQUE,
        createdAt TEXT NOT NULL,
        updatedAt TEXT NOT NULL,
        UNIQUE(kind, recordId, scheduledFor, leadMinutes)
      )
    ''');
    await _ensure(db, 'idx_reminder_schedules_record', '''
      CREATE INDEX IF NOT EXISTS idx_reminder_schedules_record
      ON reminder_schedules(kind, recordId)
    ''');
  }
}
