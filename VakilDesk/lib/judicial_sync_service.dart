import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'database_helper.dart';
import 'app_config.dart';
import 'judicial_twin_service.dart';
import 'ecourts/services/case_directory.dart';
import 'ecourts/cache/judicial_case_cache.dart';
import 'ecourts/cache/persistent_api_credit_repository.dart';
import 'ecourts/cache/persistent_judicial_case_cache.dart';
import 'ecourts/models/api_failure.dart';
import 'ecourts/models/judicial_retrieval_result.dart';
import 'ecourts/services/judicial_api_client.dart';
import 'ecourts/services/judicial_retrieval_service.dart';
import 'ecourts/services/mock_judicial_api_client.dart';

String comparisonValue(String field, String value) {
  final text = value.trim();
  if (field == 'cnrNumber') return text.toUpperCase();
  if (field != 'nextHearingDate') return text;
  final m = RegExp(r'^(\d{1,4})[-/.](\d{1,2})[-/.](\d{1,4})(?:[T ].*)?$')
      .firstMatch(text);
  if (m == null) return text;
  final iso = m[1]!.length == 4;
  final y = int.parse(m[iso ? 1 : 3]!);
  final d = int.parse(m[iso ? 3 : 1]!);
  final month = int.parse(m[2]!);
  final date = DateTime.utc(y, month, d);
  return date.year == y && date.month == month && date.day == d
      ? _date(date)
      : text;
}

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String _stamp(DateTime time) => time.toUtc().toIso8601String();
typedef _Row = Map<String, Object?>;

List<String> _conflicts(_Row local, Map<String, String> fields) {
  final conflicts = <String>[];
  for (final e in fields.entries) {
    final value = e.key == 'caseNumber'
        ? localCaseNumber(local)
        : local[e.key == 'nextHearingDate' ? 'hearingDate' : e.key] as String?;
    if (value != null &&
        value.trim().isNotEmpty &&
        comparisonValue(e.key, value) != comparisonValue(e.key, e.value)) {
      conflicts.add(e.key);
    }
  }
  return conflicts;
}

class JudicialSyncState {
  final Map<String, Object?> twin, local, metadata;
  final int? revision;
  final String message;
  final String? reference;
  final Map<String, String> values;
  JudicialSyncState(
    this.twin,
    this.local,
    this.metadata,
    this.revision,
    this.message,
    this.reference,
    this.values,
  );
  String? get provider => metadata['provider'] as String?;
  String? get externalId => twin['externalCaseId'] as String?;
  String? get lastRetrieved => twin['lastSyncedAt'] as String?;
  bool get active =>
      local['archivedAt'] == null &&
      local['status'].toString().trim().toLowerCase() != 'disposed';
  List<String> get conflicts => _conflicts(local, values);
  String get status {
    if (!active) return 'Archived or disposed';
    if (twin['syncStatus'] == 'Error') return 'Error';
    if (reference == null) {
      return externalId == null ? 'No association' : 'Awaiting refresh';
    }
    return conflicts.isEmpty ? 'Retrieved' : 'Conflict';
  }
}

// Only the latest event's reference participates in reconciliation.
const syncEvent = 'SimulatedJudicialSync';
const syncSource = 'Simulated API';

class JudicialSyncService {
  static final instance = JudicialSyncService(
    database: () => DatabaseHelper.instance.database,
    provider: 'Synthetic Judicial API',
    client: MockJudicialApiClient(),
  );
  final Future<Database> Function() database;
  final String provider;
  final JudicialRetrievalService _retrieval;
  final _pending = <int, Future<JudicialSyncState>>{};
  JudicialSyncService({
    required this.database,
    required this.provider,
    required JudicialApiClient client,
    DateTime Function()? clock,
  }) : _retrieval = JudicialRetrievalService(
         apiClient: client,
         cache: JudicialCaseCache(),
         clock: clock,
         persistentCache: PersistentJudicialCaseCache(
           databaseProvider: database,
           provider: provider,
           clock: clock,
         ),
         creditRepository: PersistentApiCreditRepository(
           databaseProvider: database,
           provider: provider,
           isSimulated: true,
         ),
       ) {
    if (provider != provider.trim()) throw ArgumentError('Invalid provider');
  }
  static bool validId(String id) =>
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:/-]{0,127}$').hasMatch(id);
  Future<JudicialSyncState> load(int caseId) async =>
      (await database()).transaction((tx) => _read(tx, caseId));

  Future<JudicialSyncState> _read(Transaction tx, int caseId) async {
    final local = (await tx.query(
      'cases',
      where: 'id = ?',
      whereArgs: [caseId],
    )).single;
    final twin = (await tx.query(
      'judicial_twins',
      where: 'caseId = ?',
      whereArgs: [caseId],
    )).single;
    final event = (await tx.query(
      'judicial_events',
      where: 'twinId = ? AND eventType = ?',
      whereArgs: [twin['id'], syncEvent],
      orderBy: 'id DESC',
      limit: 1,
    )).firstOrNull;
    final ref = event?['sourceReference'] as String?;
    final meta = event == null
        ? <String, dynamic>{}
        : jsonDecode(event['newState'] as String) as Map<String, dynamic>;
    if (event != null && meta['externalId'] != twin['externalCaseId']) {
      throw StateError('Association changed');
    }
    final values = <String, String>{};
    if (ref != null) {
      for (final row in await tx.query(
        'judicial_data_sources',
        where: 'twinId = ? AND sourceType = ? AND sourceReference = ?',
        whereArgs: [twin['id'], syncSource, ref],
      )) {
        values[row['fieldName'] as String] = row['fieldValue'] as String;
      }
    }
    return JudicialSyncState(
      twin,
      local,
      meta,
      event?['id'] as int?,
      event?['description'] as String? ?? '',
      ref,
      values,
    );
  }

  Future<JudicialSyncState> readInTransaction(Transaction tx, int caseId) =>
      _read(tx, caseId);

  Future<JudicialSyncState> associate(
    int caseId,
    String input, {
    RegistryCase? confirmed,
  }) async {
    final id = input.trim();
    if (!validId(id)) throw ArgumentError('Invalid external identifier');
    return (await database()).transaction((tx) async {
      if (provider == SyntheticDirectory.name) {
        if (!AppConfig.initialized ||
            !AppConfig.current.isEvaluation ||
            AppConfig.current.databaseName != 'vakildesk_synthetic_test.db') {
          throw StateError(
            'Only the evaluation register may create this link.',
          );
        }
        await JudicialTwinService.instance.initializeTwinInTransaction(
          tx,
          caseId,
        );
      }
      final state = await _read(tx, caseId);
      if (!state.active) throw StateError('Inactive case');
      if (provider == SyntheticDirectory.name) {
        if (!AppConfig.current.isEvaluation ||
            confirmed == null ||
            confirmed.id != id ||
            !syntheticRegister.any(confirmed.sameAs) ||
            confirmed.compare(state.local, linked: state.externalId) !=
                MatchState.strong ||
            state.externalId != null) {
          throw StateError('Confirm an unlinked, matching synthetic case');
        }
        final other = await tx.query(
          'judicial_twins',
          columns: ['id'],
          where: 'externalCaseId = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (other.isNotEmpty) throw StateError('Source already linked');
      } else if (state.provider == SyntheticDirectory.name) {
        throw StateError('Protected register association');
      }
      if (state.externalId == id && state.provider == provider) return state;
      // Never refill a configured or exhausted simulation budget.
      await tx.insert('judicial_api_budgets', {
        'provider': provider,
        'isSimulated': 1,
        'totalUnits': 100,
        'reserveUnits': 0,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      return _save(
        tx,
        state,
        id,
        'PendingSync',
        'External identifier linked.',
        'Unavailable',
        null,
        null,
      );
    });
  }

  Future<JudicialSyncState> refresh(int caseId) => _pending.putIfAbsent(
    caseId,
    () => _refresh(caseId).whenComplete(() {
      _pending.remove(caseId);
    }),
  );

  Future<JudicialSyncState> _refresh(int caseId) async {
    final before = await load(caseId);
    final id = before.externalId;
    if (!before.active ||
        id == null ||
        !validId(id) ||
        before.provider != provider) {
      throw StateError('Active provider association required');
    }
    // Retrieval owns its transactions. A retry can replay the persistent cache
    // if the application stops before the atomic Twin write.
    final result = await _retrieval.retrieveCase(externalCaseId: id);
    return (await database()).transaction((tx) async {
      final state = await _read(tx, caseId);
      if (!state.active ||
          state.revision != before.revision ||
          state.externalId != id) {
        return state;
      }
      final record = result.record;
      Future<JudicialSyncState> reject(String message) => _save(
        tx,
        state,
        id,
        'Error',
        message,
        result.isStale ? 'Stale' : 'Unavailable',
        state.reference,
        state.lastRetrieved,
      );
      if (record == null) return reject(_outcome(result));
      if (record.externalCaseId.trim() != id ||
          record.fetchedAt.isAfter(_retrieval.clock()) ||
          (record.sourceUpdatedAt?.isAfter(record.fetchedAt) ?? false)) {
        return reject('Invalid response identity or time.');
      }
      final fetched = _stamp(record.fetchedAt);
      final updated = record.sourceUpdatedAt;
      final fields = <String, String>{
        'caseNumber': record.caseNumber.trim(),
        'courtName': record.courtName.trim(),
        if (record.caseStatus?.trim().isNotEmpty ?? false)
          'status': record.caseStatus!.trim(),
        if (record.cnrNumber?.trim().isNotEmpty ?? false)
          'cnrNumber': record.cnrNumber!.trim(),
        if (record.courtroom?.trim().isNotEmpty ?? false)
          'courtroom': record.courtroom!.trim(),
        if (record.hearingPurpose?.trim().isNotEmpty ?? false)
          'hearingPurpose': record.hearingPurpose!.trim(),
        if (record.nextHearingDate != null)
          'nextHearingDate': _date(record.nextHearingDate!),
      };
      final freshness = result.isStale
          ? 'Stale'
          : result.status == JudicialRetrievalStatus.freshCache
          ? 'Fresh cache'
          : 'Fresh retrieval';
      final ref = jsonEncode({
        'provider': provider,
        'externalId': id,
        'retrieved': fetched,
        'updated': updated == null ? null : _stamp(updated),
      });
      final previous = state.reference == null
          ? null
          : jsonDecode(state.reference!);
      final priorUpdate = DateTime.tryParse(previous?['updated'] ?? '');
      final same = state.lastRetrieved == fetched;
      if (previous != null &&
          (record.fetchedAt.isBefore(DateTime.parse(state.lastRetrieved!)) ||
              (priorUpdate != null &&
                  (updated == null || updated.isBefore(priorUpdate))) ||
              (same && state.reference != ref) ||
              (!same && result.isStale))) {
        return reject('Older or inconsistent response ignored.');
      }
      final existing = await tx.query(
        'judicial_data_sources',
        where: 'twinId = ? AND sourceType = ? AND sourceReference = ?',
        whereArgs: [state.twin['id'], syncSource, ref],
      );
      if (existing.isNotEmpty &&
          (existing.length != fields.length ||
              existing.any(
                (row) =>
                    fields[row['fieldName']] != row['fieldValue'] ||
                    row['sourceName'] != record.sourceName,
              ))) {
        return reject('Inconsistent response ignored.');
      }
      if (existing.isEmpty) {
        final now = _stamp(_retrieval.clock());
        for (final entry in fields.entries) {
          await tx.insert('judicial_data_sources', {
            'twinId': state.twin['id'],
            'sourceType': syncSource,
            'sourceName': record.sourceName,
            'sourceReference': ref,
            'fieldName': entry.key,
            'fieldValue': entry.value,
            'observedAt': fetched,
            'recordedAt': now,
            'verificationStatus': 'Unverified',
          });
        }
      }
      final conflict = _conflicts(state.local, fields).isNotEmpty;
      return _save(
        tx,
        state,
        id,
        result.isStale
            ? 'Error'
            : conflict
            ? 'Conflict'
            : 'Synced',
        _outcome(result),
        freshness,
        ref,
        fetched,
      );
    });
  }

  Future<JudicialSyncState> _save(
    Transaction tx,
    JudicialSyncState state,
    String id,
    String status,
    String message,
    String freshness,
    String? ref,
    String? fetched,
  ) async {
    final now = _stamp(_retrieval.clock());
    final count = await tx.update(
      'judicial_twins',
      {
        'externalCaseId': id,
        'syncStatus': status,
        'lastSyncedAt': fetched,
        'updatedAt': now,
      },
      where: 'id = ?',
      whereArgs: [state.twin['id']],
    );
    if (count != 1) throw StateError('Twin unavailable');
    await tx.insert('judicial_events', {
      'twinId': state.twin['id'],
      'eventType': syncEvent,
      'title': 'Simulated judicial data • $status',
      'description': message,
      'eventTime': now,
      'recordedAt': now,
      'sourceType': syncSource,
      'sourceReference': ref,
      'newState': jsonEncode({
        'provider': provider,
        'externalId': id,
        'freshness': freshness,
        'attempted': now,
        'twinVersion': state.twin['twinVersion'],
      }),
    });
    return _read(tx, state.twin['caseId'] as int);
  }

  String _outcome(JudicialRetrievalResult result) {
    final reason = switch (result.failure?.type) {
      ApiFailureType.unauthorized ||
      ApiFailureType.forbidden => 'Authentication blocked. Review access.',
      ApiFailureType.rateLimited => 'Rate limited.',
      ApiFailureType.budgetExceeded => 'No available simulation credits.',
      ApiFailureType.network ||
      ApiFailureType.timeout => 'Network unavailable.',
      ApiFailureType.notFound => 'Identifier not found.',
      ApiFailureType.invalidResponse => 'Invalid judicial response.',
      _ => '',
    };
    final retry = result.nextRetryAt;
    return [
      result.message,
      if (reason.isNotEmpty) reason,
      if (retry != null) 'Retry after ${retry.toLocal()}',
    ].join(' ');
  }
}
