import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/database_helper.dart';
import 'package:vakildesk/fee_balance.dart';

import 'diary_migration/test_database.dart';

void main() {
  setUpAll(initializeDiaryTestDatabase);
  test('Rupee input is exact, bounded and shared by fee and payment forms', () {
    expect(FeeBalance.parseRupees('0.01'), 1);
    expect(FeeBalance.parseRupees('12.3'), 1230);
    expect(FeeBalance.parseRupees('999999999.99'), 99999999999);
    for (final text in ['0', '-1', '1.001', '1e4', 'NaN', '1000000000', '']) {
      expect(FeeBalance.parseRupees(text), isNull);
    }
  });
  test('Concurrent payment, stale balance, replay and excess never double debit a fee', () async {
    final folder = await Directory.systemTemp.createTemp('master_a_fee_');
    final db = await openSyntheticDatabase(folder);
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    final store = DatabaseHelper.instance;
    final id = await db.insert('cases', {
      'caseNumber': 'SYN/104/2026',
      'courtName': 'Synthetic Court',
      'clientName': 'Fixture',
    });
    final fee = await db.insert('fees', {
      'caseId': id,
      'description': 'Synthetic',
      'amount': 10001,
      'createdAt': '2026-12-01',
    });
    Future<int> pay(num amount, {int balance = 10001}) => store.insertPayment(
      {
        'feeId': fee,
        'paymentDate': '2026-12-02',
        'paymentMethod': 'Cash',
        'amount': amount,
      },
      database: db,
      expectedOutstanding: balance,
    );
    for (final invalid in [0, -1, 0.25]) {
      await expectLater(pay(invalid), throwsArgumentError);
    }
    final results = await Future.wait([
      for (int i = 0; i < 2; i++)
        pay(2500).then(
          (_) => true,
          onError: (Object error) {
            expect(error, isStateError);
            return false;
          },
        ),
    ]);
    expect(results.where((e) => e), hasLength(1));
    await expectLater(pay(100), throwsStateError);
    await expectLater(pay(2500, balance: 7501), throwsStateError);
    await expectLater(pay(7502, balance: 7501), throwsStateError);
    Future<FeeBalance> totals() async =>
        FeeBalance.fromFees(await store.getFees(executor: db));
    expect((await totals()).outstanding, 7501);
    await pay(7501, balance: 7501);
    expect((await totals()).outstanding, 0);
    expect((await totals()).received, 10001);
    expect(await db.query('payments'), hasLength(2));
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
