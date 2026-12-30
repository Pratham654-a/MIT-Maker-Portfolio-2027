import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/diary_migration/diary_extractor.dart';
import 'package:vakildesk/diary_migration/diary_models.dart';

void main() {
  const extractor = DiaryExtractor();

  group('Diary field extraction', () {
    test('extracts labeled English fields and preserves review evidence', () {
      final draft = extractor.extract('''
Case No: WP 123/2024
CNR No: MHCT010000012024
Client: Nisha Rao
Court: Bombay High Court
Next date: 15/01/2027
Task: File reply
Due date: 16/01/2027
Notes: Bring the signed affidavit
''');

      expect(draft.caseNumber, '123');
      expect(draft.caseType, 'WP');
      expect(draft.caseYear, 2024);
      expect(draft.cnrNumber, 'MHCT010000012024');
      expect(draft.clientName, 'Nisha Rao');
      expect(draft.courtName, 'Bombay High Court');
      expect(draft.hearingDate, DateTime(2027, 1, 15));
      expect(draft.taskTitle, 'File reply');
      expect(draft.taskDeadline, DateTime(2027, 1, 16));
      expect(draft.notes, 'Bring the signed affidavit');
      expect(
        draft.evidence[DiaryField.hearingDate]?.certainty,
        ExtractionCertainty.supported,
      );
    });

    test('extracts common unlabelled case-type identifiers', () {
      final draft = extractor.extract('W.P. No. 33/2025');

      expect(draft.caseNumber, '33');
      expect(draft.caseType, 'W.P.');
      expect(draft.caseYear, 2025);
    });

    test('normalizes Devanagari numerals in Hindi diary text', () {
      final draft = extractor.extract('''
प्रकरण क्रमांक: १२३/२०२४
अर्जदार: कविता शर्मा
न्यायालय: जिला न्यायालय
सुनवाई की तारीख: १५/०१/२०२७
कार्य: जवाब दाखिल करें
अंतिम तारीख: १६/०१/२०२७
टिप्पणी: मूल दस्तावेज साथ लाएं
''');

      expect(draft.caseNumber, '123');
      expect(draft.caseYear, 2024);
      expect(draft.clientName, 'कविता शर्मा');
      expect(draft.courtName, 'जिला न्यायालय');
      expect(draft.hearingDate, DateTime(2027, 1, 15));
      expect(draft.taskDeadline, DateTime(2027, 1, 16));
      expect(draft.notes, 'मूल दस्तावेज साथ लाएं');
    });

    test('normalizes Devanagari numerals in Marathi diary text', () {
      final draft = extractor.extract('''
प्रकरण क्रमांक: ४५/२०२५
वादी: राधा देशमुख
न्यायालय: पुणे जिल्हा न्यायालय
सुनावणीची तारीख: ०५/०२/२०२७
काम: उत्तर दाखल करा
मुदत: ०८/०२/२०२७
नोंद: प्रतिज्ञापत्र तयार करा
''');

      expect(draft.caseNumber, '45');
      expect(draft.caseYear, 2025);
      expect(draft.clientName, 'राधा देशमुख');
      expect(draft.hearingDate, DateTime(2027, 2, 5));
      expect(draft.taskTitle, 'उत्तर दाखल करा');
      expect(draft.taskDeadline, DateTime(2027, 2, 8));
      expect(draft.notes, 'प्रतिज्ञापत्र तयार करा');
    });

    test('does not invent missing fields', () {
      final draft = extractor.extract('Diary reviewed on 10/03/2027');

      expect(draft.caseNumber, isEmpty);
      expect(draft.caseType, isEmpty);
      expect(draft.caseYear, isNull);
      expect(draft.cnrNumber, isEmpty);
      expect(draft.clientName, isEmpty);
      expect(draft.courtName, isEmpty);
      expect(draft.hearingDate, isNull);
      expect(draft.taskTitle, isEmpty);
      expect(draft.taskDeadline, isNull);
      expect(draft.notes, isEmpty);
      expect(
        draft.evidence[DiaryField.hearingDate]?.certainty,
        ExtractionCertainty.missing,
      );
    });

    test('rejects invalid and ambiguous hearing dates', () {
      final invalid = extractor.extract('Next date: 31/02/2027');
      expect(invalid.hearingDate, isNull);
      expect(
        invalid.evidence[DiaryField.hearingDate]?.certainty,
        ExtractionCertainty.reviewRequired,
      );

      final ambiguous = extractor.extract(
        'Next date: 15/01/2027 or 16/01/2027',
      );
      expect(ambiguous.hearingDate, isNull);
      expect(
        ambiguous.evidence[DiaryField.hearingDate]?.certainty,
        ExtractionCertainty.ambiguous,
      );
    });

    test('marks multiple labeled fields ambiguous instead of choosing one', () {
      final draft = extractor.extract('''
Case No: CIV 123/2024
Case No: CIV 124/2024
''');
      expect(draft.caseNumber, isEmpty);
      expect(
        draft.evidence[DiaryField.caseNumber]?.certainty,
        ExtractionCertainty.ambiguous,
      );
    });

    test('supports advocate corrections after extraction', () {
      final draft = extractor.extract('Client: OCR misspelling');
      draft.clientName = 'Corrected Client';
      draft.caseNumber = '45';

      expect(draft.clientName, 'Corrected Client');
      expect(draft.caseNumber, '45');
    });
  });
}
