import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/ecourts/services/case_directory.dart';
import 'package:vakildesk/ecourts/models/api_failure.dart';

class _NeverRead implements CredentialHandle {
  @override
  bool get configured => throw StateError('Must not be touched');
}

void main() {
  test('offline contract maps normalized snapshots, preserves provenance and blocks live access', () async {
    const mapping = SyntheticContract();
    final t = DateTime.utc(2026, 12, 22);
    final fixture = await SyntheticDirectory(clock: () => t)
        .fetchCase(externalCaseId: demoA.id);
    final restored = mapping.normalize(fixture.toJson());
    expect(restored.toJson(), fixture.toJson());
    expect(restored.courtroom, 'Test room 2');
    expect(restored.hearingPurpose, 'Synthetic review');
    expect(
      () => mapping.normalize({...fixture.toJson(), 'sourceName': 'Unknown'}),
      throwsA(isA<ApiFailure>()),
    );
    expect(
      () => mapping.normalize({...fixture.toJson(), 'caseNumber': null}),
      throwsA(isA<ApiFailure>()),
    );
    expect(mapping.translate(429).retryAfter, const Duration(minutes: 2));
    expect(mapping.translate(401).isRetryable, isFalse);
    final live = ECourtsBoundary(credentials: _NeverRead(), mapping: mapping);
    await expectLater(
      live.fetchCase(externalCaseId: demoA.id),
      throwsA(isA<ApiFailure>()),
    );
  });
  final registry = SyntheticDirectory();
  test('preserves raw terms without guessing year, type or jurisdiction', () {
    const raw = '  rcc   104 / 2026 ';
    final key = CaseQuery.parse(raw)!;
    expect(key.original, raw);
    expect(key.type, 'RCC');
    expect(registry.search(raw).candidates.single, demoA);
    expect(registry.search('104').candidates.length, 3);
    expect(CaseQuery.parse('104')!.year, isNull);
    expect(registry.search('104 / 2026').identity, MatchState.ambiguous);
    expect(
      registry.search('104/2026', jurisdiction: 'dhule').candidates.single,
      demoA,
    );
    expect(
      registry
          .search('104/2026', preferredId: 'TEST-OTHER-104')
          .candidates
          .first
          .id,
      'TEST-OTHER-104',
    );
    for (final v in ['', '-104', '0', '104/26', '104/2026/12', '1 OR 1']) {
      expect(registry.search(v).outcome, Lookup.invalid);
    }
    expect(registry.search('104/2024').outcome, Lookup.noMatch);
  });
  test('identity requires complete local evidence and no conflicting link', () {
    final local = {
      'caseNumber': '104 / 2026',
      'courtName': demoA.court,
      'clientName': demoA.party,
    };
    expect(demoA.compare(local), MatchState.strong);
    expect(demoA.compare(local, linked: demoA.id), MatchState.verified);
    expect(demoA.compare(local, linked: demoB.id), MatchState.conflicting);
    for (final entry in [
      {'caseNumber': '104/2025'},
      {'caseNumber': 'CIV 104/2026'},
      {'courtName': demoB.court},
      {'clientName': demoB.party},
    ]) {
      expect(demoA.compare({...local, ...entry}), MatchState.conflicting);
    }
    expect(
      demoA.compare({...local, 'caseNumber': '104'}),
      MatchState.insufficient,
    );
  });
  test('duplicate and contradictory records are distinct', () {
    expect(
      SyntheticDirectory(records: [demoA, demoA])
          .search('104')
          .candidates
          .length,
      1,
    );
    const rival = RegistryCase(
      'TEST-CASE-104-2026',
      '104/2026',
      'Other',
      'Dhule',
      'RCC',
      'Example',
      29,
    );
    expect(
      SyntheticDirectory(records: [demoA, rival]).search('104').outcome,
      Lookup.conflicting,
    );
    expect(
      SyntheticDirectory(
        records: [const RegistryCase('', '104', '', '', '', '', 1)],
      ).search('104').outcome,
      Lookup.incomplete,
    );
  });
  test(
    'failure fixtures never invent results and live transport is locked',
    () async {
      for (final f in [
        Lookup.network,
        Lookup.limited,
        Lookup.unavailable,
        Lookup.exhausted,
        Lookup.incomplete,
        Lookup.conflicting,
        Lookup.noMatch,
      ]) {
        final provider = SyntheticDirectory(fault: f);
        expect(provider.search('104').candidates, isEmpty);
        await expectLater(
          provider.fetchCase(externalCaseId: demoA.id),
          throwsA(isA<ApiFailure>()),
        );
      }
      final now = DateTime.utc(2026, 12, 23);
      final stale = await SyntheticDirectory(
        clock: () => now,
        fault: Lookup.stale,
      ).fetchCase(externalCaseId: demoA.id);
      expect(now.difference(stale.fetchedAt).inDays, 10);
      const live = ECourtsBoundary();
      expect(live.enabled, isFalse);
      await expectLater(
        live.fetchCase(externalCaseId: demoA.id),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.type,
            'reason',
            ApiFailureType.forbidden,
          ),
        ),
      );
    },
  );
}
