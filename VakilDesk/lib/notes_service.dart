import 'package:sqflite/sqflite.dart';

import 'database_helper.dart';

typedef NotesDatabaseProvider = Future<Database> Function();

class VoiceNote {
  const VoiceNote({
    required this.id,
    required this.title,
    required this.content,
    required this.language,
    required this.caseId,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String title;
  final String content;
  final String language;
  final int? caseId;
  final String createdAt;
  final String updatedAt;

  static VoiceNote fromRow(Map<String, Object?> row) => VoiceNote(
    id: row['id']! as int,
    title: row['title']! as String,
    content: row['content']! as String,
    language: row['language']! as String,
    caseId: row['caseId'] as int?,
    createdAt: row['createdAt']! as String,
    updatedAt: row['updatedAt']! as String,
  );
}

class NoteService {
  NoteService({NotesDatabaseProvider? databaseProvider})
    : _databaseProvider =
          databaseProvider ?? (() => DatabaseHelper.instance.database);

  static final NoteService instance = NoteService();

  final NotesDatabaseProvider _databaseProvider;

  static const languages = ['en-IN', 'hi-IN', 'mr-IN'];

  static String _escapeLike(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');

  static void _validate({
    required String title,
    required String content,
    required String language,
  }) {
    if (title.trim().isEmpty) {
      throw ArgumentError.value(title, 'title', 'Note title is required');
    }
    if (title.trim().length > 200) {
      throw ArgumentError('Note title is too long');
    }
    if (content.length > 100000) {
      throw ArgumentError('Note content is too long');
    }
    if (!languages.contains(language)) {
      throw ArgumentError.value(language, 'language', 'Unsupported language');
    }
  }

  Future<List<VoiceNote>> list({String query = ''}) async {
    final db = await _databaseProvider();
    final trimmed = query.trim();
    final rows = trimmed.isEmpty
        ? await db.query('notes', orderBy: 'updatedAt DESC, id DESC')
        : await db.query(
            'notes',
            where: "(title LIKE ? ESCAPE '\\' OR content LIKE ? ESCAPE '\\')",
            whereArgs: [
              '%${_escapeLike(trimmed)}%',
              '%${_escapeLike(trimmed)}%',
            ],
            orderBy: 'updatedAt DESC, id DESC',
          );
    return rows.map(VoiceNote.fromRow).toList();
  }

  Future<VoiceNote?> getById(int id) async {
    final db = await _databaseProvider();
    final rows = await db.query(
      'notes',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : VoiceNote.fromRow(rows.single);
  }

  Future<int> create({
    required String title,
    required String content,
    required String language,
    int? caseId,
  }) async {
    _validate(title: title, content: content, language: language);
    final db = await _databaseProvider();
    if (caseId != null) await _requireCase(db, caseId);
    final now = DateTime.now().toUtc().toIso8601String();
    return db.insert('notes', {
      'title': title.trim(),
      'content': content,
      'language': language,
      'caseId': caseId,
      'createdAt': now,
      'updatedAt': now,
    });
  }

  Future<int> update(
    int id, {
    required String title,
    required String content,
    required String language,
    int? caseId,
  }) async {
    _validate(title: title, content: content, language: language);
    final db = await _databaseProvider();
    // Verify the affected row at write time to catch concurrent deletion.
    if (caseId != null) await _requireCase(db, caseId);
    final now = DateTime.now().toUtc().toIso8601String();
    final changed = await db.update(
      'notes',
      {
        'title': title.trim(),
        'content': content,
        'language': language,
        'caseId': caseId,
        'updatedAt': now,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (changed != 1) throw StateError('Note no longer exists');
    return changed;
  }

  Future<int> delete(int id) async {
    final db = await _databaseProvider();
    return db.delete('notes', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> _requireCase(Database db, int caseId) async {
    final rows = await db.query(
      'cases',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [caseId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw ArgumentError.value(caseId, 'caseId', 'Case does not exist');
    }
  }
}
