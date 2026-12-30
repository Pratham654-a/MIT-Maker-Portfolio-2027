part of 'judicial_twin_service.dart';

typedef CaseRow = Map<String, Object?>;

enum ReviewAction { approve, reject, defer }

enum DifferenceKind { changed, formatting, missing, stale, identity, duplicate }

class JudicialDifference {
  final String field, current, proposed, action;
  final DifferenceKind kind;
  const JudicialDifference(
    this.field,
    this.current,
    this.proposed,
    this.kind,
    this.action,
  );
}

List<JudicialDifference> compareEvidence(
  Map<String, String> local,
  Map<String, String> incoming, {
  Map<String, String> previous = const {},
  bool stale = false,
}) {
  final differences = <JudicialDifference>[];
  for (final field in {...local.keys, ...incoming.keys, ...previous.keys}) {
    final old = local[field] ?? previous[field] ?? '';
    final next = incoming[field] ?? '';
    if (old == next && next.isEmpty) continue;
    final id = {
      'caseNumber',
      'courtName',
      'cnrNumber',
      'externalCaseId',
    }.contains(field);
    final a = CaseQuery.parse(old), b = CaseQuery.parse(next);
    final equivalent = field == 'caseNumber' && a != null && b != null
        ? a.number == b.number &&
              a.year == b.year &&
              (a.type == b.type || a.type == null || b.type == null)
        : canonical(comparisonValue(field, old)) ==
              canonical(comparisonValue(field, next));
    final kind = next.trim().isEmpty
        ? DifferenceKind.missing
        : stale
        ? DifferenceKind.stale
        : old == next
        ? DifferenceKind.duplicate
        : equivalent
        ? DifferenceKind.formatting
        : id
        ? DifferenceKind.identity
        : DifferenceKind.changed;
    differences.add(
      JudicialDifference(field, old, next, kind, switch (kind) {
        DifferenceKind.identity =>
          'Identity conflict. Stop and check the source.',
        DifferenceKind.changed =>
          field == 'nextHearingDate'
              ? 'Schedule change. Check clashes before deciding.'
              : 'Review manually. Local value retained.',
        DifferenceKind.missing =>
          'Source omitted this field. Retain previous information.',
        DifferenceKind.stale => 'Refresh before review.',
        DifferenceKind.duplicate => 'Already recorded. No update.',
        DifferenceKind.formatting => 'Equivalent presentation. No update.',
      }),
    );
  }
  return differences;
}

class TwinReview {
  final JudicialSyncState state;
  final List<CaseRow> history, snapshots;
  final List<String> clashes;
  final List<JudicialDifference> differences;
  final String? block;
  final int? sourceId;
  final DateTime? expires;
  const TwinReview(
    this.state,
    this.history,
    this.snapshots,
    this.clashes,
    this.differences,
    this.block,
    this.sourceId,
    this.expires,
  );
  int get caseId => state.local['id'] as int;
  int? get lastDecision => history.firstOrNull?['id'] as int?;
}

class JudicialWorkspace {
  final SyntheticDirectory directory;
  late final JudicialSyncService _sync = JudicialSyncService(
    database: _db,
    provider: directory.provider,
    client: directory,
    clock: directory.clock,
  );
  final _twins = JudicialTwinService.instance;
  JudicialWorkspace({SyntheticDirectory? directory})
    : directory = directory ?? SyntheticDirectory();
  Future<Database> _db() async {
    if (!AppConfig.initialized ||
        !AppConfig.current.isEvaluation ||
        AppConfig.current.databaseName != 'vakildesk_synthetic_test.db') {
      throw StateError('Only available in the evaluation workspace');
    }
    final db = await DatabaseHelper.instance.database;
    if (db.path.split(RegExp(r'[/\\]')).last != 'vakildesk_synthetic_test.db') {
      throw StateError('Unexpected storage');
    }
    return db;
  }

  Future<void> createDemo() async {
    await (await _db()).transaction((tx) async {
      for (final c in [demoA, demoB]) {
        final email = c == demoA ? 'aarav@example.com' : 'meera@example.com';
        final existing = await tx.query(
          'clients',
          where: 'name = ? COLLATE NOCASE OR email = ? COLLATE NOCASE',
          whereArgs: [c.party, email],
          limit: 1,
        );
        final cases = await tx.query(
          'cases',
          columns: ['caseNumber', 'caseYear', 'courtName'],
        );
        if (existing.isNotEmpty ||
            cases.any((row) {
              final q = CaseQuery.parse(localCaseNumber(row));
              return q?.number == c.key.number &&
                  q?.year == c.key.year &&
                  canonical(row['courtName'] as String) == canonical(c.court);
            })) {
          throw StateError('Existing demo or overlapping records. Use search.');
        }
        final client = await tx.insert('clients', {
          'name': c.party,
          'address': c == demoA
              ? 'Test Colony, Dhule'
              : 'Evaluation Street, Dhule',
          'email': email,
          'notes': 'Synthetic demonstration',
        });
        final id = await tx.insert('cases', {
          'caseNumber': c.number,
          'courtName': c.court,
          'clientName': c.party,
          'clientId': client,
          'status': 'Pending',
          'hearingDate': c == demoA ? '28/12/2026' : '30/12/2026',
        });
        await _twins.initializeTwinInTransaction(tx, id);
        await _twins.captureLocalProvenanceInTransaction(tx, id);
      }
    });
  }

  Future<List<CaseRow>> localCases() async => (await _db()).rawQuery(
    """
   SELECT c.*,t.externalCaseId,
    (SELECT e.newState FROM judicial_events e WHERE e.twinId=t.id AND e.eventType=?
       ORDER BY e.id DESC LIMIT 1) AS linkMetadata
   FROM cases c LEFT JOIN judicial_twins t ON t.caseId=c.id
   WHERE c.archivedAt IS NULL AND lower(trim(c.status))!='disposed' ORDER BY c.id""",
    [syncEvent],
  );

  bool belongsToRegister(CaseRow row) {
    final meta = row['linkMetadata'];
    if (meta is! String) return false;
    final decoded = jsonDecode(meta);
    return decoded is Map &&
        decoded['provider'] == directory.provider &&
        decoded['externalId'] == row['externalCaseId'];
  }

  Future<void> link(int id, RegistryCase confirmed) async {
    await _sync.associate(id, confirmed.id, confirmed: confirmed);
  }

  Future<TwinReview> refresh(int id) async {
    final s = await _sync.load(id);
    _requireLink(s);
    await _sync.refresh(id);
    return load(id);
  }

  RegistryCase _requireLink(JudicialSyncState state) {
    final c = syntheticRegister
        .where((r) => r.id == state.externalId)
        .firstOrNull;
    if (c == null ||
        state.provider != directory.provider ||
        !state.active ||
        c.compare(state.local, linked: state.externalId) !=
            MatchState.verified) {
      throw StateError('Check source, court, party and current case.');
    }
    return c;
  }

  Future<TwinReview> load(int id) async =>
      (await _db()).transaction((tx) => _read(tx, id));
  Future<TwinReview> _read(Transaction tx, int id) async {
    final s = await _sync.readInTransaction(tx, id);
    final c = _requireLink(s);
    final twin = s.twin['id'];
    final history = await tx.rawQuery(
      """
    SELECT r.*,d.sourceReference,d.observedAt FROM judicial_reconciliations r
    JOIN judicial_data_sources d ON d.id=r.selectedSourceId AND d.twinId=r.twinId
    WHERE r.twinId=? AND d.sourceName=? ORDER BY r.id DESC""",
      [twin, directory.provider],
    );
    final sources = await tx.query(
      'judicial_data_sources',
      where: 'twinId=? AND sourceType=? AND sourceName=?',
      whereArgs: [twin, syncSource, directory.provider],
      orderBy: 'id DESC',
    );
    final snapshots = <CaseRow>[];
    final groups = <String, Map<String, String>>{};
    for (final row in sources) {
      final ref = row['sourceReference'] as String;
      final fields = groups.putIfAbsent(ref, () => {});
      fields[row['fieldName'] as String] = row['fieldValue'] as String;
    }
    for (final entry in groups.entries) {
      final meta = jsonDecode(entry.key) as Map<String, dynamic>;
      snapshots.add({...meta, ...entry.value});
    }
    final date = s.values['nextHearingDate'];
    final evidence = sources
        .where(
          (r) =>
              r['sourceReference'] == s.reference &&
              r['fieldName'] == 'nextHearingDate',
        )
        .firstOrNull;
    final sourceId = evidence?['id'] as int?;
    final previous = groups.entries
        .where((e) => e.key != s.reference)
        .firstOrNull
        ?.value;
    final now = directory.clock().toUtc();
    final fetched = DateTime.tryParse(s.lastRetrieved ?? '');
    DateTime? expires;
    if (fetched != null && date != null && _twins._isValidHearingDate(date)) {
      final p = date.split('/').map(int.parse).toList();
      final record = JudicialCaseRecord(
        externalCaseId: c.id,
        caseNumber: c.number,
        courtName: c.court,
        sourceName: directory.provider,
        fetchedAt: fetched,
        nextHearingDate: DateTime(p[2], p[1], p[0]),
        caseStatus: s.values['status'],
      );
      expires = fetched.add(
        const HearingAwareRefreshPolicy()
            .evaluate(record, referenceDate: fetched)
            .ttl,
      );
    }
    final stale =
        s.twin['syncStatus'] == 'Error' ||
        fetched?.isAfter(now) == true ||
        (expires != null && !now.isBefore(expires));
    final differences = compareEvidence(
      {
        'nextHearingDate': s.local['hearingDate']?.toString() ?? '',
        'caseNumber': localCaseNumber(s.local),
        for (final key in ['courtName', 'status'])
          key: s.local[key] as String,
      },
      s.values,
      previous: previous ?? {},
      stale: stale,
    );
    final clashes = <String>[];
    if (date != null) {
      for (final row in await tx.query(
        'cases',
        columns: ['caseNumber', 'hearingDate'],
        where:
            "id!=? AND archivedAt IS NULL AND lower(trim(status))!='disposed'",
        whereArgs: [id],
      )) {
        if (comparisonValue(
              'nextHearingDate',
              row['hearingDate']?.toString() ?? '',
            ) ==
            date) {
          clashes.add(row['caseNumber'] as String);
        }
      }
    }
    final decided = history.any(
      (r) =>
          r['selectedSourceId'] == sourceId &&
          ['Approved', 'Rejected'].contains(r['decisionStatus']),
    );
    final block = stale
        ? 'Unavailable or stale evidence. Refresh before review.'
        : s.reference == null
        ? 'Refresh to retrieve a synthetic snapshot.'
        : s.metadata['twinVersion'] != s.twin['twinVersion']
        ? 'Case changed. Refresh and compare again.'
        : differences.any((d) => d.kind == DifferenceKind.identity) ||
              s.values['caseNumber'] == null ||
              s.values['courtName'] == null
        ? 'Identity conflict. Check the linked record.'
        : sourceId == null || expires == null
        ? 'No valid hearing date. Keep local information.'
        : evidence?['verificationStatus'] == 'Disputed'
        ? 'Evidence disputed. Review provenance.'
        : decided
        ? 'This snapshot already has a final decision.'
        : !differences.any(
            (d) =>
                d.field == 'nextHearingDate' &&
                d.kind == DifferenceKind.changed,
          )
        ? 'No hearing change to apply.'
        : null;
    return TwinReview(
      s,
      history,
      snapshots,
      clashes,
      differences,
      block,
      sourceId,
      expires,
    );
  }

  Future<void> decide(
    TwinReview seen,
    ReviewAction action,
    String reason,
  ) async {
    if (reason.trim().isEmpty || reason.length > 240 || seen.block != null) {
      throw StateError('Review and give a reason.');
    }
    final db = await _db();
    await db.transaction((tx) async {
      final current = await _read(tx, seen.caseId);
      final s = current.state;
      if (current.block != null ||
          current.lastDecision != seen.lastDecision ||
          s.revision != seen.state.revision ||
          current.sourceId != seen.sourceId ||
          s.twin['twinVersion'] != seen.state.twin['twinVersion'] ||
          !mapEquals(s.values, seen.state.values) ||
          !mapEquals(s.local, seen.state.local) ||
          !listEquals(current.clashes, seen.clashes)) {
        throw StateError('Review changed. Reload before deciding.');
      }
      final now = DateTime.now().toUtc().toIso8601String();
      const actor = 'Evaluation reviewer';
      final approve = action == ReviewAction.approve;
      final request = await tx.insert('judicial_reconciliations', {
        'twinId': s.twin['id'],
        'fieldName': 'nextHearingDate',
        'previousValue': s.local['hearingDate'],
        'proposedValue': s.values['nextHearingDate'],
        'selectedSourceId': current.sourceId,
        'createdAt': now,
        'decisionStatus': approve
            ? 'Pending'
            : action == ReviewAction.reject
            ? 'Rejected'
            : 'Deferred',
        if (!approve) ...{
          'decisionReason': reason.trim(),
          'reviewedBy': actor,
          'reviewedAt': now,
        },
      });
      if (!approve) return;
      final changed = await tx.update(
        'judicial_data_sources',
        {
          'verificationStatus': 'Verified',
          'verifiedBy': actor,
          'verifiedAt': now,
        },
        where: "id=? AND twinId=? AND sourceReference=? AND verificationStatus!='Disputed'",
        whereArgs: [current.sourceId, s.twin['id'], s.reference],
      );
      if (changed != 1) throw StateError('Source no longer eligible');
      final plan = await _twins._prepareReconciliationApproval(
        tx,
        seen.caseId,
        request,
        directoryReview: true,
      );
      await _twins._applyApprovedReconciliation(
        txn: tx,
        caseId: seen.caseId,
        twinId: s.twin['id'] as int,
        reconciliationId: request,
        request: plan['request'],
        currentState: plan['currentState'],
        latestSnapshot: plan['latestSnapshot'],
        reason: reason.trim(),
        reviewedBy: actor,
      );
    });
  }
}
