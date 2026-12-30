import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

void main() {
  const normalizer = TextNormalizer();

  group('TextNormalizer digits', () {
    test('converts every Devanagari digit', () {
      expect(normalizer.convertDevanagariDigits('०१२३४५६७८९'), '0123456789');
    });

    test('converts Devanagari digits inside a case number', () {
      expect(normalizer.normalize('म.नं. १२३/२०२४'), 'म नं 123/2024');
    });

    test('converts mixed Latin and Devanagari digits', () {
      expect(normalizer.normalize('abc १२3'), 'abc 123');
    });

    test('defensively converts Arabic-Indic digits', () {
      expect(normalizer.convertDigits('١٢٣'), '123');
    });
  });

  group('TextNormalizer script handling', () {
    test('lower-cases English without changing Devanagari', () {
      expect(normalizer.normalize('HEARINGS आजच्या'), 'hearings आजच्या');
    });

    test('folds pre-composed nukta characters', () {
      expect(normalizer.normalize('ज़र'), 'जर');
    });

    test('removes combining nukta', () {
      expect(normalizer.normalize('ज\u093Cर'), 'जर');
    });

    test('removes zero-width characters', () {
      expect(normalizer.normalize('के\u200Bस'), 'केस');
    });

    test('joins English apostrophes into one token', () {
      expect(normalizer.normalize("today's client's"), 'todays clients');
    });

    test('preserves the slash used by case numbers', () {
      expect(normalizer.normalize('केस १२३/ २०२४'), 'केस 123/ 2024');
    });
  });

  group('TextNormalizer punctuation and whitespace', () {
    test('removes Devanagari danda and question marks', () {
      expect(normalizer.normalize('सुनावणी। आज?'), 'सुनावणी आज');
    });

    test('flattens punctuation and collapses whitespace', () {
      expect(normalizer.normalize('  Hello,   WORLD!  '), 'hello world');
    });

    test('preserves the case type in dotted abbreviations', () {
      expect(normalizer.normalize('O.S. 123/2024'), 'os/123/2024');
    });

    test('returns empty for empty input', () {
      expect(normalizer.normalize(''), '');
    });

    test('returns empty for whitespace-only input', () {
      expect(normalizer.normalize('   \t  '), '');
    });

    test('tokenizes normalised text', () {
      expect(normalizer.tokenize('माझी बाकी कामे'), <String>[
        'माझी',
        'बाकी',
        'कामे',
      ]);
    });
  });
}
