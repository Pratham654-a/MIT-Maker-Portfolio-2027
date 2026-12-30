import 'diary_models.dart';
import 'diary_extractor.dart';

enum DuplicateKind { exact, possible }

class DiaryDuplicate {
  const DiaryDuplicate({required this.record, required this.kind});

  final DiaryCaseRecord record;
  final DuplicateKind kind;
}

class DiaryDuplicateDetector {
  const DiaryDuplicateDetector();

  List<DiaryDuplicate> findMatches(
    DiaryEntryDraft draft,
    Iterable<DiaryCaseRecord> records,
  ) {
    final matches = <DiaryDuplicate>[];
    for (final record in records) {
      final kind = _compare(draft, record);
      if (kind != null) matches.add(DiaryDuplicate(record: record, kind: kind));
    }
    return matches;
  }

  DuplicateKind? _compare(DiaryEntryDraft draft, DiaryCaseRecord record) {
    final cnr = _normalize(draft.cnrNumber);
    final recordCnr = _normalize(record.cnrNumber ?? '');
    if (cnr.isNotEmpty && recordCnr.isNotEmpty && cnr == recordCnr) {
      return DuplicateKind.exact;
    }

    final caseNumber = _normalize(draft.caseNumber);
    final existingNumber = _normalize(record.caseNumber);
    final caseType = _normalize(draft.caseType);
    final existingType = _normalize(record.caseType ?? '');
    final caseYear = draft.caseYear;
    final existingYear = record.caseYear;
    final sameTypeAndYear =
        caseType.isNotEmpty &&
        caseType == existingType &&
        caseYear != null &&
        caseYear == existingYear;
    final sameCourt =
        _normalize(draft.courtName).isNotEmpty &&
        _normalize(draft.courtName) == _normalize(record.courtName);
    final sameClientIdentity =
        draft.selectedClientId != null &&
        draft.selectedClientId == record.clientId;

    // Legacy cases often store the type and year inside caseNumber.
    final numberPart = RegExp(
      r'^(?:[A-Za-z. ]+[/ -]?)?(\d{1,8})(?:[./-]\d{4})?$',
    );
    String? serial(String value) => numberPart
        .firstMatch(DiaryExtractor.normalizeDigits(value).trim())
        ?.group(1);
    if (caseNumber != existingNumber &&
        serial(draft.caseNumber) != null &&
        serial(draft.caseNumber) == serial(record.caseNumber)) {
      return DuplicateKind.possible;
    }
    if (caseNumber.isEmpty ||
        existingNumber.isEmpty ||
        caseNumber != existingNumber) {
      return sameCourt &&
              sameClientIdentity &&
              _sameHearingDay(draft.hearingDate, record.hearingDate)
          ? DuplicateKind.possible
          : null;
    }

    if (sameTypeAndYear && sameCourt && sameClientIdentity) {
      return DuplicateKind.exact;
    }
    return DuplicateKind.possible;
  }

  bool _sameHearingDay(DateTime? proposed, String? existing) {
    if (proposed == null || existing == null) return false;
    final isoDate = DateTime.tryParse(existing);
    if (isoDate != null) {
      return isoDate.year == proposed.year &&
          isoDate.month == proposed.month &&
          isoDate.day == proposed.day;
    }
    final match = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(existing);
    if (match == null) return false;
    return int.tryParse(match.group(1)!) == proposed.day &&
        int.tryParse(match.group(2)!) == proposed.month &&
        int.tryParse(match.group(3)!) == proposed.year;
  }

  String _normalize(String value) =>
      DiaryExtractor.normalizeDigits(value)
          .toUpperCase()
          .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true), '');
}
