import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../models/api_failure.dart';
import '../models/judicial_failure_state.dart';
import '../policies/failure_aware_refresh_policy.dart';

class JudicialFailureAttempt {
  JudicialFailureAttempt._(
    this._provider,
    this._id,
    this._marker,
    this._previous,
    this.startedAt,
    this.consecutiveFailures,
  );

  final String _provider;
  final String _id;
  final String _marker;
  final Map<String, Object?>? _previous;
  final DateTime startedAt;
  final int consecutiveFailures;
}

class PersistentJudicialFailureRepository {
  PersistentJudicialFailureRepository({
    required this.databaseProvider,
    required String provider,
  }) : provider = provider.trim() {
    if (this.provider.isEmpty) throw ArgumentError('Provider name is required');
  }

  static const _table = 'judicial_api_failures';
  static const _identity = 'provider = ? AND externalCaseId = ?';
  static final _pending = RegExp(r'^pending:[0-9a-f]{32}$');
  static final _random = Random.secure();

  final Future<Database> Function() databaseProvider;
  final String provider;

  String _id(String value) {
    final id = value.trim();
    if (id.isEmpty) throw ArgumentError('External case ID is required');
    return id;
  }

  Future<Map<String, Object?>?> _read(DatabaseExecutor db, String id) async {
    final rows = await db.query(
      _table,
      where: _identity,
      whereArgs: [provider, id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  }

  static DateTime _parseUtc(Object? value) {
    final parsed = value is String ? DateTime.tryParse(value) : null;
    if (parsed == null || !parsed.isUtc || parsed.toIso8601String() != value) {
      throw const FormatException('Invalid judicial failure timestamp');
    }
    return parsed;
  }

  static int? _statusCode(Object? value) {
    if (value == null) return null;
    if (value is! int || value < 100 || value > 599) {
      throw const FormatException('Invalid judicial failure HTTP status');
    }
    return value;
  }

  JudicialFailureState _decode(Map<String, Object?> row) {
    final count = row['consecutiveFailures'];
    final typeName = row['failureType'];
    final allowed = row['retryAllowed'];
    if (count is! int ||
        count < 1 ||
        typeName is! String ||
        allowed is! int ||
        (allowed != 0 && allowed != 1)) {
      throw const FormatException('Invalid judicial failure state');
    }

    final failedAt = _parseUtc(row['lastFailedAt']);
    final deadlineValue = row['nextRetryAt'];
    final deadline = deadlineValue == null ? null : _parseUtc(deadlineValue);
    final status = _statusCode(row['statusCode']);
    final isPending = _pending.hasMatch(typeName);
    final type = isPending
        ? ApiFailureType.unknown
        : ApiFailureType.values.asNameMap()[typeName];
    if (type == null || (isPending && status != null)) {
      throw const FormatException('Invalid judicial failure type');
    }

    final reason = isPending
        ? 'Judicial request is in progress or was interrupted'
        : allowed == 1
        ? 'Adaptive backoff: ${type.name}'
        : 'Manual intervention required: ${type.name}';
    final failure = ApiFailure(type: type, message: reason, statusCode: status);
    if (allowed == 1
        ? !failure.isRetryable ||
              deadline == null ||
              !deadline.isAfter(failedAt)
        : deadline != null) {
      throw const FormatException('Invalid judicial retry restriction');
    }

    return JudicialFailureState(
      consecutiveFailures: count,
      lastFailure: failure,
      lastFailedAt: failedAt,
      decision: FailureRefreshDecision(
        retryAllowed: allowed == 1,
        reason: reason,
        nextRetryAt: deadline,
        retryDelay: deadline?.difference(failedAt),
      ),
    );
  }

  /// Malformed rows are retained and reported as errors to block refresh.
  Future<JudicialFailureState?> get(String externalCaseId) async {
    final id = _id(externalCaseId);
    final row = await _read(await databaseProvider(), id);
    return row == null ? null : _decode(row);
  }

  /// Atomically checks eligibility and durably reserves the provider/case.
  /// A null attempt with an eligible or absent state means budget was unavailable.
  Future<
    ({
      JudicialFailureAttempt? attempt,
      JudicialFailureState? state,
      bool restricted,
    })
  >
  beginAttempt(
    String externalCaseId, {
    required DateTime Function() clock,
    required bool Function() canSpend,
  }) async {
    final id = _id(externalCaseId);
    final db = await databaseProvider();
    return db.transaction((txn) async {
      final row = await _read(txn, id);
      final state = row == null ? null : _decode(row);
      final now = clock().toUtc();
      final restricted = state != null && !state.canRetryAt(now);
      if (restricted || !canSpend()) {
        return (attempt: null, state: state, restricted: restricted);
      }

      final count = (state?.consecutiveFailures ?? 0) + 1;
      if (count < 1) throw StateError('Judicial failure count overflow');
      final marker =
          'pending:${List.generate(16, (_) {
            return _random.nextInt(256).toRadixString(16).padLeft(2, '0');
          }).join()}';
      await txn.insert(_table, {
        'provider': provider,
        'externalCaseId': id,
        'consecutiveFailures': count,
        'failureType': marker,
        'lastFailedAt': now.toIso8601String(),
        'retryAllowed': 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return (
        attempt: JudicialFailureAttempt._(
          provider,
          id,
          marker,
          row,
          now,
          count,
        ),
        state: state,
        restricted: false,
      );
    });
  }

  Future<JudicialFailureState> recordFailure(
    JudicialFailureAttempt attempt, {
    required ApiFailure failure,
    required DateTime failedAt,
    required FailureAwareRefreshPolicy policy,
  }) async {
    // Rolling the wall clock back during a request cannot shorten its delay.
    final at = failedAt.isBefore(attempt.startedAt)
        ? attempt.startedAt
        : failedAt.toUtc();
    final decision = policy.evaluate(
      failure: failure,
      consecutiveFailures: attempt.consecutiveFailures,
      failedAt: at,
    );
    final values = <String, Object?>{
      'consecutiveFailures': attempt.consecutiveFailures,
      'failureType': failure.type.name,
      'statusCode': failure.statusCode,
      'lastFailedAt': at.toIso8601String(),
      'retryAllowed': decision.retryAllowed ? 1 : 0,
      'nextRetryAt': decision.nextRetryAt?.toUtc().toIso8601String(),
    };
    _decode(values);
    final db = await databaseProvider();
    final updated = await db.update(
      _table,
      values,
      where: '$_identity AND failureType = ?',
      whereArgs: _attemptArgs(attempt),
    );
    _requireOne(updated);
    return JudicialFailureState(
      consecutiveFailures: attempt.consecutiveFailures,
      lastFailure: failure,
      lastFailedAt: at,
      decision: decision,
    );
  }

  List<String> _attemptArgs(JudicialFailureAttempt attempt) {
    if (attempt._provider != provider) {
      throw ArgumentError('Judicial attempt belongs to another provider');
    }
    return [provider, attempt._id, attempt._marker];
  }

  void _requireOne(int rows) {
    if (rows != 1) throw StateError('Judicial request reservation changed');
  }

  Future<void> completeSuccess(JudicialFailureAttempt attempt) async {
    final db = await databaseProvider();
    final deleted = await db.delete(
      _table,
      where: '$_identity AND failureType = ?',
      whereArgs: _attemptArgs(attempt),
    );
    _requireOne(deleted);
  }

  /// Restores the prior restriction when no API request was sent.
  Future<void> cancelAttempt(JudicialFailureAttempt attempt) async {
    final previous = attempt._previous;
    if (previous == null) return completeSuccess(attempt);
    final db = await databaseProvider();
    final updated = await db.update(
      _table,
      previous,
      where: '$_identity AND failureType = ?',
      whereArgs: _attemptArgs(attempt),
    );
    _requireOne(updated);
  }

  /// Explicit administrative recovery for a provider/case.
  Future<void> clear(String externalCaseId) async {
    final id = _id(externalCaseId);
    final db = await databaseProvider();
    await db.delete(_table, where: _identity, whereArgs: [provider, id]);
  }
}
