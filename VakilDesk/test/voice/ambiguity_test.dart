import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

import 'test_support.dart';

void main() {
  group('Time-window ambiguity', () {
    test('two hearing windows produce candidates', () {
      final outcome = expectAmbiguous('आज आणि उद्या सुनावणी');
      expect(outcome.reason, AmbiguityReason.conflictingTimeWindows);
      expect(outcome.candidates, hasLength(2));
      expect(outcome.suggestions, isNotEmpty);
    });

    test('two task due windows are ambiguous', () {
      final outcome = expectAmbiguous('today tomorrow call client task add');
      expect(outcome.reason, AmbiguityReason.conflictingTimeWindows);
      expect(
        outcome.candidates
            .map((candidate) => candidate.intent)
            .whereType<CreateTaskIntent>()
            .map((intent) => intent.due)
            .toSet(),
        <TimeWindow?>{TimeWindow.today, TimeWindow.tomorrow},
      );
    });
  });

  group('Intent-kind ambiguity', () {
    test('payment and pending tasks conflict', () {
      final outcome = expectAmbiguous('payment कामे दाखवा');
      expect(outcome.reason, AmbiguityReason.conflictingIntentKinds);
      final kinds = outcome.candidates
          .map((candidate) => candidate.label)
          .toSet();
      expect(kinds, containsAll(<String>['payment_summary', 'pending_tasks']));
    });

    test('task creation and task listing conflict', () {
      final outcome = expectAmbiguous('नवीन कामे दाखवा');
      expect(outcome.reason, AmbiguityReason.conflictingIntentKinds);
    });

    test('hearing and pending tasks conflict', () {
      final outcome = expectAmbiguous('आज सुनावणी कामे दाखवा');
      expect(outcome.reason, AmbiguityReason.conflictingIntentKinds);
    });

    test('case lookup and pending tasks conflict', () {
      final outcome = expectAmbiguous('केस 123/2024 ची कामे दाखवा');
      expect(outcome.reason, AmbiguityReason.conflictingIntentKinds);
      final kinds = outcome.candidates
          .map((candidate) => candidate.label)
          .toSet();
      expect(kinds, containsAll(<String>['case_lookup', 'pending_tasks']));
    });

    test('case lookup and payment summary conflict', () {
      final outcome = expectAmbiguous('case 123/2024 payment summary');
      expect(outcome.reason, AmbiguityReason.conflictingIntentKinds);
    });
  });

  group('Non-ambiguity guards', () {
    test('explicit payment search is not payment summary', () {
      final intent = expectIntent<CaseSearchIntent>('search payment');
      expect(intent.query, 'payment');
    });

    test('search does not turn a hearing query ambiguous', () {
      final intent = expectIntent<HearingQueryIntent>('show today hearings');
      expect(intent.period, TimeWindow.today);
    });

    test('ambiguous outcomes are never actionable', () {
      final outcome = expectAmbiguous('आज आणि उद्या सुनावणी');
      const planner = CommandPlanner();
      expect(planner.plan(outcome), isNull);
    });

    test('ambiguous outcomes cannot be confirmed', () {
      final confirmations = ConfirmationService(tokenFactory: () => 'token1');
      final outcome = expectAmbiguous('आज आणि उद्या सुनावणी');
      final request = confirmations.request(outcome);
      expect(request, isA<ConfirmationRequestDenied>());
      expect(
        (request as ConfirmationRequestDenied).reason,
        ConfirmationDenialReason.notRecognized,
      );
    });
  });
}
