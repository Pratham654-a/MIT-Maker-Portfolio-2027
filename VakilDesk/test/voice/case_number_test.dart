import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

import 'test_support.dart';

void main() {
  const extractor = CaseNumberExtractor();
  const normalizer = TextNormalizer();

  group('CaseNumberExtractor formats', () {
    test('multiple references are never silently narrowed to the first', () {
      expect(extractor.extract('123/2024 456/2025'), isNull);
      for (final text in [
        '123/2024 and 456/2025',
        'उद्या १२३/२०२४ ४५६/२०२५ सुनावणी',
        'add task call 123/2024 456/2025',
        '/task create case 123/2024 case 456/2025 call',
      ]) {
        expect(
          expectAmbiguous(text).reason,
          AmbiguityReason.multipleCaseNumbers,
        );
      }
    });

    test('dotted type and leading zeroes survive normalization', () {
      for (final text in [
        'O.S. ०१२/२०२४',
        '/case O.S./012/2024',
        'O.S.012/2024',
      ]) {
        expect(expectIntent<CaseLookupIntent>(text).caseNumber, 'OS/012/2024');
      }
    });

    test('invalid scope cannot become a global query or unlinked task', () {
      expectUnsupported('today hearings case 123/1888');
      expectUnsupported('add task call client case 14/12/2026');
      expectUnsupported('14/12');
      expectUnsupported('/hearing today case');
      expectUnsupported('/case 123/2024 today');
    });
    test('extracts an ordinary numeric case number', () {
      final match = extractor.extract('फाइल 123/2024 पहा');
      expect(match, isNotNull);
      expect(match!.value, '123/2024');
    });

    test('canonicalises an alphabetic prefix', () {
      final match = extractor.extract('rcs/123/2024');
      expect(match!.value, 'RCS/123/2024');
    });

    test('accepts spaces around separators', () {
      final match = extractor.extract('123 / 2024');
      expect(match!.value, '123/2024');
    });

    test('accepts a two digit year', () {
      expect(extractor.extract('123/24')!.value, '123/24');
    });

    test('extracts from Devanagari digits after normalisation', () {
      final normalized = normalizer.normalize('म.नं. ९८७/२०२५');
      final match = extractor.extract(normalized);
      expect(match!.value, '987/2025');
    });

    test('returns null when no case number exists', () {
      expect(extractor.extract('आजच्या सुनावणी'), isNull);
    });

    test('returns all non-overlapping case numbers', () {
      final matches = extractor.extractAll('123/2024 आणि 456/2025');
      expect(matches.map((match) => match.value).toList(), <String>[
        '123/2024',
        '456/2025',
      ]);
    });

    test('keeps leading zeroes in the serial number', () {
      expect(extractor.extract('0042/2024')!.value, '0042/2024');
    });
  });

  group('CaseNumberExtractor date and boundary safety', () {
    test('rejects a dd/mm/yyyy date', () {
      expect(extractor.extract('14/12/2026'), isNull);
    });

    test('rejects a case-like date with a prefixed type', () {
      expect(extractor.extract('rcs/14/12/2026'), isNull);
    });

    test('rejects an implausible four digit year', () {
      expect(extractor.extract('123/1888'), isNull);
    });

    test('rejects a three digit year', () {
      expect(extractor.extract('123/123'), isNull);
    });

    test('rejects a number embedded in a longer token', () {
      expect(extractor.extract('abc123/2024'), isNull);
    });
  });

  group('Case number intents', () {
    test('looks up a plain case number', () {
      final intent = expectIntent<CaseLookupIntent>('123/2024');
      expect(intent.caseNumber, '123/2024');
    });

    test('looks up a Marathi case number command', () {
      final intent = expectIntent<CaseLookupIntent>('केस १२३/२०२४ शोधा');
      expect(intent.caseNumber, '123/2024');
    });

    test('looks up a prefixed case number', () {
      final intent = expectIntent<CaseLookupIntent>('RCS/123/2024 पहा');
      expect(intent.caseNumber, 'RCS/123/2024');
    });

    test('looks up a case number written with an abbreviation', () {
      final intent = expectIntent<CaseLookupIntent>('म.नं. १२३/२०२४');
      expect(intent.caseNumber, '123/2024');
    });

    test('scopes a hearing query to a case number', () {
      final intent = expectIntent<HearingQueryIntent>(
        'RCS/123/2024 ची उद्याची सुनावणी',
      );
      expect(intent.period, TimeWindow.tomorrow);
      expect(intent.caseNumber, 'RCS/123/2024');
    });

    test('attaches a case number to a task proposal', () {
      final intent = expectIntent<CreateTaskIntent>(
        'उद्या १२३/२०२४ साठी फोन टास्क तयार करा',
      );
      expect(intent.caseNumber, '123/2024');
      expect(intent.due, TimeWindow.tomorrow);
      expect(intent.title, 'फोन');
    });

    test('does not treat a date as a case lookup', () {
      expectUnsupported('14/12/2026');
    });
  });
}
