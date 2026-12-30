import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

import 'test_support.dart';

void main() {
  group('Marathi hearing queries', () {
    test('today', () {
      final intent = expectIntent<HearingQueryIntent>('आजच्या सुनावणी दाखवा');
      expect(intent.period, TimeWindow.today);
    });

    test('tomorrow', () {
      final intent = expectIntent<HearingQueryIntent>('उद्याची सुनावणी');
      expect(intent.period, TimeWindow.tomorrow);
    });

    test('this week', () {
      final intent = expectIntent<HearingQueryIntent>(
        'या आठवड्यातील सुनावणी सांगा',
      );
      expect(intent.period, TimeWindow.thisWeek);
    });

    test('court peshi synonym', () {
      final intent = expectIntent<HearingQueryIntent>('आजची पेशी');
      expect(intent.period, TimeWindow.today);
    });

    test('week spelling variant', () {
      final intent = expectIntent<HearingQueryIntent>('सप्ताहातील सुनावणी');
      expect(intent.period, TimeWindow.thisWeek);
    });
  });

  group('Hindi hearing queries', () {
    test('today', () {
      final intent = expectIntent<HearingQueryIntent>('आज की सुनवाई');
      expect(intent.period, TimeWindow.today);
    });

    test('ambiguous कल', () {
      expectAmbiguous('कल की सुनवाई');
    });

    test('unsupported काल', () {
      expectUnsupported('काल सुनवाई दिखाओ');
    });

    test('this week', () {
      final intent = expectIntent<HearingQueryIntent>('इस हफ्ते की सुनवाई');
      expect(intent.period, TimeWindow.thisWeek);
    });

    test('sunwai spelling variant', () {
      final intent = expectIntent<HearingQueryIntent>('आज सुनवायी');
      expect(intent.period, TimeWindow.today);
    });
  });

  group('English hearing queries', () {
    test('today', () {
      final intent = expectIntent<HearingQueryIntent>("today's hearings");
      expect(intent.period, TimeWindow.today);
    });

    test('tomorrow', () {
      final intent = expectIntent<HearingQueryIntent>('show tomorrow hearings');
      expect(intent.period, TimeWindow.tomorrow);
    });

    test('weekly', () {
      final intent = expectIntent<HearingQueryIntent>('weekly hearings');
      expect(intent.period, TimeWindow.thisWeek);
    });

    test('this week', () {
      final intent = expectIntent<HearingQueryIntent>(
        'list this week hearings',
      );
      expect(intent.period, TimeWindow.thisWeek);
    });

    test('do not confuse hearing query with case search', () {
      final intent = expectIntent<HearingQueryIntent>("show today's hearings");
      expect(intent.period, TimeWindow.today);
    });
  });

  group('Mixed-language hearing queries', () {
    test('English window with Marathi noun', () {
      final intent = expectIntent<HearingQueryIntent>('tomorrow च्या सुनावणी');
      expect(intent.period, TimeWindow.tomorrow);
    });

    test('Marathi window with English noun', () {
      final intent = expectIntent<HearingQueryIntent>('आज hearings दाखवा');
      expect(intent.period, TimeWindow.today);
    });

    test('Hindi window with Marathi noun', () {
      expectAmbiguous('कल सुनावणी');
    });
  });

  group('Hearing query boundaries', () {
    test('multiple time windows are ambiguous', () {
      final outcome = expectAmbiguous('आज आणि उद्या सुनावणी');
      expect(outcome.reason, AmbiguityReason.conflictingTimeWindows);
      expect(outcome.candidates.length, 2);
      expect(
        outcome.candidates
            .map((candidate) => (candidate.intent as HearingQueryIntent).period)
            .toSet(),
        <TimeWindow>{TimeWindow.today, TimeWindow.tomorrow},
      );
    });

    test('two English windows are ambiguous', () {
      expectAmbiguous('today tomorrow hearings');
    });

    test('hearing noun without a window is unsupported', () {
      final outcome = expectUnsupported(
        'सुनावणी दाखवा',
        reason: UnsupportedReason.missingTimeWindow,
      );
      expect(outcome.suggestions, contains('/hearing today'));
    });

    test('bare time window is unsupported', () {
      expectUnsupported('आज', reason: UnsupportedReason.unsupportedCommand);
    });

    test('unsupported month query does not invent a window', () {
      expectUnsupported(
        'महिन्याच्या सुनावणी',
        reason: UnsupportedReason.missingTimeWindow,
      );
    });

    test('hearing query is read-only', () {
      final outcome = expectRecognized('आजच्या सुनावणी');
      expect(outcome.requiresConfirmation, isFalse);
      expect(outcome.intent.isMutation, isFalse);
    });
  });
}
