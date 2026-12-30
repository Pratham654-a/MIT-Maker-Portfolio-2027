import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

import 'test_support.dart';

RecognizedOutcome createOutcome() =>
    expectRecognized('उद्या फोन टास्क तयार करा');

void main() {
  group('Consent integrity', () {
    test('a partial affirmation or a malformed verb cannot approve', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      for (final reply in [
        'yes but wait',
        'yes?',
        'yes delete case',
        'हाँ लेकिन',
        'होय पण',
        '/confirmplease token1',
        '/confirm TOKEN1',
        '/confirm token-1',
        '/confirm token१',
        '/confirm yes token1',
      ]) {
        expect(
          service.confirm(token: 'token1', utterance: reply),
          isA<ConfirmationDenied>(),
          reason: reply,
        );
      }
    });

    test('token argument does not undergo linguistic normalization', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      for (final token in ['token 1', 'token-1', 'TOKEN1', 'token१']) {
        expect(
          service.confirm(token: token, utterance: 'yes'),
          isA<ConfirmationDenied>(),
        );
      }
    });

    test('negation revokes the challenge', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      service.confirm(token: 'token1', utterance: 'yes no');
      expect(
        service.confirm(token: 'token1', utterance: 'yes'),
        isA<ConfirmationDenied>(),
      );
    });

    test('a replacement challenge invalidates the earlier proposal', () {
      final service = ConfirmationService();
      final first = service.request(createOutcome()) as ConfirmationRequested;
      final second = service.request(
        expectRecognized('/task create synthetic'),
      ) as ConfirmationRequested;
      expect(
        service.confirm(token: first.pending.token, utterance: 'yes'),
        isA<ConfirmationDenied>(),
      );
      final approval = service.confirm(
        token: second.pending.token,
        utterance: 'yes',
      ) as ConfirmationApproved;
      expect(approval.confirmation.intent, same(second.pending.proposal));
    });

    test('a token cannot be reissued to another proposal', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      service.confirm(token: 'token1', utterance: 'yes');
      expect(
        service.request(expectRecognized('/task create synthetic')),
        isA<ConfirmationRequestDenied>(),
      );
      expect(
        service.confirm(token: 'token1', utterance: 'yes'),
        isA<ConfirmationDenied>(),
      );
    });

    test('clock rollback denies approval', () {
      var now = DateTime(2026, 1, 1);
      final service = ConfirmationService(
        tokenFactory: () => 'token1',
        clock: () => now,
      );
      service.request(createOutcome());
      now = now.subtract(const Duration(seconds: 1));
      expect(
        service.confirm(token: 'token1', utterance: 'yes'),
        isA<ConfirmationDenied>(),
      );
    });

    test('diagnostics omit task details and tokens', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      final request = service.request(createOutcome());
      final decision = service.confirm(
        token: 'token1',
        utterance: 'yes',
      ) as ConfirmationApproved;
      final diagnostics = [
        request,
        decision,
        decision.confirmation.intent,
        decision.confirmation.plan,
      ].join();
      expect(diagnostics, isNot(contains('फोन')));
      expect(diagnostics, isNot(contains('token1')));
    });
  });

  group('Confirmation request', () {
    test('mutations receive a pending challenge', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      final request = service.request(createOutcome());
      expect(request, isA<ConfirmationRequested>());
      final pending = (request as ConfirmationRequested).pending;
      expect(pending.token, 'token1');
      expect(pending.proposal.title, 'फोन');
      expect(service.pendingCount, 1);
    });

    test('read-only intents cannot be confirmed', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      final request = service.request(expectRecognized('आजच्या सुनावणी'));
      expect(request, isA<ConfirmationRequestDenied>());
      expect(
        (request as ConfirmationRequestDenied).reason,
        ConfirmationDenialReason.notMutation,
      );
    });

    test('ambiguous outcomes cannot be confirmed', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      final request = service.request(expectAmbiguous('काम'));
      expect(
        (request as ConfirmationRequestDenied).reason,
        ConfirmationDenialReason.notRecognized,
      );
    });

    test('empty proposal titles are rejected', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      final outcome = RecognizedOutcome(
        rawText: 'empty',
        normalizedText: 'empty',
        intent: const CreateTaskIntent(title: '   '),
        score: 15,
      );
      final request = service.request(outcome);
      expect(
        (request as ConfirmationRequestDenied).reason,
        ConfirmationDenialReason.invalidProposal,
      );
    });
  });

  group('Explicit affirmative confirmation', () {
    test('Marathi होय approves', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      final decision = service.confirm(token: 'token1', utterance: 'होय');
      expect(decision, isA<ConfirmationApproved>());
    });

    test('Hindi हाँ approves', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      expect(
        service.confirm(token: 'token1', utterance: 'हाँ'),
        isA<ConfirmationApproved>(),
      );
    });

    test('English yes approves', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      expect(
        service.confirm(token: 'token1', utterance: 'yes'),
        isA<ConfirmationApproved>(),
      );
    });

    test('Marathi pushthi approves', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      expect(
        service.confirm(token: 'token1', utterance: 'पुष्टी करा'),
        isA<ConfirmationApproved>(),
      );
    });

    test('typed /confirm with the token approves', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      expect(
        service.confirm(token: 'token1', utterance: '/confirm token1'),
        isA<ConfirmationApproved>(),
      );
    });

    test('typed verb is case-insensitive but token must match exactly', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      expect(
        service.confirm(token: 'token1', utterance: '/CONFIRM token1'),
        isA<ConfirmationApproved>(),
      );
    });
  });

  group('Confirmation denials', () {
    test('negation is rejected', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      final decision = service.confirm(token: 'token1', utterance: 'नाही');
      expect(
        (decision as ConfirmationDenied).reason,
        ConfirmationDenialReason.negationDetected,
      );
    });

    test('English negation is rejected', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      final decision = service.confirm(token: 'token1', utterance: 'no');
      expect(
        (decision as ConfirmationDenied).reason,
        ConfirmationDenialReason.negationDetected,
      );
    });

    test('token is required', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      final decision = service.confirm(token: 'wrong', utterance: 'होय');
      expect(
        (decision as ConfirmationDenied).reason,
        ConfirmationDenialReason.unknownToken,
      );
    });

    test('mismatched typed token is rejected', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      final decision = service.confirm(
        token: 'token1',
        utterance: '/confirm token2',
      );
      expect(
        (decision as ConfirmationDenied).reason,
        ConfirmationDenialReason.tokenMismatch,
      );
    });

    test('missing typed token is rejected', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      final decision = service.confirm(token: 'token1', utterance: '/confirm');
      expect(
        (decision as ConfirmationDenied).reason,
        ConfirmationDenialReason.affirmationRequired,
      );
    });

    test('non-affirmative text is rejected', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      final decision = service.confirm(
        token: 'token1',
        utterance: 'काय म्हणाले',
      );
      expect(
        (decision as ConfirmationDenied).reason,
        ConfirmationDenialReason.affirmationRequired,
      );
    });

    test('empty confirmation is rejected', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      final decision = service.confirm(token: 'token1', utterance: '');
      expect(
        (decision as ConfirmationDenied).reason,
        ConfirmationDenialReason.affirmationRequired,
      );
    });
  });

  group('Token lifecycle and expiry', () {
    test('a token is single-use', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      service.confirm(token: 'token1', utterance: 'होय');
      final second = service.confirm(token: 'token1', utterance: 'होय');
      expect(
        (second as ConfirmationDenied).reason,
        ConfirmationDenialReason.unknownToken,
      );
    });

    test('an expired token is rejected and removed', () {
      var now = DateTime(2026, 1, 1, 9);
      final service = ConfirmationService(
        tokenFactory: () => 'token1',
        clock: () => now,
      );
      service.request(createOutcome());
      now = now.add(const Duration(minutes: 3));
      final decision = service.confirm(token: 'token1', utterance: 'होय');
      expect(
        (decision as ConfirmationDenied).reason,
        ConfirmationDenialReason.tokenExpired,
      );
      expect(service.pendingCount, 0);
    });

    test('the expiry boundary is inclusive', () {
      var now = DateTime(2026, 1, 1, 9);
      final service = ConfirmationService(
        tokenFactory: () => 'token1',
        clock: () => now,
      );
      service.request(createOutcome());
      now = now.add(const Duration(minutes: 2));
      final decision = service.confirm(token: 'token1', utterance: 'होय');
      expect(
        (decision as ConfirmationDenied).reason,
        ConfirmationDenialReason.tokenExpired,
      );
    });

    test('a failed affirmation does not consume the token', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      final failed = service.confirm(token: 'token1', utterance: 'काय');
      expect(failed, isA<ConfirmationDenied>());
      expect(service.pendingCount, 1);
      expect(
        service.confirm(token: 'token1', utterance: 'होय'),
        isA<ConfirmationApproved>(),
      );
    });
  });

  group('Approved proposal is inert', () {
    test('approval returns a plan with the right title and due date', () {
      final service = ConfirmationService(tokenFactory: () => 'token1');
      service.request(createOutcome());
      final decision = service.confirm(
        token: 'token1',
        utterance: 'होय',
      ) as ConfirmationApproved;
      final confirmation = decision.confirmation;
      expect(confirmation.intent.title, 'फोन');
      expect(confirmation.intent.due, TimeWindow.tomorrow);
      expect(confirmation.plan.kind, PlannedActionKind.createTask);
      expect(confirmation.plan.mutatesData, isTrue);
      expect(confirmation.plan.parameters['title'], 'फोन');
      expect(confirmation.plan.parameters['due'], 'tomorrow');
    });

    test('planning before confirmation returns null', () {
      const planner = CommandPlanner();
      final outcome = createOutcome();
      expect(planner.plan(outcome), isNull);
    });
  });
}
