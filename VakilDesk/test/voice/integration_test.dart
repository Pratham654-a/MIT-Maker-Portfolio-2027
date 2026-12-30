import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

void main() {
  group('End-to-end session — read only', () {
    test('hearing query becomes an inert screen plan', () {
      final session = VoiceCommandSession();
      final outcome = session.recognize('आजच्या सुनावणी दाखवा');
      final plan = session.plan(outcome);
      expect(plan, isNotNull);
      expect(plan!.kind, PlannedActionKind.showHearings);
      expect(plan.parameters['period'], 'today');
      expect(plan.mutatesData, isFalse);
    });

    test('case search becomes an inert search plan', () {
      final session = VoiceCommandSession();
      final outcome = session.recognize('केस शर्मा शोधा');
      final plan = session.plan(outcome);
      expect(plan!.kind, PlannedActionKind.searchCases);
      expect(plan.parameters['query'], 'शर्मा');
    });

    test('payment summary becomes an inert summary plan', () {
      final session = VoiceCommandSession();
      final outcome = session.recognize('outstanding payments');
      final plan = session.plan(outcome);
      expect(plan!.kind, PlannedActionKind.showPaymentSummary);
      expect(plan.mutatesData, isFalse);
    });

    test('unsupported command has no plan', () {
      final session = VoiceCommandSession();
      final outcome = session.recognize('qwerty');
      expect(session.plan(outcome), isNull);
    });
  });

  group('End-to-end session — task proposal confirmation', () {
    test('proposal must be confirmed before a plan exists', () {
      final session = VoiceCommandSession(
        confirmations: ConfirmationService(tokenFactory: () => 'session1'),
      );
      final outcome = session.recognize(
        'उद्या क्लायंटला फोन करण्याचे काम जोडा',
      );

      expect(session.plan(outcome), isNull);

      final request = session.requestConfirmation(outcome);
      expect(request, isA<ConfirmationRequested>());
      final token = (request as ConfirmationRequested).pending.token;

      final decision = session.confirm(token: token, utterance: 'होय');
      expect(decision, isA<ConfirmationApproved>());
      final confirmation = (decision as ConfirmationApproved).confirmation;

      expect(confirmation.plan.kind, PlannedActionKind.createTask);
      expect(confirmation.plan.mutatesData, isTrue);
      expect(confirmation.plan.parameters['due'], 'tomorrow');
      expect(confirmation.plan.parameters['title'], 'क्लायंटला फोन करण्याचे');
    });

    test('typed fallback proposal follows the same gate', () {
      final session = VoiceCommandSession(
        confirmations: ConfirmationService(tokenFactory: () => 'session2'),
      );
      final outcome = session.recognize(
        '/task create due tomorrow call client',
      );
      expect(outcome, isA<RecognizedOutcome>());

      final request = session.requestConfirmation(outcome);
      expect(request, isA<ConfirmationRequested>());

      final approved = session.confirm(
        token: 'session2',
        utterance: '/confirm session2',
      );
      expect(approved, isA<ConfirmationApproved>());
    });

    test('wrong token never produces a plan', () {
      final session = VoiceCommandSession(
        confirmations: ConfirmationService(tokenFactory: () => 'session3'),
      );
      final outcome = session.recognize('add task call client');
      session.requestConfirmation(outcome);
      final decision = session.confirm(token: 'wrong', utterance: 'होय');
      expect(
        (decision as ConfirmationDenied).reason,
        ConfirmationDenialReason.unknownToken,
      );
    });

    test('token is invalid after successful confirmation', () {
      final session = VoiceCommandSession(
        confirmations: ConfirmationService(tokenFactory: () => 'session4'),
      );
      final outcome = session.recognize('add task call client');
      session.requestConfirmation(outcome);
      expect(
        session.confirm(token: 'session4', utterance: 'होय'),
        isA<ConfirmationApproved>(),
      );
      final second = session.confirm(token: 'session4', utterance: 'होय');
      expect(
        (second as ConfirmationDenied).reason,
        ConfirmationDenialReason.unknownToken,
      );
    });
  });

  group('End-to-end session — safety', () {
    test('deletion is blocked in the session', () {
      final session = VoiceCommandSession();
      final outcome = session.recognize('delete case 123/2024');
      expect(outcome, isA<UnsupportedOutcome>());
      expect(
        (outcome as UnsupportedOutcome).reason,
        UnsupportedReason.forbiddenDestructiveAction,
      );
      expect(session.plan(outcome), isNull);
    });

    test('financial action is blocked in the session', () {
      final session = VoiceCommandSession();
      final outcome = session.recognize('पैसे पाठवा');
      expect(outcome, isA<UnsupportedOutcome>());
      expect(
        (outcome as UnsupportedOutcome).reason,
        UnsupportedReason.forbiddenFinancialTransaction,
      );
    });

    test('read-only confirmation request is denied', () {
      final session = VoiceCommandSession();
      final outcome = session.recognize('pending tasks');
      final request = session.requestConfirmation(outcome);
      expect(request, isA<ConfirmationRequestDenied>());
    });
  });
}
