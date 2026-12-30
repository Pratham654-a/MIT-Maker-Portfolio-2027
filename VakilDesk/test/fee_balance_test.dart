import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/fee_balance.dart';
import 'package:vakildesk/financial_export_service.dart';
import 'package:vakildesk/financial_pdf_service.dart';
import 'package:vakildesk/payment_receipt_service.dart';
import 'package:vakildesk/practice_analytics_service.dart';

void main() {
  for (final (label, paid, due, extra) in [
    ('no payments', 0, 10001, 0),
    ('partial', 10000, 1, 0),
    ('exact', 10001, 0, 0),
    ('overpaid', 10002, 0, 1),
  ]) {
    test(label, () {
      final fee = FeeBalance.forFee(10001, paid);
      expect(
        [fee.outstanding, fee.overpayments, fee.net],
        [due, extra, due - extra],
      );
    });
  }

  test('integer paise remain exact beyond double precision', () {
    expect(FeeBalance.decimal(9007199254740993), '90071992547409.93');
    expect(FeeBalance.decimal(-1), '-0.01');
    expect(
      FeeBalance.forFee(9007199254740993, 9007199254740992).outstanding,
      1,
    );
  });

  const fees = [
    {'id': 10, 'caseId': 1, 'amount': 10001, 'paidAmount': 3000},
    {'id': 11, 'caseId': 1, 'amount': 9900, 'paidAmount': 9900},
    {'id': 12, 'caseId': 2, 'amount': 5000, 'paidAmount': 7000},
  ];
  const payments = [
    {'id': 1, 'feeId': 10, 'amount': 1000},
    {'id': 2, 'feeId': 10, 'amount': 2000},
    {'id': 3, 'feeId': 11, 'amount': 9900},
    {'id': 4, 'feeId': 12, 'amount': 7000},
  ];
  PracticeAnalyticsSnapshot analytics(int secondClient) =>
      PracticeAnalyticsService.calculate(
        clients: const [
          {'id': 7, 'name': 'Client A'},
          {'id': 8, 'name': 'Client B'},
        ],
        cases: [
          {'id': 1, 'clientId': 7},
          {'id': 2, 'clientId': secondClient},
        ],
        fees: fees,
        payments: payments,
        tasks: const [],
        startDate: DateTime(2026),
        endDate: DateTime(2027),
        asOf: DateTime(2026),
      );

  test(
    'accounting, analytics and CSV agree without changing payment history',
    () async {
      final original = jsonEncode([fees, payments]);
      final totals = FeeBalance.fromFees(fees);
      final a = analytics(8);
      const expected = [24901, 19900, 7001, 2000, 5001];
      expect([
        totals.billed,
        totals.received,
        totals.outstanding,
        totals.overpayments,
        totals.net,
      ], expected);
      expect([
        a.totalBilledPaise,
        a.totalReceivedPaise,
        a.outstandingPaise,
        a.overpaymentsPaise,
        a.netBalancePaise,
      ], expected);
      expect(
        a.clientSummaries.map(
          (c) => [
            c.billedPaise,
            c.receivedPaise,
            c.outstandingPaise,
            c.overpaymentsPaise,
            c.netBalancePaise,
          ],
        ),
        [
          [19901, 12900, 7001, 0, 7001],
          [5000, 7000, 0, 2000, -2000],
        ],
      );
      final csv = FinancialExportService.generateCsv(fees);
      expect(csv, contains('50.00,70.00,0.00,"Overpaid",20.00,-20.00'));
      expect(csv, contains('100.01,30.00,70.01,"Partial",0.00,70.01'));
      expect(await FinancialPdfService.generateReport(fees), isNotEmpty);
      expect(jsonEncode([fees, payments]), original);
    },
  );

  test(
    'regenerating an overpaid receipt preserves its payment ID and amount',
    () async {
      final payment = <String, dynamic>{
        ...payments.last,
        'paymentDate': '2026-03-15',
        'paymentMethod': 'Bank Transfer',
      };
      final fee = <String, dynamic>{
        ...fees.last,
        'clientName': 'Client B',
        'caseNumber': 'TEST2',
        'description': 'Test fee',
      };
      final before = jsonEncode([fee, payment]);
      final receipt = await PaymentReceiptService.generateReceipt(
        fee: fee,
        payment: payment,
      );
      expect(receipt, isNotEmpty);
      expect(jsonEncode([fee, payment]), before);
    },
  );

  test('even fees belonging to one client cannot offset each other', () {
    final client = analytics(7).clientSummaries.first;
    expect(
      [
        client.outstandingPaise,
        client.overpaymentsPaise,
        client.netBalancePaise,
      ],
      [7001, 2000, 5001],
    );
  });
}
