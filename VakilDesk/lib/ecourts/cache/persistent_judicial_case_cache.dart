import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/judicial_case_record.dart';
import 'judicial_cache_entry.dart';

class PersistentJudicialCaseCache {
  static const String _table = 'judicial_api_cache';

  final Future<Database> Function() databaseProvider;
  final String provider;
  final DateTime Function() clock;

  PersistentJudicialCaseCache({
    required this.databaseProvider,
    required String provider,
    DateTime Function()? clock,
  }) : provider = provider.trim(),
       clock = clock ?? DateTime.now {
    if (this.provider.isEmpty) {
      throw ArgumentError('Provider name is required');
    }
  }

  String _normalizeId(String externalCaseId) {
    final id = externalCaseId.trim();

    if (id.isEmpty) {
      throw ArgumentError('External case ID is required');
    }

    return id;
  }

  static String _timestamp(DateTime value) {
    final utc = value.toUtc();
    final iso = utc.toIso8601String();

    if (utc.microsecond == 0) {
      return '${iso.substring(0, iso.length - 1)}000Z';
    }

    return iso;
  }

  static DateTime _parseTimestamp(dynamic value) {
    if (value is! String) {
      throw const FormatException('Invalid cache timestamp');
    }

    final parsed = DateTime.tryParse(value);

    if (parsed == null || !parsed.isUtc || _timestamp(parsed) != value) {
      throw const FormatException('Invalid cache timestamp');
    }

    return parsed;
  }

  Future<void> put(JudicialCacheEntry entry) async {
    final id = _normalizeId(entry.externalCaseId);
    final db = await databaseProvider();

    await db.insert(_table, {
      'provider': provider,
      'externalCaseId': id,
      'recordJson': jsonEncode(entry.record.toJson()),
      'cachedAt': _timestamp(entry.cachedAt),
      'expiresAt': _timestamp(entry.expiresAt),
      'lastAccessedAt': _timestamp(clock()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<JudicialCacheEntry?> get(String externalCaseId) async {
    final id = _normalizeId(externalCaseId);
    final db = await databaseProvider();

    return db.transaction((txn) async {
      final rows = await txn.query(
        _table,
        where: 'provider = ? AND externalCaseId = ?',
        whereArgs: [provider, id],
        limit: 1,
      );

      if (rows.isEmpty) return null;

      final row = rows.first;

      late JudicialCacheEntry entry;

      try {
        final raw = row['recordJson'];

        if (raw is! String) {
          throw const FormatException('Invalid cached JSON');
        }

        final decoded = jsonDecode(raw);

        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Cached record must be a JSON object');
        }

        final record = JudicialCaseRecord.fromJson(decoded);

        if (record.externalCaseId.trim() != id) {
          throw const FormatException('Cached case identifier mismatch');
        }

        entry = JudicialCacheEntry(
          record: record,
          cachedAt: _parseTimestamp(row['cachedAt']),
          expiresAt: _parseTimestamp(row['expiresAt']),
        );
      } on FormatException {
        await txn.delete(
          _table,
          where: 'provider = ? AND externalCaseId = ?',
          whereArgs: [provider, id],
        );

        return null;
      } on ArgumentError {
        await txn.delete(
          _table,
          where: 'provider = ? AND externalCaseId = ?',
          whereArgs: [provider, id],
        );

        return null;
      }

      await txn.update(
        _table,
        {'lastAccessedAt': _timestamp(clock())},
        where: 'provider = ? AND externalCaseId = ?',
        whereArgs: [provider, id],
      );

      return entry;
    });
  }

  Future<bool> contains(String externalCaseId) async {
    return await get(externalCaseId) != null;
  }

  Future<void> invalidate(String externalCaseId) async {
    final id = _normalizeId(externalCaseId);
    final db = await databaseProvider();

    await db.delete(
      _table,
      where: 'provider = ? AND externalCaseId = ?',
      whereArgs: [provider, id],
    );
  }

  Future<int> count() async {
    final db = await databaseProvider();

    final rows = await db.rawQuery(
      '''
      SELECT COUNT(*)
      FROM judicial_api_cache
      WHERE provider = ?
      ''',
      [provider],
    );

    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<int> clear() async {
    final db = await databaseProvider();

    return db.delete(_table, where: 'provider = ?', whereArgs: [provider]);
  }

  Future<int> pruneExpired({required Duration retentionPeriod}) async {
    if (retentionPeriod.isNegative) {
      throw ArgumentError('Retention period cannot be negative');
    }

    final db = await databaseProvider();
    final cutoff = clock().subtract(retentionPeriod);

    return db.delete(
      _table,
      where: 'provider = ? AND expiresAt <= ?',
      whereArgs: [provider, _timestamp(cutoff)],
    );
  }

  Future<int> enforceCapacity(int maxEntries) async {
    if (maxEntries <= 0) {
      throw ArgumentError('Cache capacity must be positive');
    }

    final db = await databaseProvider();

    return db.transaction((txn) async {
      final rows = await txn.query(
        _table,
        columns: ['externalCaseId'],
        where: 'provider = ?',
        whereArgs: [provider],
        orderBy: 'lastAccessedAt DESC, externalCaseId ASC',
        offset: maxEntries,
        limit: -1,
      );

      int removed = 0;

      for (final row in rows) {
        removed += await txn.delete(
          _table,
          where: 'provider = ? AND externalCaseId = ?',
          whereArgs: [provider, row['externalCaseId']],
        );
      }

      return removed;
    });
  }
}
