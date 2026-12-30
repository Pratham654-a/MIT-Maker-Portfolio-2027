import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/diary_migration/diary_duplicate_detector.dart';
import 'package:vakildesk/diary_migration/diary_models.dart';

void main() {
  const detector = DiaryDuplicateDetector();

  test('ordinary case number alone is only a possible duplicate', () {
    final matches = detector.findMatches(
      DiaryEntryDraft(caseNumber: '17'),
      const [
        DiaryCaseRecord(
          id: 1,
          caseNumber: '17',
          clientName: 'A Client',
          courtName: 'Court A',
        ),
      ],
    );

    expect(matches, hasLength(1));
    expect(matches.single.kind, DuplicateKind.possible);
  });

  test('same number, type, year, court and client is exact', () {
    final matches = detector.findMatches(
      DiaryEntryDraft(
        caseNumber: '17',
        caseType: 'CIV',
        caseYear: 2024,
        clientName: 'A Client',
        selectedClientId: 7,
        courtName: 'Court A',
      ),
      const [
        DiaryCaseRecord(
          id: 1,
          caseNumber: '17',
          caseType: 'civ',
          caseYear: 2024,
          clientName: 'a client',
          clientId: 7,
          courtName: 'court a',
        ),
      ],
    );

    expect(matches.single.kind, DuplicateKind.exact);
  });

  test('CNR equality is an exact match', () {
    final matches = detector.findMatches(
      DiaryEntryDraft(cnrNumber: 'MHCT010000012024'),
      const [
        DiaryCaseRecord(
          id: 1,
          caseNumber: '18',
          clientName: 'Different Client',
          courtName: 'Different Court',
          cnrNumber: 'mhct010000012024',
        ),
      ],
    );

    expect(matches.single.kind, DuplicateKind.exact);
  });

  test('does not call different ordinary case numbers duplicates', () {
    final matches = detector.findMatches(
      DiaryEntryDraft(
        caseNumber: '18',
        caseType: 'CIV',
        caseYear: 2024,
        clientName: 'A Client',
        courtName: 'Court A',
      ),
      const [
        DiaryCaseRecord(
          id: 1,
          caseNumber: '17',
          caseType: 'CIV',
          caseYear: 2024,
          clientName: 'A Client',
          courtName: 'Court A',
        ),
      ],
    );

    expect(matches, isEmpty);
  });

  test(
    'uses the same court, selected client and hearing day as weak evidence',
    () {
      final matches = detector.findMatches(
        DiaryEntryDraft(
          selectedClientId: 7,
          clientName: 'A Client',
          courtName: 'Court A',
          hearingDate: DateTime(2027, 1, 15),
        ),
        const [
          DiaryCaseRecord(
            id: 1,
            caseNumber: 'OTHER-CASE',
            clientName: 'A Client',
            clientId: 7,
            courtName: 'Court A',
            hearingDate: '2027-01-15',
          ),
        ],
      );

      expect(matches.single.kind, DuplicateKind.possible);
    },
  );
}
