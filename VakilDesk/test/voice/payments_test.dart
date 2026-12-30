import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

import 'test_support.dart';

void main() {
  group('Payment summary queries', () {
    test('Marathi weak noun with how-much cue', () {
      expectIntent<PaymentSummaryIntent>('बाकी पैसे किती');
    });

    test('Marathi outstanding dues', () {
      expectIntent<PaymentSummaryIntent>('माझी थकबाकी किती');
    });

    test('Hindi strong payment noun', () {
      expectIntent<PaymentSummaryIntent>('बकाया भुगतेन दिखाओ');
    });

    test('English outstanding payments', () {
      expectIntent<PaymentSummaryIntent>('outstanding payments');
    });

    test('English payment summary', () {
      expectIntent<PaymentSummaryIntent>('payment summary');
    });

    test('English dues with show cue', () {
      expectIntent<PaymentSummaryIntent>('show my dues');
    });

    test('mixed-language outstanding with Marathi noun', () {
      expectIntent<PaymentSummaryIntent>('outstanding पैसे');
    });

    test('payment summary is read-only', () {
      final outcome = expectRecognized('outstanding payments');
      expect(outcome.requiresConfirmation, isFalse);
      expect(outcome.intent.isMutation, isFalse);
    });
  });

  group('Financial safety boundaries', () {
    test('pay command is blocked', () {
      expectUnsupported(
        'pay 5000',
        reason: UnsupportedReason.forbiddenFinancialTransaction,
      );
    });

    test('Marathi pay command is blocked', () {
      expectUnsupported(
        'पैसे भरा',
        reason: UnsupportedReason.forbiddenFinancialTransaction,
      );
    });

    test('Marathi send-money command is blocked', () {
      expectUnsupported(
        'पैसे पाठवा',
        reason: UnsupportedReason.forbiddenFinancialTransaction,
      );
    });

    test('English transfer money is blocked', () {
      expectUnsupported(
        'transfer money',
        reason: UnsupportedReason.forbiddenFinancialTransaction,
      );
    });

    test('payments plus action verb is blocked', () {
      expectUnsupported(
        'भुगतेन करा',
        reason: UnsupportedReason.forbiddenFinancialTransaction,
      );
    });

    test('a weak money noun alone is not a summary', () {
      expectUnsupported('पैसे');
    });

    test('sending documents is not misclassified as a money transfer', () {
      final outcome = expectUnsupported('कागदपत्रे पाठवा');
      expect(outcome.reason, UnsupportedReason.unsupportedCommand);
    });

    test('delete payment record is destructive', () {
      expectUnsupported(
        'delete payment record',
        reason: UnsupportedReason.forbiddenDestructiveAction,
      );
    });
  });
}
