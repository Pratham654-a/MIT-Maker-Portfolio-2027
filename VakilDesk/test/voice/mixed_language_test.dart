import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

import 'test_support.dart';

void main() {
  group('Mixed-language commands', () {
    test('English window, Marathi hearing noun', () {
      final intent = expectIntent<HearingQueryIntent>('tomorrow च्या सुनावणी');
      expect(intent.period, TimeWindow.tomorrow);
    });

    test('Marathi window, English hearing noun', () {
      final intent = expectIntent<HearingQueryIntent>('आज hearings किती');
      expect(intent.period, TimeWindow.today);
    });

    test('English due window, Marathi task noun', () {
      final intent = expectIntent<CreateTaskIntent>(
        'tomorrow कॉल करा टास्क तयार करा',
      );
      expect(intent.due, TimeWindow.tomorrow);
      expect(intent.title, 'कॉल करा');
    });

    test('English pending cue, Marathi task noun', () {
      expectIntent<PendingTasksIntent>('pending कामे दाखवा');
    });

    test('English payment noun, Hindi query cue', () {
      expectIntent<PaymentSummaryIntent>('payment बाकी किती');
    });

    test('Hindi window, English case search', () {
      expectAmbiguous('कल case search Sharma');
    });

    test('English case number, Marathi lookup verb', () {
      final intent = expectIntent<CaseLookupIntent>('RCS/123/2024 ची माहिती');
      expect(intent.caseNumber, 'RCS/123/2024');
    });

    test('Marathi due, Hindi task noun, English title', () {
      final intent = expectIntent<CreateTaskIntent>(
        'उद्या call client टास्क बनाओ',
      );
      expect(intent.title, 'call client');
      expect(intent.due, TimeWindow.tomorrow);
    });
  });
}
