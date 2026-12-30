import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

import 'test_support.dart';

void main() {
  group('Marathi case search', () {
    test('finds a party name', () {
      final intent = expectIntent<CaseSearchIntent>('केस शर्मा शोधा');
      expect(intent.query, 'शर्मा');
    });

    test('finds a multi-word query', () {
      final intent = expectIntent<CaseSearchIntent>(
        'राम पाटील नावाचे केस शोधा',
      );
      expect(intent.query, 'राम पाटील नावाचे');
    });

    test('case noun after the search term', () {
      final intent = expectIntent<CaseSearchIntent>('राम पाटील केस शोधा');
      expect(intent.query, 'राम पाटील');
    });
  });

  group('Hindi case search', () {
    test('finds a party name', () {
      final intent = expectIntent<CaseSearchIntent>('केस राम पाटील खोजो');
      expect(intent.query, 'राम पाटील');
    });

    test('finds with dhoondo spelling', () {
      final intent = expectIntent<CaseSearchIntent>('केस वर्मा ढूंढो');
      expect(intent.query, 'वर्मा');
    });
  });

  group('English case search', () {
    test('find case', () {
      final intent = expectIntent<CaseSearchIntent>('find case Sharma');
      expect(intent.query, 'sharma');
    });

    test('search without the case noun', () {
      final intent = expectIntent<CaseSearchIntent>('search Sharma');
      expect(intent.query, 'sharma');
    });

    test('internal stopwords are preserved in a name', () {
      final intent = expectIntent<CaseSearchIntent>(
        'search case State of Maharashtra',
      );
      expect(intent.query, 'state of maharashtra');
    });

    test('explicit payment search is still a case search', () {
      final intent = expectIntent<CaseSearchIntent>('search payment dispute');
      expect(intent.query, 'payment dispute');
    });
  });

  group('Mixed-language case search', () {
    test('Marathi query with English verb', () {
      final intent = expectIntent<CaseSearchIntent>('राम पाटील case search');
      expect(intent.query, 'राम पाटील');
    });

    test('Devanagari query with English case noun', () {
      final intent = expectIntent<CaseSearchIntent>('शर्मा case शोधा');
      expect(intent.query, 'शर्मा');
    });
  });

  group('Case search boundaries', () {
    test('missing search term is unsupported', () {
      expectUnsupported(
        'केस शोधा',
        reason: UnsupportedReason.missingSearchTerm,
      );
    });

    test('missing English search term is unsupported', () {
      expectUnsupported(
        'find case',
        reason: UnsupportedReason.missingSearchTerm,
      );
    });

    test('search is read-only', () {
      final outcome = expectRecognized('केस शर्मा शोधा');
      expect(outcome.requiresConfirmation, isFalse);
    });

    test('show hearings is not hijacked by search', () {
      final intent = expectIntent<HearingQueryIntent>('show today hearings');
      expect(intent.period, TimeWindow.today);
    });

    test('show payments is not hijacked by search', () {
      final intent = expectIntent<PaymentSummaryIntent>('show payments');
      expect(intent, const PaymentSummaryIntent());
    });
  });
}
