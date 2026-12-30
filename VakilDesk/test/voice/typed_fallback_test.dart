import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

import 'test_support.dart';

void main() {
  group('Typed read-only commands', () {
    test('/help', () {
      expectIntent<HelpIntent>('/help');
    });

    test('/hearing today', () {
      final intent = expectIntent<HearingQueryIntent>('/hearing today');
      expect(intent.period, TimeWindow.today);
    });

    test('/hearing tomorrow', () {
      final intent = expectIntent<HearingQueryIntent>('/hearing tomorrow');
      expect(intent.period, TimeWindow.tomorrow);
    });

    test('/hearing week', () {
      final intent = expectIntent<HearingQueryIntent>('/hearing week');
      expect(intent.period, TimeWindow.thisWeek);
    });

    test('/hearing this week', () {
      final intent = expectIntent<HearingQueryIntent>('/hearing this week');
      expect(intent.period, TimeWindow.thisWeek);
    });

    test('/hearing with a multilingual window', () {
      final intent = expectIntent<HearingQueryIntent>('/hearing आज');
      expect(intent.period, TimeWindow.today);
    });

    test('/hearing with a case number', () {
      final intent = expectIntent<HearingQueryIntent>(
        '/hearing tomorrow case RCS/123/2024',
      );
      expect(intent.period, TimeWindow.tomorrow);
      expect(intent.caseNumber, 'RCS/123/2024');
    });

    test('/case', () {
      final intent = expectIntent<CaseLookupIntent>('/case 123/2024');
      expect(intent.caseNumber, '123/2024');
    });

    test('/case with a prefix', () {
      final intent = expectIntent<CaseLookupIntent>('/case rcs/123/2024');
      expect(intent.caseNumber, 'RCS/123/2024');
    });

    test('/search', () {
      final intent = expectIntent<CaseSearchIntent>('/search sharma');
      expect(intent.query, 'sharma');
    });

    test('/tasks', () {
      expectIntent<PendingTasksIntent>('/tasks');
    });

    test('/tasks pending', () {
      expectIntent<PendingTasksIntent>('/tasks pending');
    });

    test('/payments', () {
      expectIntent<PaymentSummaryIntent>('/payments');
    });
  });

  group('Typed task creation', () {
    test('basic proposal', () {
      final intent = expectIntent<CreateTaskIntent>('/task create call client');
      expect(intent.title, 'call client');
      expect(intent.due, isNull);
    });

    test('with due window', () {
      final intent = expectIntent<CreateTaskIntent>(
        '/task create due tomorrow call client',
      );
      expect(intent.title, 'call client');
      expect(intent.due, TimeWindow.tomorrow);
    });

    test('with due window and case number', () {
      final intent = expectIntent<CreateTaskIntent>(
        '/task create due week case 123/2024 call client',
      );
      expect(intent.title, 'call client');
      expect(intent.due, TimeWindow.thisWeek);
      expect(intent.caseNumber, '123/2024');
    });

    test('typed task creation requires confirmation', () {
      final outcome = expectRecognized('/task create call client');
      expect(outcome.requiresConfirmation, isTrue);
    });
  });

  group('Typed command errors', () {
    test('unknown command', () {
      final outcome = expectUnsupported(
        '/unknown',
        reason: UnsupportedReason.invalidTypedCommand,
      );
      expect(outcome.suggestions, contains('/help'));
    });

    test('/hearing without a window', () {
      expectUnsupported(
        '/hearing',
        reason: UnsupportedReason.missingTimeWindow,
      );
    });

    test('/hearing with two windows is ambiguous', () {
      final outcome = expectAmbiguous('/hearing today tomorrow');
      expect(outcome.reason, AmbiguityReason.conflictingTimeWindows);
    });

    test('/hearing with an unexpected token', () {
      expectUnsupported(
        '/hearing today please extra',
        reason: UnsupportedReason.invalidTypedCommand,
      );
    });

    test('/case without an argument', () {
      expectUnsupported('/case', reason: UnsupportedReason.invalidTypedCommand);
    });

    test('/case with a date', () {
      expectUnsupported(
        '/case 14/12/2026',
        reason: UnsupportedReason.invalidTypedCommand,
      );
    });

    test('/case with extra tokens', () {
      expectUnsupported(
        '/case 123/2024 extra',
        reason: UnsupportedReason.invalidTypedCommand,
      );
    });

    test('/search without a term', () {
      expectUnsupported('/search', reason: UnsupportedReason.missingSearchTerm);
    });

    test('/tasks with an unknown filter', () {
      expectUnsupported(
        '/tasks done',
        reason: UnsupportedReason.invalidTypedCommand,
      );
    });

    test('/task without create', () {
      expectUnsupported(
        '/task list',
        reason: UnsupportedReason.invalidTypedCommand,
      );
    });

    test('/task create without a title', () {
      expectUnsupported(
        '/task create',
        reason: UnsupportedReason.missingTaskTitle,
      );
    });

    test('/task create with due but no title', () {
      expectUnsupported(
        '/task create due tomorrow',
        reason: UnsupportedReason.missingTaskTitle,
      );
    });

    test('/task create with an invalid case number', () {
      expectUnsupported(
        '/task create case abc call client',
        reason: UnsupportedReason.invalidTypedCommand,
      );
    });

    test('/payments with extra tokens', () {
      expectUnsupported(
        '/payments all',
        reason: UnsupportedReason.invalidTypedCommand,
      );
    });

    test('/help with extra tokens', () {
      expectUnsupported(
        '/help me',
        reason: UnsupportedReason.invalidTypedCommand,
      );
    });
  });

  group('Typed safety and fallback', () {
    test('/delete is blocked', () {
      expectUnsupported(
        '/delete 123/2024',
        reason: UnsupportedReason.forbiddenDestructiveAction,
      );
    });

    test('/pay is blocked', () {
      expectUnsupported(
        '/pay 5000',
        reason: UnsupportedReason.forbiddenFinancialTransaction,
      );
    });

    test('unsupported natural language offers typed fallbacks', () {
      final outcome = expectUnsupported('कृपया काहीतरी करा');
      expect(outcome.suggestions, isNotEmpty);
      expect(
        outcome.suggestions.any((suggestion) => suggestion.startsWith('/')),
        isTrue,
      );
    });

    test('suggestions are inert strings', () {
      expect(CommandSuggestions.all, isNotEmpty);
      expect(CommandSuggestions.all, contains('/help'));
    });
  });
}
