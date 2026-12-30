enum DiaryField {
  caseNumber,
  caseType,
  caseYear,
  cnrNumber,
  clientName,
  courtName,
  hearingDate,
  taskTitle,
  taskDeadline,
  notes,
  opponent,
  purpose,
  stage,
  feeReference,
}

enum ExtractionCertainty { supported, reviewRequired, ambiguous, missing }

class FieldEvidence {
  const FieldEvidence(this.certainty, {this.source});

  final ExtractionCertainty certainty;
  final String? source;
}

class DiaryEntryDraft {
  DiaryEntryDraft({
    this.caseNumber = '',
    this.caseType = '',
    this.caseYear,
    this.cnrNumber = '',
    this.clientName = '',
    this.courtName = '',
    this.hearingDate,
    this.taskTitle = '',
    this.taskDeadline,
    this.notes = '',
    this.opponent = '',
    this.purpose = '',
    this.stage = '',
    this.feeReference = '',
    this.selectedClientId,
    Map<DiaryField, FieldEvidence> evidence = const {},
  }) : caseYearText = caseYear?.toString() ?? '',
       evidence = Map.of(evidence);

  String caseNumber;
  String caseType;
  int? caseYear;
  String caseYearText;
  String cnrNumber;
  String clientName;
  String courtName;
  DateTime? hearingDate;
  String taskTitle;
  DateTime? taskDeadline;
  String notes;
  String opponent, purpose, stage, feeReference;
  String get reviewedNotes => [
    if (notes.trim().isNotEmpty) notes.trim(),
    if (opponent.trim().isNotEmpty) 'Opposing party: ${opponent.trim()}',
    if (purpose.trim().isNotEmpty) 'Hearing purpose: ${purpose.trim()}',
    if (stage.trim().isNotEmpty) 'Case stage: ${stage.trim()}',
    if (feeReference.trim().isNotEmpty)
      'Fee reference (note only): ${feeReference.trim()}',
  ].join('\n');
  int? selectedClientId;
  final Map<DiaryField, FieldEvidence> evidence;
}

class DiaryCaseRecord {
  const DiaryCaseRecord({
    required this.id,
    required this.caseNumber,
    required this.clientName,
    required this.courtName,
    this.caseType,
    this.caseYear,
    this.cnrNumber,
    this.hearingDate,
    this.clientId,
  });

  final int id;
  final String caseNumber;
  final String clientName;
  final String courtName;
  final String? caseType;
  final int? caseYear;
  final String? cnrNumber;
  final String? hearingDate;
  final int? clientId;
}

class DiaryClientRecord {
  const DiaryClientRecord({required this.id, required this.name});

  final int id;
  final String name;
}

class ApprovedDiaryEntry {
  const ApprovedDiaryEntry({
    required this.draft,
    required this.sourceFingerprint,
    this.legacyFingerprint,
    this.reviewedDuplicateIds,
    this.reviewedCase,
    required this.entryIndex,
    this.existingCaseId,
    this.existingClientId,
    this.createClient = false,
    this.confirmNewCaseDespiteDuplicate = false,
  });

  final DiaryEntryDraft draft;
  final String sourceFingerprint;
  final String? legacyFingerprint;
  final Set<int>? reviewedDuplicateIds;
  final DiaryCaseRecord? reviewedCase;
  final int entryIndex;
  final int? existingCaseId;
  final int? existingClientId;
  final bool createClient;
  final bool confirmNewCaseDespiteDuplicate;
}

class DiaryImportResult {
  const DiaryImportResult({
    required this.caseIds,
    required this.createdClientIds,
    required this.createdTaskIds,
    required this.diaryEntryIds,
  });

  final List<int> caseIds;
  final List<int> createdClientIds;
  final List<int> createdTaskIds;
  final List<int> diaryEntryIds;
}
