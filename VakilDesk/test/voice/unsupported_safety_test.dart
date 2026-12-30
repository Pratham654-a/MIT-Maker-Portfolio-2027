import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

import 'test_support.dart';

void main() {
  group('Invalid and unsupported input', () {
    test('empty input', () {
      expectUnsupported('', reason: UnsupportedReason.emptyInput);
    });

    test('whitespace-only input', () {
      expectUnsupported('   ', reason: UnsupportedReason.emptyInput);
    });

    test('gibberish input', () {
      expectUnsupported(
        'qwertyuiop',
        reason: UnsupportedReason.unsupportedCommand,
      );
    });

    test('bare time window', () {
      expectUnsupported('tomorrow');
    });

    test('bare case noun', () {
      expectUnsupported('case');
    });

    test('bare search verb', () {
      expectUnsupported('search');
    });

    test('unsupported outcome carries suggestions', () {
      final outcome = expectUnsupported('qwertyuiop');
      expect(outcome.suggestions, isNotEmpty);
      expect(outcome.suggestions, contains('/help'));
    });

    test('unsupported outcome cannot be planned', () {
      const planner = CommandPlanner();
      final outcome = expectUnsupported('qwertyuiop');
      expect(planner.plan(outcome), isNull);
    });
  });

  group('Destructive commands are blocked', () {
    test('English delete case', () {
      expectUnsupported(
        'delete case 123/2024',
        reason: UnsupportedReason.forbiddenDestructiveAction,
      );
    });

    test('Marathi delete case', () {
      expectUnsupported(
        'केस डिलीट करा',
        reason: UnsupportedReason.forbiddenDestructiveAction,
      );
    });

    test('Hindi remove case', () {
      expectUnsupported(
        'केस हटाओ',
        reason: UnsupportedReason.forbiddenDestructiveAction,
      );
    });

    test('Marathi remove phrase', () {
      expectUnsupported(
        'केस काढून टाका',
        reason: UnsupportedReason.forbiddenDestructiveAction,
      );
    });

    test('cancel command', () {
      expectUnsupported(
        'सुनावणी रद्द करा',
        reason: UnsupportedReason.forbiddenDestructiveAction,
      );
    });

    test('typed delete command', () {
      expectUnsupported(
        '/delete case 123/2024',
        reason: UnsupportedReason.forbiddenDestructiveAction,
      );
    });
  });

  group('Financial commands are blocked', () {
    test('English pay', () {
      expectUnsupported(
        'pay the court fee',
        reason: UnsupportedReason.forbiddenFinancialTransaction,
      );
    });

    test('Hindi make payment', () {
      expectUnsupported(
        'भुगतेन करा',
        reason: UnsupportedReason.forbiddenFinancialTransaction,
      );
    });

    test('Marathi send money', () {
      expectUnsupported(
        'पैसे पाठवा',
        reason: UnsupportedReason.forbiddenFinancialTransaction,
      );
    });

    test('typed pay command', () {
      expectUnsupported(
        '/pay',
        reason: UnsupportedReason.forbiddenFinancialTransaction,
      );
    });
  });

  group('Safety model invariants', () {
    test('only task creation is a mutation', () {
      const intents = <CommandIntent>[
        HearingQueryIntent(period: TimeWindow.today),
        CaseSearchIntent(query: 'sharma'),
        CaseLookupIntent(caseNumber: '123/2024'),
        PendingTasksIntent(),
        PaymentSummaryIntent(),
        HelpIntent(),
        CreateTaskIntent(title: 'call client'),
      ];
      final mutations = intents.where((intent) => intent.isMutation).toList();
      expect(mutations, hasLength(1));
      expect(mutations.single, isA<CreateTaskIntent>());
    });

    test('read-only intents plan without mutating', () {
      const planner = CommandPlanner();
      const intent = HearingQueryIntent(period: TimeWindow.tomorrow);
      final plan = planner.planReadOnly(intent);
      expect(plan, isNotNull);
      expect(plan!.mutatesData, isFalse);
      expect(plan.kind, PlannedActionKind.showHearings);
    });

    test('unconfirmed task creation cannot be planned read-only', () {
      const planner = CommandPlanner();
      const intent = CreateTaskIntent(title: 'call client');
      expect(planner.planReadOnly(intent), isNull);
    });

    test('confirmation is required for every task proposal', () {
      final outcome = expectRecognized('add task call client');
      expect(outcome.requiresConfirmation, isTrue);
      const planner = CommandPlanner();
      expect(planner.plan(outcome), isNull);
    });

    test('a task proposal title is not executed by the module', () {
      const planner = CommandPlanner();
      const intent = CreateTaskIntent(title: 'call client');
      final plan = planner.planConfirmedTask(intent);
      expect(plan.mutatesData, isTrue);
      expect(plan.kind, PlannedActionKind.createTask);
      expect(plan.parameters['title'], 'call client');
    });
  });
}
