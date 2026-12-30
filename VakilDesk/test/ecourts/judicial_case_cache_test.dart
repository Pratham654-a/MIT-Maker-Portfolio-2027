import 'package:flutter_test/flutter_test.dart';

import 'package:vakildesk/ecourts/cache/judicial_cache_entry.dart';
import 'package:vakildesk/ecourts/cache/judicial_case_cache.dart';
import 'package:vakildesk/ecourts/models/judicial_case_record.dart';

void main() {
  final now = DateTime.utc(2026, 12, 9, 12);

  JudicialCacheEntry createEntry(
    String id, {
    Duration ttl = const Duration(hours: 24),
  }) {
    return JudicialCacheEntry(
      record: JudicialCaseRecord(
        externalCaseId: id,
        caseNumber: '104/2026',
        courtName: 'District Court,Dhule',
        sourceName: 'Synthetic Judicial API',
        fetchedAt: now,
        nextHearingDate: DateTime(2026, 12, 30),
      ),
      cachedAt: now,
      expiresAt: now.add(ttl),
    );
  }

  group('Judicial cache entry', () {
    test('01 - Fresh entry accepted', () {
      final entry = createEntry('A');

      expect(entry.isFreshAt(now), isTrue);
    });

    test('02 - Entry remains fresh before expiry', () {
      final entry = createEntry('A');

      expect(entry.isFreshAt(now.add(const Duration(hours: 23))), isTrue);
    });

    test('03 - Entry expires at exact deadline', () {
      final entry = createEntry('A');

      expect(entry.isFreshAt(now.add(const Duration(hours: 24))), isFalse);
    });

    test('04 - Expired entry detected', () {
      final entry = createEntry('A');

      expect(entry.isFreshAt(now.add(const Duration(hours: 25))), isFalse);
    });

    test('05 - Cache age calculated correctly', () {
      final entry = createEntry('A');

      expect(
        entry.ageAt(now.add(const Duration(hours: 5))),
        const Duration(hours: 5),
      );
    });

    test('06 - Negative cache age prevented', () {
      final entry = createEntry('A');

      expect(
        entry.ageAt(now.subtract(const Duration(hours: 1))),
        Duration.zero,
      );
    });

    test('07 - Future cache entry is not fresh', () {
      final entry = createEntry('A');

      expect(
        entry.isFreshAt(now.subtract(const Duration(minutes: 1))),
        isFalse,
      );
    });

    test('08 - Zero TTL rejected', () {
      expect(() => createEntry('A', ttl: Duration.zero), throwsArgumentError);
    });

    test('09 - Negative TTL rejected', () {
      expect(
        () => createEntry('A', ttl: const Duration(hours: -1)),
        throwsArgumentError,
      );
    });
  });

  group('Judicial case cache', () {
    late JudicialCaseCache cache;

    setUp(() {
      cache = JudicialCaseCache(maxEntries: 3);
    });

    test('10 - Empty cache initialized', () {
      expect(cache.size, 0);
    });

    test('11 - Case successfully cached', () {
      cache.put(createEntry('A'));

      expect(cache.size, 1);
      expect(cache.contains('A'), isTrue);
    });

    test('12 - Cached case successfully retrieved', () {
      cache.put(createEntry('A'));

      expect(cache.get('A')?.externalCaseId, 'A');
    });

    test('13 - Missing case returns null', () {
      expect(cache.get('UNKNOWN'), isNull);
    });

    test('14 - Existing entry replaced', () {
      cache.put(createEntry('A'));

      final updated = createEntry('A', ttl: const Duration(hours: 48));

      cache.put(updated);

      expect(cache.size, 1);
      expect(cache.get('A'), same(updated));
    });

    test('15 - Individual case invalidated', () {
      cache.put(createEntry('A'));
      cache.put(createEntry('B'));

      cache.invalidate('A');

      expect(cache.contains('A'), isFalse);
      expect(cache.contains('B'), isTrue);
      expect(cache.size, 1);
    });

    test('16 - Entire cache cleared', () {
      cache.put(createEntry('A'));
      cache.put(createEntry('B'));

      cache.clear();

      expect(cache.size, 0);
    });

    test('17 - Cache capacity enforced', () {
      cache.put(createEntry('A'));
      cache.put(createEntry('B'));
      cache.put(createEntry('C'));
      cache.put(createEntry('D'));

      expect(cache.size, 3);
      expect(cache.contains('A'), isFalse);
      expect(cache.contains('D'), isTrue);
    });

    test('18 - Least recently used entry evicted', () {
      cache.put(createEntry('A'));
      cache.put(createEntry('B'));
      cache.put(createEntry('C'));

      cache.get('A');

      cache.put(createEntry('D'));

      expect(cache.contains('A'), isTrue);
      expect(cache.contains('B'), isFalse);
      expect(cache.contains('C'), isTrue);
      expect(cache.contains('D'), isTrue);
    });

    test('19 - Identifier whitespace normalized', () {
      cache.put(createEntry('A'));

      expect(cache.get('  A  '), isNotNull);
      expect(cache.contains(' A '), isTrue);
    });

    test('20 - Expired data retained for fallback', () {
      final entry = createEntry('A', ttl: const Duration(hours: 1));

      cache.put(entry);

      final cached = cache.get('A');

      expect(cached, isNotNull);

      expect(cached!.isFreshAt(now.add(const Duration(hours: 2))), isFalse);
    });

    test('21 - Invalid cache capacity rejected', () {
      expect(() => JudicialCaseCache(maxEntries: 0), throwsArgumentError);

      expect(() => JudicialCaseCache(maxEntries: -1), throwsArgumentError);
    });
  });
}
