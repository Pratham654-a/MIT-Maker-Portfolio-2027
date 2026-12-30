class JudicialCaseRecord {
  final String externalCaseId;
  final String caseNumber;
  final String courtName;
  final String? cnrNumber;
  final String? caseStatus;
  final String? courtroom, hearingPurpose;
  final DateTime? nextHearingDate;
  final String sourceName;
  final DateTime fetchedAt;
  final DateTime? sourceUpdatedAt;

  JudicialCaseRecord({
    required this.externalCaseId,
    required this.caseNumber,
    required this.courtName,
    required this.sourceName,
    required this.fetchedAt,
    this.cnrNumber,
    this.caseStatus,
    this.courtroom,
    this.hearingPurpose,
    this.nextHearingDate,
    this.sourceUpdatedAt,
  }) {
    if (externalCaseId.trim().isEmpty) {
      throw ArgumentError('External case ID is required');
    }

    if (caseNumber.trim().isEmpty) {
      throw ArgumentError('Case number is required');
    }

    if (courtName.trim().isEmpty) {
      throw ArgumentError('Court name is required');
    }

    if (sourceName.trim().isEmpty) {
      throw ArgumentError('Source name is required');
    }

    final hearing = nextHearingDate;

    if (hearing != null && (hearing.year < 1900 || hearing.year > 9999)) {
      throw ArgumentError('Invalid hearing date');
    }
  }

  factory JudicialCaseRecord.fromJson(Map<String, dynamic> json) {
    return JudicialCaseRecord(
      externalCaseId: _requiredString(json, 'externalCaseId'),
      caseNumber: _requiredString(json, 'caseNumber'),
      courtName: _requiredString(json, 'courtName'),
      sourceName: _requiredString(json, 'sourceName'),
      fetchedAt: _parseTimestamp(
        _requiredString(json, 'fetchedAt'),
        'fetchedAt',
      ),
      cnrNumber: _optionalString(json, 'cnrNumber'),
      caseStatus: _optionalString(json, 'caseStatus'),
      courtroom: _optionalString(json, 'courtroom'),
      hearingPurpose: _optionalString(json, 'hearingPurpose'),
      nextHearingDate: _parseHearingDate(
        _optionalString(json, 'nextHearingDate'),
      ),
      sourceUpdatedAt: _parseOptionalTimestamp(
        _optionalString(json, 'sourceUpdatedAt'),
        'sourceUpdatedAt',
      ),
    );
  }

  static String _requiredString(Map<String, dynamic> json, String key) {
    final value = json[key];

    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Invalid required field: $key');
    }

    return value;
  }

  static String? _optionalString(Map<String, dynamic> json, String key) {
    final value = json[key];

    if (value == null) return null;

    if (value is! String) {
      throw FormatException('Invalid optional field: $key');
    }

    return value;
  }

  static DateTime _parseTimestamp(String value, String field) {
    final parsed = DateTime.tryParse(value);

    if (parsed == null || !parsed.isUtc || parsed.toIso8601String() != value) {
      throw FormatException('Invalid UTC timestamp: $field');
    }

    return parsed;
  }

  static DateTime? _parseOptionalTimestamp(String? value, String field) {
    if (value == null) return null;

    return _parseTimestamp(value, field);
  }

  static DateTime? _parseHearingDate(String? value) {
    if (value == null) return null;

    final match = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(value);

    if (match == null) {
      throw const FormatException('Invalid hearing date format');
    }

    final day = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final year = int.parse(match.group(3)!);

    if (year < 1900 || year > 9999) {
      throw const FormatException('Invalid hearing year');
    }

    final date = DateTime(year, month, day);

    if (date.year != year || date.month != month || date.day != day) {
      throw const FormatException('Invalid calendar hearing date');
    }

    return date;
  }

  String? get formattedHearingDate {
    final date = nextHearingDate;

    if (date == null) return null;

    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');

    return '$day/$month/${date.year}';
  }

  Map<String, dynamic> toJson() {
    return {
      'externalCaseId': externalCaseId,
      'caseNumber': caseNumber,
      'courtName': courtName,
      'cnrNumber': cnrNumber,
      'caseStatus': caseStatus,
      if (courtroom != null) 'courtroom': courtroom,
      if (hearingPurpose != null) 'hearingPurpose': hearingPurpose,
      'nextHearingDate': formattedHearingDate,
      'sourceName': sourceName,
      'fetchedAt': fetchedAt.toUtc().toIso8601String(),
      'sourceUpdatedAt': sourceUpdatedAt?.toUtc().toIso8601String(),
    };
  }
}
