import 'dart:math';

import 'package:sqflite/sqflite.dart';

enum ApiRequestOutcome { pending, success, failed }

enum _DispatchState { legacy, reserved, dispatched, cancelled, interrupted }

/// Remaining excludes consumed units. Normal availability also excludes active
/// holds and the emergency reserve. Emergency availability excludes only holds.
typedef ApiCreditBalance = ({
  int totalUnits,
  int reserveUnits,
  int consumedUnits,
  int reservedUnits,
  int remainingUnits,
  int availableUnits,
  int emergencyAvailableUnits,
});

typedef ApiUsageGroup = ({
  String provider,
  bool isSimulated,
  String requestType,
  DateTime dateUtc,
  ApiRequestOutcome outcome,
});

typedef ApiUsageTotals = ({int requests, int consumedUnits, int reservedUnits});

typedef PendingApiRequest = ({
  int id,
  String externalCaseId,
  DateTime requestedAt,
  bool mayHaveBeenDispatched,
});

class _Usage {
  _Usage(Map<String, Object?> row)
    : id = _integer(row['id'], minimum: 1),
      caseId = _name(row['externalCaseId']),
      requestType = _name(row['requestType']),
      mode = _integer(row['isSimulated']),
      units = _integer(row['costUnits']),
      outcome = _enum(ApiRequestOutcome.values, row['requestStatus']),
      dispatch = _enum(_DispatchState.values, row['dispatchState']),
      requestedAt = _timestamp(row['requestedAt']) {
    final completed = row['completedAt'];
    final pending = outcome == ApiRequestOutcome.pending;
    final failure = row['failureType'];
    if (mode > 1 ||
        (pending != (completed == null)) ||
        (completed != null && _timestamp(completed).isBefore(requestedAt)) ||
        (failure != null && outcome != ApiRequestOutcome.failed) ||
        (dispatch != _DispatchState.legacy &&
            ((units == 0 && dispatch != _DispatchState.interrupted) ||
                (outcome == ApiRequestOutcome.failed && failure == null))) ||
        (dispatch == _DispatchState.reserved && !pending) ||
        ((dispatch == _DispatchState.cancelled ||
                dispatch == _DispatchState.interrupted) &&
            outcome != ApiRequestOutcome.failed)) {
      throw const FormatException('Invalid API usage lifecycle');
    }
    if (failure != null) _name(failure);
  }

  final int id;
  final String caseId;
  final String requestType;
  final int mode;
  final int units;
  final ApiRequestOutcome outcome;
  final _DispatchState dispatch;
  final DateTime requestedAt;

  int get reserved => outcome == ApiRequestOutcome.pending ? units : 0;
  int get consumed =>
      outcome == ApiRequestOutcome.pending ||
          dispatch == _DispatchState.cancelled
      ? 0
      : units;
}

String _name(Object? value) {
  if (value is! String || value.isEmpty || value != value.trim()) {
    throw const FormatException('Invalid API accounting name');
  }
  return value;
}

int _integer(Object? value, {int minimum = 0}) {
  if (value is! int || value < minimum) {
    throw const FormatException('Invalid API accounting integer');
  }
  return value;
}

final _utcFraction = RegExp(r'(?:\.(\d{1,6}))?Z$');

String _normalizeUtcFraction(String value) =>
    value.replaceFirstMapped(_utcFraction, (match) {
      final digits = (match[1] ?? '').padRight(6, '0');
      return '.${digits}Z';
    });

DateTime _timestamp(Object? value) {
  final parsed = value is String ? DateTime.tryParse(value) : null;
  if (value is! String ||
      parsed == null ||
      !parsed.isUtc ||
      _normalizeUtcFraction(parsed.toIso8601String()) !=
          _normalizeUtcFraction(value)) {
    throw const FormatException('Invalid API accounting timestamp');
  }
  return parsed;
}

T _enum<T extends Enum>(List<T> values, Object? name) {
  return values.firstWhere(
    (value) => _stored(value) == name,
    orElse: () => throw const FormatException('Invalid API accounting state'),
  );
}

String _stored(Enum value) =>
    value.name[0].toUpperCase() + value.name.substring(1);

int _add(int left, int right) {
  final sum = left + right;
  if (sum < left) throw const FormatException('API credit total overflow');
  return sum;
}

/// One provider and billing mode within a SQLite database. Request IDs are
/// allocated by SQLite and are unique for the lifetime of that ledger.
class PersistentApiCreditRepository {
  PersistentApiCreditRepository({
    required this.databaseProvider,
    required String provider,
    required this.isSimulated,
  }) : provider = _name(provider.trim());

  static const _usage = 'judicial_api_usage';
  static const _budgets = 'judicial_api_budgets';
  static const _scope = 'provider = ? AND isSimulated = ?';

  final Future<Database> Function() databaseProvider;
  final String provider;
  final bool isSimulated;

  int get _mode => isSimulated ? 1 : 0;
  List<Object?> get _scopeArgs => [provider, _mode];

  Future<T> _transaction<T>(Future<T> Function(Transaction) action) async {
    return (await databaseProvider()).transaction(action, exclusive: true);
  }

  Future<void> configure({
    required int totalUnits,
    int reserveUnits = 0,
  }) async {
    if (reserveUnits < 0 || totalUnits < reserveUnits) {
      throw ArgumentError('Invalid API credit limits');
    }
    await _transaction((txn) async {
      await txn.insert(_budgets, {
        'provider': provider,
        'isSimulated': _mode,
        'totalUnits': totalUnits,
        'reserveUnits': reserveUnits,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<List<_Usage>> _rows(DatabaseExecutor db) async {
    final rows = await db.query(
      _usage,
      where: 'provider = ?',
      whereArgs: [provider],
    );
    return rows.where(_matchesMode).map(_Usage.new).toList();
  }

  bool _matchesMode(Map<String, Object?> row) {
    final mode = _integer(row['isSimulated']);
    if (mode > 1) throw const FormatException('Invalid API billing mode');
    return mode == _mode;
  }

  Future<ApiCreditBalance> _balance(
    DatabaseExecutor db,
    List<_Usage> rows,
  ) async {
    final budgets = await db.query(
      _budgets,
      where: 'provider = ?',
      whereArgs: [provider],
    );
    final matching = budgets.where(_matchesMode).toList();
    if (matching.length != 1) {
      throw StateError('API credit budget is missing or ambiguous');
    }
    final total = _integer(matching.single['totalUnits']);
    final reserve = _integer(matching.single['reserveUnits']);
    if (reserve > total) {
      throw const FormatException('Invalid API credit budget');
    }
    var consumed = 0;
    var reserved = 0;
    for (final row in rows) {
      consumed = _add(consumed, row.consumed);
      reserved = _add(reserved, row.reserved);
    }
    final remaining = max(0, total - consumed);
    final unallocated = max(0, remaining - reserved);
    return (
      totalUnits: total,
      reserveUnits: reserve,
      consumedUnits: consumed,
      reservedUnits: reserved,
      remainingUnits: remaining,
      availableUnits: max(0, unallocated - reserve),
      emergencyAvailableUnits: unallocated,
    );
  }

  Future<ApiCreditBalance> balance() =>
      _transaction((txn) async => _balance(txn, await _rows(txn)));

  /// Returns null for an active request for this case or insufficient credits.
  /// Emergency authorization allows use of all unallocated units.
  Future<int?> reserve({
    required String externalCaseId,
    required String requestType,
    required int costUnits,
    required DateTime now,
    bool allowEmergency = false,
  }) async {
    final caseId = _name(externalCaseId.trim());
    final type = _name(requestType.trim());
    if (costUnits <= 0) throw ArgumentError.value(costUnits, 'costUnits');
    return _transaction((txn) async {
      final rows = await _rows(txn);
      final balance = await _balance(txn, rows);
      final available = allowEmergency
          ? balance.emergencyAvailableUnits
          : balance.availableUnits;
      if (costUnits > available ||
          rows.any(
            (row) =>
                row.caseId == caseId &&
                row.outcome == ApiRequestOutcome.pending,
          )) {
        return null;
      }
      return txn.insert(_usage, {
        'provider': provider,
        'externalCaseId': caseId,
        'requestType': type,
        'costUnits': costUnits,
        'isSimulated': _mode,
        'requestStatus': 'Pending',
        'requestedAt': now.toUtc().toIso8601String(),
        'dispatchState': 'Reserved',
      });
    });
  }

  /// Exactly one caller obtains dispatch authorization. Replays are rejected.
  Future<void> markDispatched(int id) async {
    await _change(id, (row) {
      if (row.dispatch != _DispatchState.reserved) {
        throw StateError('API credit reservation cannot be dispatched');
      }
      return {'dispatchState': 'Dispatched'};
    }, validateBudget: true);
  }

  /// Returns true only for the owner that transitions a dispatched request.
  Future<bool> complete(int id, {required DateTime now, String? failureType}) {
    final outcome = failureType == null
        ? ApiRequestOutcome.success
        : ApiRequestOutcome.failed;
    if (failureType != null) _name(failureType);
    return _change(id, (row) {
      if (row.outcome != ApiRequestOutcome.pending) return null;
      if (row.dispatch != _DispatchState.dispatched) {
        throw StateError('API request has not been dispatched');
      }
      return _completion(row, now, outcome, row.dispatch, failureType);
    });
  }

  Future<bool> cancel(int id, {required DateTime now}) => _change(id, (row) {
    if (row.dispatch == _DispatchState.cancelled) return null;
    if (row.dispatch != _DispatchState.reserved) {
      throw StateError('Only an undispatched reservation can be cancelled');
    }
    return _completion(
      row,
      now,
      ApiRequestOutcome.failed,
      _DispatchState.cancelled,
      'cancelled',
    );
  });

  /// Call only after establishing the original request owner has stopped.
  /// Interrupted dispatches and legacy pending rows are assumed billed.
  Future<bool> recoverInterrupted(int id, {required DateTime now}) =>
      _change(id, (row) {
        if (row.outcome != ApiRequestOutcome.pending) return null;
        final undispatched = row.dispatch == _DispatchState.reserved;
        return _completion(
          row,
          now,
          ApiRequestOutcome.failed,
          undispatched ? _DispatchState.cancelled : _DispatchState.interrupted,
          undispatched ? 'cancelled' : 'interrupted',
        );
      });

  Map<String, Object?> _completion(
    _Usage row,
    DateTime now,
    ApiRequestOutcome outcome,
    _DispatchState dispatch,
    String? failureType,
  ) => {
    'requestStatus': _stored(outcome),
    'dispatchState': _stored(dispatch),
    'completedAt': (now.isBefore(row.requestedAt) ? row.requestedAt : now)
        .toUtc()
        .toIso8601String(),
    'failureType': failureType,
  };

  Future<bool> _change(
    int id,
    Map<String, Object?>? Function(_Usage) change, {
    bool validateBudget = false,
  }) => _transaction((txn) async {
    const identity = '$_scope AND id = ?';
    final args = [..._scopeArgs, id];
    final rows = await txn.query(_usage, where: identity, whereArgs: args);
    if (rows.length != 1) throw StateError('Unknown API request');
    final values = change(_Usage(rows.single));
    if (values == null) return false;
    // Existing holds remain authorized after a valid limit change.
    if (validateBudget) await _balance(txn, await _rows(txn));
    final updated = await txn.update(
      _usage,
      values,
      where: identity,
      whereArgs: args,
    );
    if (updated != 1) throw StateError('API request update failed');
    return true;
  });

  /// Reservations available for explicit recovery after a restart.
  Future<List<PendingApiRequest>> pendingRequests() =>
      _transaction((txn) async {
        final rows = await _rows(txn);
        return rows
            .where((row) => row.outcome == ApiRequestOutcome.pending)
            .map(
              (row) => (
                id: row.id,
                externalCaseId: row.caseId,
                requestedAt: row.requestedAt,
                mayHaveBeenDispatched: row.dispatch != _DispatchState.reserved,
              ),
            )
            .toList();
      });

  Future<Map<ApiUsageGroup, ApiUsageTotals>> summarize() =>
      _transaction((txn) async {
        final summary = <ApiUsageGroup, ApiUsageTotals>{};
        for (final row in await _rows(txn)) {
          final date = row.requestedAt;
          final group = (
            provider: provider,
            isSimulated: isSimulated,
            requestType: row.requestType,
            dateUtc: DateTime.utc(date.year, date.month, date.day),
            outcome: row.outcome,
          );
          final previous = summary[group];
          summary[group] = (
            requests: (previous?.requests ?? 0) + 1,
            consumedUnits: _add(previous?.consumedUnits ?? 0, row.consumed),
            reservedUnits: _add(previous?.reservedUnits ?? 0, row.reserved),
          );
        }
        return summary;
      });
}
