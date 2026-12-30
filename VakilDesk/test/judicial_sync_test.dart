import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:vakildesk/app_config.dart';
// The global factory setter checks this narrower interface at runtime.
// ignore: implementation_imports
import 'package:sqflite/src/factory.dart' show SqfliteDatabaseFactory;
import 'package:vakildesk/ecourts/models/api_failure.dart';
import 'package:vakildesk/ecourts/models/judicial_case_record.dart';
import 'package:vakildesk/ecourts/services/judicial_api_client.dart';
import 'package:vakildesk/judicial_sync_card.dart';
import 'package:vakildesk/judicial_sync_service.dart';
import 'package:vakildesk/main.dart';
import 'package:vakildesk/judicial_twin_dashboard_screen.dart';
import 'package:vakildesk/fee_balance.dart';

typedef Row = Map<String, Object?>;
const sources = 'judicial_data_sources';
const usage = 'judicial_api_usage';

class _RouteDatabaseFactory extends Fake implements SqfliteDatabaseFactory {
  _RouteDatabaseFactory(this.store);
  final Store store;

  @override
  Future<String> getDatabasesPath() async => '/synthetic';

  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    expect(path, p.join('/synthetic', 'vakildesk.db'));
    expect(options?.version, 14);
    store.path = path;
    return store;
  }
}

// Host substitute for sqflite. Exercise real repositories, including rollback.
class Store extends Fake implements Database, Transaction {
  @override
  late String path;
  @override
  bool get isOpen => true;

  final tables = <String, List<Row>>{
    'cases': [
      {
        'id': 1,
        'caseNumber': '1',
        'courtName': 'Local',
        'status': 'Pending',
        'hearingDate': '2026-12-30',
        'cnrNumber': 'A',
      },
    ],
    'judicial_twins': [
      {'id': 2, 'caseId': 1, 'twinVersion': 4},
    ],
    'fees': [
      {'amount': 100, 'paidAmount': 120},
      {'amount': 200, 'paidAmount': 50},
    ],
  };
  List<Row> rows(String table) => tables.putIfAbsent(table, () => []);
  bool fail = false;
  @override
  Future<List<Row>> rawQuery(String sql, [List<Object?>? arguments]) async {
    if (sql.contains('FROM sqlite_master') &&
        sql.contains("name = 'diary_entries'")) {
      return [
        {'name': 'diary_entries'},
      ];
    }
    if (!sql.contains('COUNT(fees.id) AS totalFeeRecords') ||
        rows('fees').isNotEmpty) {
      throw UnsupportedError(sql);
    }
    return [
      {
        'totalFeeRecords': 0,
        'totalFees': 0,
        'totalReceived': 0,
        'totalOutstanding': 0,
        'totalOverpayments': 0,
        'netBalance': 0,
      },
    ];
  }

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction) action, {
    bool? exclusive,
  }) async {
    final snapshot = {
      for (final t in tables.entries)
        t.key: [for (final row in t.value) Map.of(row)],
    };
    try {
      return await action(this);
    } catch (_) {
      tables
        ..clear()
        ..addAll(snapshot);
      rethrow;
    }
  }

  @override
  Future<List<Row>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    if (where == null) return rows(table);
    final keys = where
        .split(' AND ')
        .map((part) => part.trim().split(' ').first)
        .toList();
    final result = rows(
      table,
    ).where((row) => keys.indexed.every((e) => row[e.$2] == whereArgs![e.$1]));
    return (orderBy == 'id DESC' ? result.toList().reversed : result)
        .take(limit ?? 10000)
        .toList();
  }

  int serial = 10;
  @override
  Future<int> insert(
    String table,
    Row values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    if (fail && table == 'judicial_events') throw StateError('disk full');
    final list = rows(table);
    if (conflictAlgorithm == ConflictAlgorithm.ignore &&
        list.any((r) => r['provider'] == values['provider'])) {
      return 0;
    }
    if (conflictAlgorithm == ConflictAlgorithm.replace) {
      list.removeWhere(
        (r) =>
            r['provider'] == values['provider'] &&
            r['externalCaseId'] == values['externalCaseId'],
      );
    }
    list.add({'id': ++serial, ...values});
    return serial;
  }

  @override
  Future<int> update(
    String table,
    Row values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    final matches = await query(table, where: where, whereArgs: whereArgs);
    for (final r in matches) {
      r.addAll(values);
    }
    return matches.length;
  }

  @override
  Future<int> delete(
    String table, {
    String? where,
    List<Object?>? whereArgs,
  }) async {
    final matches = await query(table, where: where, whereArgs: whereArgs);
    rows(table).removeWhere(matches.contains);
    return matches.length;
  }
}

class Client implements JudicialApiClient {
  DateTime now = DateTime.utc(2026, 12, 10);
  DateTime? updated;
  ApiFailureType? failure;
  bool mismatch = false;
  int calls = 0;
  Completer<void>? delay;
  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) async {
    calls++;
    await delay?.future;
    if (failure != null) {
      throw ApiFailure(type: failure!, message: 'private provider text');
    }
    return JudicialCaseRecord(
      externalCaseId: mismatch ? 'other' : externalCaseId,
      caseNumber: '2',
      caseStatus: 'Ongoing',
      courtName: 'External',
      cnrNumber: 'B',
      sourceName: 'Fixture',
      nextHearingDate: DateTime(2026, 12, 30),
      fetchedAt: now,
      sourceUpdatedAt: updated,
    );
  }
}

void main() {
  late Store db;
  late Client client;
  late JudicialSyncService sync;
  JudicialSyncService create([String provider = 'Demo']) => JudicialSyncService(
    database: () async => db,
    provider: provider,
    client: client,
    clock: () => client.now,
  );
  setUp(() {
    db = Store();
    client = Client();
    sync = create();
  });
  Future<JudicialSyncState> link() => sync.associate(1, 'SIM-42');
  test('no inference, missing association and invalid IDs', () async {
    await expectLater(sync.refresh(1), throwsStateError);
    for (final id in ['', 'a b', 'a\nb']) {
      await expectLater(sync.associate(1, id), throwsArgumentError);
    }
    expect(client.calls, 0);
  });
  test(
    'attributed unverified fields, equivalent dates, local finances intact',
    () async {
      final before = jsonEncode(db.rows('cases'));
      client.updated = client.now.subtract(const Duration(days: 1));
      await link();
      final s = await sync.refresh(1);
      expect(
        s.conflicts,
        unorderedEquals(['caseNumber', 'courtName', 'status', 'cnrNumber']),
      );
      expect(s.values['nextHearingDate'], '30/12/2026');
      expect(s.provider, 'Demo');
      expect(
        jsonDecode(s.reference!)['updated'],
        client.updated!.toIso8601String(),
      );
      expect(db.rows(sources), hasLength(5));
      expect(
        db
            .rows(sources)
            .every(
              (r) =>
                  r['verificationStatus'] == 'Unverified' &&
                  r['observedAt'] == s.lastRetrieved,
            ),
        isTrue,
      );
      expect(jsonEncode(db.rows('cases')), before);
      expect(db.rows('judicial_twins').single['twinVersion'], 4);
      final fees = FeeBalance.fromFees(db.rows('fees'));
      expect((fees.outstanding, fees.overpayments), (150, 20));
    },
  );
  test(
    'concurrent refresh and persistent replay preserve human review',
    () async {
      await link();
      await Future.wait([sync.refresh(1), sync.refresh(1)]);
      db.rows(sources).first['verificationStatus'] = 'Verified';
      final replay = await create().refresh(1);
      expect(replay.metadata['freshness'], 'Fresh cache');
      expect(client.calls, 1);
      expect(db.rows(usage).single['isSimulated'], 1);
      expect(db.rows(sources), hasLength(5));
      expect(db.rows(sources).first['verificationStatus'], 'Verified');
    },
  );
  test('provider isolation and relinking reuse evidence', () async {
    await link();
    await sync.refresh(1);
    final other = create('Second');
    await expectLater(other.refresh(1), throwsStateError);
    await other.associate(1, 'SIM-42');
    await other.refresh(1);
    await link();
    await sync.refresh(1);
    expect(client.calls, 2);
    expect(db.rows(sources), hasLength(10));
  });
  test('stale fallback retains time and persistent retry protection', () async {
    await link();
    final first = await sync.refresh(1);
    client.now = client.now.add(const Duration(days: 3));
    client.failure = ApiFailureType.network;
    final stale = await sync.refresh(1);
    expect(stale.metadata['freshness'], 'Stale');
    expect(stale.lastRetrieved, first.lastRetrieved);
    expect(stale.message, contains('Retry after'));
    await create().refresh(1);
    expect(client.calls, 2);
    expect(db.rows(sources), hasLength(5));
  });
  for (final type in [
    ApiFailureType.unauthorized,
    ApiFailureType.rateLimited,
    ApiFailureType.invalidResponse,
  ]) {
    test('persistent restriction $type', () async {
      await link();
      client.failure = type;
      final result = await sync.refresh(1);
      expect(result.status, 'Error');
      expect(result.message, isNot(contains('private provider text')));
      await create().refresh(1);
      expect(client.calls, 1);
      expect(db.rows(sources), isEmpty);
    });
  }
  test('identifier mismatch', () async {
    await link();
    client.mismatch = true;
    expect(
      (await sync.refresh(1)).message,
      contains('Invalid judicial response'),
    );
    expect(db.rows(sources), isEmpty);
  });
  test('exhausted credits survive relink', () async {
    await link();
    db.rows('judicial_api_budgets').single['totalUnits'] = 0;
    await sync.associate(1, 'different');
    expect((await sync.refresh(1)).message, contains('credits'));
    expect(client.calls, 0);
  });
  test(
    'event failure rolls back all Twin writes and replay costs nothing',
    () async {
      await link();
      db.fail = true;
      await expectLater(sync.refresh(1), throwsStateError);
      db.fail = false;
      expect(db.rows(sources), isEmpty);
      expect((await sync.load(1)).lastRetrieved, isNull);
      expect((await create().refresh(1)).values, hasLength(5));
      expect(client.calls, 1);
    },
  );
  test('older source update rejected despite later fetch', () async {
    client.updated = client.now;
    await link();
    final first = await sync.refresh(1);
    client.updated = client.now.subtract(const Duration(days: 1));
    client.now = client.now.add(const Duration(days: 3));
    final result = await sync.refresh(1);
    expect(result.status, 'Error');
    expect(result.lastRetrieved, first.lastRetrieved);
    expect(db.rows(sources), hasLength(5));
  });
  test('relink during dispatch discards obsolete result', () async {
    await link();
    client.delay = Completer();
    final refresh = sync.refresh(1);
    await Future<void>.delayed(Duration.zero);
    expect(client.calls, 1);
    await sync.associate(1, 'SIM-43');
    client.delay!.complete();
    expect((await refresh).externalId, 'SIM-43');
    expect(db.rows(sources), isEmpty);
  });
  test('inactive cases blocked', () async {
    await link();
    final row = db.rows('cases').single;
    row['archivedAt'] = 'today';
    await expectLater(sync.refresh(1), throwsStateError);
    row['archivedAt'] = null;
    row['status'] = 'Disposed';
    await expectLater(sync.refresh(1), throwsStateError);
    expect(client.calls, 0);
  });
  testWidgets(
    'production Home to My Cases to Case Details opens the Twin and link dialog',
    (tester) async {
      db.rows('cases').single['clientName'] = 'Fixture Client';
      db.rows('fees').clear();
      db.rows('judicial_twins').clear();
      final previous = databaseFactoryOrNull;
      databaseFactoryOrNull = _RouteDatabaseFactory(db);
      AppConfig.overrideForTesting(AppConfig.production);
      addTearDown(AppConfig.resetForTesting);
      addTearDown(() => databaseFactoryOrNull = previous);
      await tester.pumpWidget(const VakilDeskApp());
      await tester.pumpAndSettle();
      Future<void> open(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await open(find.text('My Cases'));
      expect(db.path, p.join('/synthetic', 'vakildesk.db'));
      await open(find.text('Case No. 1'));
      expect(find.text('Case Details'), findsOneWidget);
      await open(find.byTooltip('Judicial Digital Twin'));
      expect(find.byType(JudicialTwinDashboardScreen), findsOneWidget);
      expect(find.text('No external ID linked'), findsOneWidget);
      await open(find.text('Link external ID'));
      expect(find.byType(TextFormField), findsOneWidget);
    },
  );
  testWidgets(
    'dashboard requires association and displays simulation and differences',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: JudicialSyncCard(caseId: 1, service: sync),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No external ID linked'), findsOneWidget);
      await tester.tap(find.text('Link external ID'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'SIM-42');
      await tester.tap(find.text('Link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refresh judicial information'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Human verification required'), findsWidgets);
      expect(find.textContaining('Review differences'), findsOneWidget);
      expect(find.textContaining('Fresh retrieval'), findsOneWidget);
    },
  );
}
