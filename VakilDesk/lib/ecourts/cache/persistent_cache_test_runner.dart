import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/judicial_case_record.dart';
import 'judicial_api_schema.dart';
import 'judicial_cache_entry.dart';
import 'persistent_judicial_case_cache.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PersistentCacheTestScreen(),
    ),
  );
}

class PersistentCacheTestScreen extends StatefulWidget {
  const PersistentCacheTestScreen({super.key});

  @override
  State<PersistentCacheTestScreen> createState() =>
      _PersistentCacheTestScreenState();
}

class _PersistentCacheTestScreenState extends State<PersistentCacheTestScreen> {
  final List<String> logs = [];

  int passed = 0;
  int failed = 0;

  @override
  void initState() {
    super.initState();
    runTests();
  }

  void log(String message) {
    debugPrint(message);

    if (mounted) {
      setState(() {
        logs.add(message);
      });
    }
  }

  void check(String name, bool condition) {
    if (condition) {
      passed++;
      log('PASS $passed: $name');
    } else {
      failed++;
      log('FAIL: $name');
    }
  }

  Future<void> runTests() async {
    Database? db;
    String? testPath;

    var now = DateTime.utc(2026, 12, 10, 10);

    final baseTime = now;

    JudicialCacheEntry entry(String id, {String status = 'Ongoing'}) {
      return JudicialCacheEntry(
        record: JudicialCaseRecord(
          externalCaseId: id,
          caseNumber: '104/2026',
          courtName: 'Synthetic District Court',
          sourceName: 'Synthetic API',
          fetchedAt: now,
          caseStatus: status,
          nextHearingDate: DateTime(2026, 12, 30),
        ),
        cachedAt: now,
        expiresAt: now.add(const Duration(hours: 6)),
      );
    }

    try {
      testPath = p.join(
        await getDatabasesPath(),
        'persistent_cache_test_'
        '${DateTime.now().microsecondsSinceEpoch}.db',
      );

      db = await openDatabase(
        testPath,
        version: 1,
        onCreate: (database, version) async {
          await JudicialApiSchema.createTables(database);
        },
      );

      final cache = PersistentJudicialCaseCache(
        databaseProvider: () async => db!,
        provider: 'synthetic-a',
        clock: () => now,
      );

      final other = PersistentJudicialCaseCache(
        databaseProvider: () async => db!,
        provider: 'synthetic-b',
        clock: () => now,
      );

      check('Initially empty', await cache.count() == 0);

      check('Unknown record returns null', await cache.get('UNKNOWN') == null);

      final original = entry('CASE-A');

      await cache.put(original);

      check('Record inserted', await cache.count() == 1);

      final restored = await cache.get('CASE-A');

      check(
        'Record reconstructed',
        restored?.record.externalCaseId == 'CASE-A',
      );

      check(
        'Hearing date preserved',
        restored?.record.formattedHearingDate == '30/12/2026',
      );

      check(
        'Cache creation time preserved',
        restored?.cachedAt == original.cachedAt,
      );

      check(
        'Cache expiry preserved',
        restored?.expiresAt == original.expiresAt,
      );

      check('Freshness preserved', restored?.isFreshAt(now) == true);

      check(
        'Identifier whitespace normalized',
        await cache.contains(' CASE-A '),
      );

      await cache.put(entry('CASE-A', status: 'Updated'));

      check('Replacement does not duplicate record', await cache.count() == 1);

      check(
        'Replacement data preserved',
        (await cache.get('CASE-A'))?.record.caseStatus == 'Updated',
      );

      check(
        'Provider isolation before insertion',
        await other.get('CASE-A') == null,
      );

      await other.put(entry('CASE-A', status: 'Other Provider'));

      check(
        'Same identifier isolated by provider',
        (await other.get('CASE-A'))?.record.caseStatus == 'Other Provider',
      );

      check(
        'Original provider unaffected',
        (await cache.get('CASE-A'))?.record.caseStatus == 'Updated',
      );

      await db.close();

      db = await openDatabase(testPath);

      check('Record survives database reopen', await cache.contains('CASE-A'));

      check('Other provider survives reopen', await other.contains('CASE-A'));

      now = baseTime.add(const Duration(hours: 7));

      final expired = await cache.get('CASE-A');

      check('Expired record retained', expired != null);

      check(
        'Expired record not classified as fresh',
        expired?.isFreshAt(now) == false,
      );

      check(
        'Retention period protects stale record',
        await cache.pruneExpired(retentionPeriod: const Duration(days: 1)) == 0,
      );

      check(
        'Expired record pruned',
        await cache.pruneExpired(retentionPeriod: Duration.zero) == 1,
      );

      check('Pruning preserves other provider', await other.count() == 1);

      await cache.put(entry('CORRUPTED'));

      await db.update(
        'judicial_api_cache',
        {'recordJson': 'invalid-json'},
        where: 'provider = ? AND externalCaseId = ?',
        whereArgs: ['synthetic-a', 'CORRUPTED'],
      );

      check('Corrupted JSON rejected', await cache.get('CORRUPTED') == null);

      check('Corrupted row removed', await cache.count() == 0);

      await cache.put(entry('MISMATCH'));

      await db.update(
        'judicial_api_cache',
        {'externalCaseId': 'WRONG-ID'},
        where: 'provider = ? AND externalCaseId = ?',
        whereArgs: ['synthetic-a', 'MISMATCH'],
      );

      check(
        'Identifier mismatch rejected',
        await cache.get('WRONG-ID') == null,
      );

      await cache.put(entry('BAD-EXPIRY'));

      await db.update(
        'judicial_api_cache',
        {'expiresAt': 'invalid-date'},
        where: 'provider = ? AND externalCaseId = ?',
        whereArgs: ['synthetic-a', 'BAD-EXPIRY'],
      );

      check(
        'Invalid cache timestamp rejected',
        await cache.get('BAD-EXPIRY') == null,
      );

      await cache.put(entry('LRU-A'));

      now = now.add(const Duration(seconds: 1));
      await cache.put(entry('LRU-B'));

      now = now.add(const Duration(seconds: 1));
      await cache.put(entry('LRU-C'));

      now = now.add(const Duration(seconds: 1));
      await cache.get('LRU-A');

      check(
        'Capacity enforcement removes one record',
        await cache.enforceCapacity(2) == 1,
      );

      check(
        'Least recently accessed record removed',
        await cache.get('LRU-B') == null,
      );

      check(
        'Recently accessed record preserved',
        await cache.contains('LRU-A'),
      );

      check('Newest inserted record preserved', await cache.contains('LRU-C'));

      check(
        'Capacity enforcement provider isolation',
        await other.count() == 1,
      );

      await cache.invalidate('LRU-A');

      check('Explicit invalidation works', await cache.get('LRU-A') == null);

      check('Remaining record count correct', await cache.count() == 1);

      check('Provider cache clear removes one row', await cache.clear() == 1);

      check('Provider cache now empty', await cache.count() == 0);

      check('Other provider remains intact', await other.count() == 1);

      final integrity = await db.rawQuery('PRAGMA integrity_check');

      check(
        'Database integrity verified',
        integrity.first.values.first == 'ok',
      );

      final foreignKeys = await db.rawQuery('PRAGMA foreign_key_check');

      check('No foreign key violations', foreignKeys.isEmpty);
    } catch (error, stack) {
      failed++;
      log('UNEXPECTED ERROR: $error');
      debugPrintStack(stackTrace: stack);
    } finally {
      try {
        await db?.close();

        if (testPath != null) {
          await deleteDatabase(testPath);
          log('Temporary test database deleted');
        }
      } catch (error) {
        failed++;
        log('CLEANUP ERROR: $error');
      }

      log('==============================');
      log('TOTAL PASSED: $passed');
      log('TOTAL FAILED: $failed');

      if (failed == 0 && passed == 37) {
        log('ALL 37 CACHE CHECKS PASSED');
      } else {
        log('CACHE TEST REVIEW REQUIRED');
      }

      log('==============================');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Persistent Cache Tests')),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: logs.length,
        itemBuilder: (context, index) {
          final message = logs[index];

          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              message,
              style: TextStyle(
                color: message.startsWith('PASS')
                    ? Colors.green
                    : message.startsWith('FAIL')
                    ? Colors.red
                    : null,
              ),
            ),
          );
        },
      ),
    );
  }
}
