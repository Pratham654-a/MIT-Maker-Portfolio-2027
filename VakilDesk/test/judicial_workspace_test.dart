import 'dart:io';
import 'dart:ui' show Size, Offset;

import 'package:material_ui/material_ui.dart' show TextFormField, ListView;
import 'package:vakildesk/main.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vakildesk/app_config.dart';
import 'package:vakildesk/database_helper.dart';
import 'package:vakildesk/judicial_twin_service.dart';
import 'package:vakildesk/ecourts/services/case_directory.dart';

void main() {
  final helper = DatabaseHelper.instance;
  late Database db;
  late JudicialWorkspace workspace;
  late DateTime now;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });
  setUp(() async {
    final root = await Directory.systemTemp.createTemp('vd_b_');
    final prior = await databaseFactory.getDatabasesPath();
    await databaseFactory.setDatabasesPath(root.path);
    AppConfig.overrideForTesting(AppConfig.evaluation);
    db = await helper.database;
    now = DateTime.utc(2026, 12, 22, 10);
    workspace = JudicialWorkspace(
      directory: SyntheticDirectory(clock: () => now),
    );
    addTearDown(() async {
      AppConfig.overrideForTesting(AppConfig.evaluation);
      await (await helper.database).close();
      AppConfig.resetForTesting();
      await databaseFactory.setDatabasesPath(prior);
      await root.delete(recursive: true);
    });
  });
  testWidgets(
    'evaluation dashboard to confirmed link, refresh, approval and persisted history',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const VakilDeskApp());
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        final target = find.text(text);
        expect(target, findsOneWidget, reason: text);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await tap('Judicial search');
      await tap('Add demonstration cases');
      await tap('Create records');
      expect(find.textContaining('Several records match'), findsOneWidget);
      await tap('Inspect and link');
      await tap('Cancel');
      expect(
        (await db.query('judicial_twins')).first['externalCaseId'],
        isNull,
      );
      await tap('Inspect and link');
      await tap('Confirm link');
      await tap('Refresh simulated source');
      expect(
        find.textContaining('Potential same-day conflict with 205/2026'),
        findsOneWidget,
      );
      expect(find.textContaining('28/12/2026 → 30/12/2026'), findsOneWidget);
      await tap('Approve');
      await tester.enterText(find.byType(TextFormField), 'Checked source');
      await tap('Record decision');
      expect(find.text('Approved · 28/12/2026 → 30/12/2026'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      final beforeLab = await db.query('cases');
      await tap('Workflow simulation lab');
      await tap('Compare policies');
      expect(find.text('Fixed interval'), findsOneWidget);
      expect(find.text('Failure-aware adaptive'), findsOneWidget);
      expect(find.textContaining('23 postponements'), findsOneWidget);
      expect(await db.query('cases'), beforeLab);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap('Full Twin timeline and provenance');
      for (
        var i = 0;
        i < 8 && find.text('Reconciliation History').evaluate().isEmpty;
        i++
      ) {
        await tester.drag(find.byType(ListView), const Offset(0, -450));
        await tester.pumpAndSettle();
      }
      expect(find.text('Reconciliation History'), findsOneWidget);
      await tap('Reconciliation History');
      expect(find.textContaining('Checked source'), findsOneWidget);
      await tester.runAsync(() async {
        await db.close();
        expect(
          (await workspace.load(1)).history.single['decisionStatus'],
          'Approved',
        );
      });
      expect(tester.takeException(), isNull);
    },
  );
  Future<TwinReview> ready() async {
    await workspace.createDemo();
    await workspace.link(1, demoA);
    return workspace.refresh(1);
  }

  test('expired provider failure keeps last source, freezes review and recovers after backoff', () async {
    final initial = await ready();
    now = now.add(const Duration(days: 1));
    final offline = JudicialWorkspace(
      directory: SyntheticDirectory(clock: () => now, fault: Lookup.network),
    );
    final last = await offline.refresh(1);
    expect(last.state.twin['syncStatus'], 'Error');
    expect(last.state.values, initial.state.values);
    expect(last.block, isNotNull);
    expect(last.state.local['hearingDate'], '28/12/2026');
    await expectLater(
      offline.decide(last, ReviewAction.approve, 'Invalid'),
      throwsStateError,
    );
    final usage = await db.query('judicial_api_usage');
    await offline.refresh(1);
    expect(await db.query('judicial_api_usage'), usage);
    now = now.add(const Duration(days: 2));
    final recovered = await workspace.refresh(1);
    expect(recovered.block, isNull);
    expect(recovered.state.values['hearingPurpose'], 'Synthetic review');
    expect(recovered.snapshots, hasLength(2));
  });
  test('link setup and identity validation roll back together', () async {
    final id = await db.insert('cases', {
      'caseNumber': '104/2026',
      'courtName': demoA.court,
      'clientName': demoB.party,
    });
    await expectLater(workspace.link(id, demoA), throwsStateError);
    expect(await db.query('judicial_twins'), isEmpty);
    expect(await db.query('judicial_events'), isEmpty);
  });
  test('reject production access and overlapping fixtures', () async {
    AppConfig.overrideForTesting(AppConfig.production);
    await expectLater(workspace.createDemo(), throwsStateError);
    expect(await db.query('clients'), isEmpty);
    AppConfig.overrideForTesting(AppConfig.evaluation);
    await db.insert('clients', {'name': demoB.party});
    await expectLater(workspace.createDemo(), throwsStateError);
    expect(await db.query('cases'), isEmpty);
    expect(await db.query('clients'), hasLength(1));
  });
  test('refuse cross-link, replay or changed case identity', () async {
    await workspace.createDemo();
    await expectLater(workspace.link(2, demoA), throwsStateError);
    await workspace.link(1, demoA);
    await expectLater(workspace.link(1, demoA), throwsStateError);
    await db.update('cases', {'courtName': 'Other'}, where: 'id=1');
    await expectLater(workspace.refresh(1), throwsStateError);
  });
  test('A second open review cannot undo an approved date', () async {
    final first = await ready();
    final second = await workspace.load(1);
    expect(second.block, isNull);
    await workspace.decide(first, ReviewAction.approve, 'Compared both dates');

    await expectLater(
      workspace.decide(second, ReviewAction.reject, 'Keep original date'),
      throwsStateError,
    );

    final saved = await workspace.load(1);
    expect(saved.state.local['hearingDate'], '30/12/2026');
    expect(saved.history.map((row) => row['decisionStatus']), ['Approved']);
    expect(saved.history.single['previousValue'], '28/12/2026');
  });

  test(
    'V14 review, clash, defer, approve, reopen and inspect history',
    () async {
      final r = await ready();
      expect(r.block, isNull);
      expect(r.clashes, ['205/2026']);
      expect(r.state.local['hearingDate'], '28/12/2026');
      expect(r.state.values['nextHearingDate'], '30/12/2026');
      await workspace.decide(r, ReviewAction.defer, 'Check diary');
      await expectLater(
        workspace.decide(r, ReviewAction.approve, 'Stale'),
        throwsStateError,
      );
      final next = await workspace.load(1);
      await workspace.decide(next, ReviewAction.approve, 'Compared both dates');
      await expectLater(
        workspace.decide(next, ReviewAction.approve, 'Repeat'),
        throwsStateError,
      );
      await db.close();
      final after = await workspace.load(1);
      expect(after.state.local['hearingDate'], '30/12/2026');
      expect(after.history.map((row) => row['decisionStatus']), [
        'Approved',
        'Deferred',
      ]);
      expect(after.history.first['previousValue'], '28/12/2026');
      expect(after.snapshots, hasLength(1));
      final check = await helper.database;
      expect(await check.getVersion(), 14);
      expect(await check.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await check.rawQuery('PRAGMA integrity_check')).single.values.single,
        'ok',
      );
    },
  );
  test(
    'reject persists across cached refresh without charging twice',
    () async {
      final r = await ready();
      await workspace.decide(r, ReviewAction.reject, 'Wrong date');
      final next = await workspace.refresh(1);
      expect(next.block, isNotNull);
      expect(next.snapshots, hasLength(1));
      expect(await db.query('judicial_api_usage'), hasLength(1));
      expect(next.state.local['hearingDate'], '28/12/2026');
      expect(next.history.single['decisionStatus'], 'Rejected');
    },
  );
  test('expired, superseded and edited proposals cannot be applied', () async {
    final old = await ready();
    now = now.add(const Duration(days: 1));
    await expectLater(
      workspace.decide(old, ReviewAction.approve, 'Expired'),
      throwsStateError,
    );
    final newer = await workspace.refresh(1);
    expect(newer.snapshots, hasLength(2));
    await expectLater(
      workspace.decide(old, ReviewAction.approve, 'Superseded'),
      throwsStateError,
    );
    await db.update('cases', {'status': 'Ongoing'}, where: 'id=1');
    await expectLater(
      workspace.decide(newer, ReviewAction.approve, 'Changed'),
      throwsStateError,
    );
    expect(await db.query('judicial_reconciliations'), isEmpty);
  });
  test(
    'late failure rolls back source verification, date and audit together',
    () async {
      final r = await ready();
      await db.execute("""CREATE TRIGGER abort_review BEFORE UPDATE OF appliedAt ON judicial_reconciliations
      BEGIN SELECT RAISE(ABORT, 'fixture stop'); END""");
      await expectLater(
        workspace.decide(r, ReviewAction.approve, 'Verified'),
        throwsA(isA<DatabaseException>()),
      );
      expect(
        (await workspace.load(1)).state.local['hearingDate'],
        '28/12/2026',
      );
      expect(await db.query('judicial_reconciliations'), isEmpty);
      expect(
        await db.query(
          'judicial_events',
          where: "eventType='HEARING_RECONCILED'",
        ),
        isEmpty,
      );
      expect(
        (await db.query(
          'judicial_data_sources',
          where: 'id=?',
          whereArgs: [r.sourceId],
        )).single['verificationStatus'],
        'Unverified',
      );
      await db.execute('DROP TRIGGER abort_review');
      await workspace.decide(r, ReviewAction.approve, 'Recovery');
    },
  );
  test(
    'distinguish presentation, source omissions, identity and stale evidence',
    () {
      final differences = compareEvidence(
        {
          'nextHearingDate': '28/12/2026',
          'courtName': 'A',
          'status': 'Pending',
        },
        {
          'nextHearingDate': '2026-12-28',
          'courtName': 'B',
          'status': 'Disposed',
        },
        previous: {'purpose': 'Evidence'},
      );
      expect(differences.map((d) => d.kind), [
        DifferenceKind.formatting,
        DifferenceKind.identity,
        DifferenceKind.changed,
        DifferenceKind.missing,
      ]);
      expect(
        compareEvidence(
          {'status': 'Pending'},
          {'status': 'Closed'},
          stale: true,
        ).single.kind,
        DifferenceKind.stale,
      );
    },
  );
}
