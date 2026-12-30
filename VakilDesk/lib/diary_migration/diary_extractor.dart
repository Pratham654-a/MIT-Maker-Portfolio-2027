import 'diary_models.dart';

class DiaryExtractor {
  const DiaryExtractor();

  static const _digits = <String, String>{
    '०': '0',
    '१': '1',
    '२': '2',
    '३': '3',
    '४': '4',
    '५': '5',
    '६': '6',
    '७': '7',
    '८': '8',
    '९': '9',
  };

  static String normalizeDigits(String text) {
    var normalized = text;
    for (final entry in _digits.entries) {
      normalized = normalized.replaceAll(entry.key, entry.value);
    }
    return normalized;
  }

  DiaryEntryDraft extract(String text) {
    final normalized = normalizeDigits(text);
    final evidence = <DiaryField, FieldEvidence>{};

    final caseMatch = _singleMatch(
      normalized,
      RegExp(
        r'(?:\bcase\b(?![ \t]*(?:type|year|stage)\b)[ \t]*(?:number|no\.?)?[ \t]*[:#-]?[ \t]*|(?:मामला|केस|मुकदमा)[ \t]*(?:क्रमांक|नंबर|क्र\.?|संख्या)[ \t]*[:#-]?[ \t]*|प्रकरण[ \t]*(?:क्रमांक|क्र\.?)[ \t]*[:#-]?[ \t]*|दावा[ \t]*क्रमांक[ \t]*[:#-]?[ \t]*)([^\r\n,;]+)',
        caseSensitive: false,
      ),
      evidence,
      DiaryField.caseNumber,
    );
    var caseNumber = caseMatch ?? '';
    if (caseNumber.isNotEmpty &&
        (!RegExp(r'\d').hasMatch(caseNumber) ||
            RegExp(r'[/.-]$').hasMatch(caseNumber.trim()))) {
      evidence[DiaryField.caseNumber] = FieldEvidence(
        ExtractionCertainty.ambiguous,
        source: caseNumber,
      );
      caseNumber = '';
    }
    if (caseNumber.isEmpty &&
        evidence[DiaryField.caseNumber]?.certainty !=
            ExtractionCertainty.ambiguous) {
      final unlabelledCases = RegExp(
        r'\b(W\.?P\.?|C\.?S\.?|C\.?R\.?L\.?(?:A|M)?|CIV|CS|OS|FA|RSA|SA|RCS|MACP|HMA|ARB|COM|CC|SLP)[ \t]*(?:NO\.?|NUMBER)?[ \t]*([0-9]{1,8})[ \t]*[/.-][ \t]*([0-9]{4})\b',
        caseSensitive: false,
      ).allMatches(normalized).toList();
      if (unlabelledCases.length == 1) {
        final match = unlabelledCases.single;
        caseNumber = '${match.group(1)} ${match.group(2)}/${match.group(3)}';
        evidence[DiaryField.caseNumber] = FieldEvidence(
          ExtractionCertainty.reviewRequired,
          source: match.group(0),
        );
      } else if (unlabelledCases.length > 1) {
        evidence[DiaryField.caseNumber] = const FieldEvidence(
          ExtractionCertainty.ambiguous,
          source: 'More than one unlabelled case identifier was found.',
        );
      }
    }
    var caseType = '';
    int? caseYear;
    final structuredCase = RegExp(
      r'^[ \t]*([A-Z][A-Z .-]{0,12}?)[ \t]*(?:NO\.?[ \t]*)?([0-9]{1,8})[ \t]*[/.-][ \t]*([0-9]{4})[ \t]*$',
      caseSensitive: false,
    ).firstMatch(caseNumber);
    if (structuredCase != null) {
      caseType = structuredCase
          .group(1)!
          .trim()
          .replaceAll(RegExp(r'[ \t]+'), ' ');
      caseNumber = structuredCase.group(2)!;
      caseYear = int.tryParse(structuredCase.group(3)!);
      evidence[DiaryField.caseType] = FieldEvidence(
        ExtractionCertainty.supported,
        source: structuredCase.group(0)!.trim(),
      );
      evidence[DiaryField.caseYear] = FieldEvidence(
        ExtractionCertainty.supported,
        source: structuredCase.group(3),
      );
    } else {
      final numberYear = RegExp(r'^([0-9]{1,8})[/.-]([0-9]{4})$')
          .firstMatch(caseNumber);
      if (numberYear != null) {
        caseNumber = numberYear.group(1)!;
        caseYear = int.tryParse(numberYear.group(2)!);
        evidence[DiaryField.caseYear] = FieldEvidence(
          ExtractionCertainty.supported,
          source: numberYear.group(2),
        );
      } else {
        evidence[DiaryField.caseYear] = const FieldEvidence(
          ExtractionCertainty.missing,
        );
      }
      evidence[DiaryField.caseType] = const FieldEvidence(
        ExtractionCertainty.missing,
      );
    }
    final caseTypePattern = RegExp(
      r'(?:case[ \t]*type|type[ \t]*of[ \t]*case|प्रकरणाचा[ \t]*प्रकार|प्रकरण[ \t]*प्रकार)[ \t]*[:：-][ \t]*([^\r\n,;]+)',
      caseSensitive: false,
    );
    final explicitCaseType = caseTypePattern.hasMatch(normalized)
        ? _singleMatch(
            normalized,
            caseTypePattern,
            evidence,
            DiaryField.caseType,
          )
        : null;
    if (caseTypePattern.hasMatch(normalized)) {
      if (caseType.isNotEmpty &&
          explicitCaseType?.toUpperCase() != caseType.toUpperCase()) {
        caseType = '';
        evidence[DiaryField.caseType] = const FieldEvidence(
          ExtractionCertainty.ambiguous,
        );
      } else {
        caseType = explicitCaseType?.trim() ?? '';
      }
    }
    final yearPattern = RegExp(
      r'(?:case[ \t]*year|year|वर्ष|साल)[ \t]*[:：-][ \t]*([0-9]{4})',
      caseSensitive: false,
    );
    final explicitYear = yearPattern.hasMatch(normalized)
        ? _singleMatch(normalized, yearPattern, evidence, DiaryField.caseYear)
        : null;
    if (explicitYear != null) {
      final parsedYear = int.tryParse(explicitYear);
      if (caseYear != null && caseYear != parsedYear) {
        caseYear = null;
        evidence[DiaryField.caseYear] = const FieldEvidence(
          ExtractionCertainty.ambiguous,
        );
      } else if (parsedYear != null &&
          parsedYear >= 1000 &&
          parsedYear <= 9999) {
        caseYear = parsedYear;
      } else {
        caseYear = null;
        evidence[DiaryField.caseYear] = FieldEvidence(
          ExtractionCertainty.reviewRequired,
          source: explicitYear,
        );
      }
    } else if (yearPattern.hasMatch(normalized)) {
      caseYear = null;
    }

    final cnrRaw = _singleMatch(
      normalized,
      RegExp(
        r'\bCNR(?:[ \t]*(?:NO\.?|NUMBER))?[ \t]*[:#-]?[ \t]*([A-Z0-9-]{12,24})',
        caseSensitive: false,
      ),
      evidence,
      DiaryField.cnrNumber,
    );
    final cnrNumber = cnrRaw == null
        ? ''
        : cnrRaw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (cnrRaw != null && cnrNumber.length != 16) {
      evidence[DiaryField.cnrNumber] = FieldEvidence(
        ExtractionCertainty.reviewRequired,
        source: cnrRaw,
      );
    }

    final clientName =
        _singleMatch(
          normalized,
          RegExp(
            r'(?:\bclient(?:[ \t]+name)?\b|\bpetitioner\b|\bplaintiff\b|अर्जदार|मुवक्किल|अशील|पक्षकार|(?<![\u0900-\u097F])वादी)[ \t]*[:：-][ \t]*([^\r\n,;]+)',
            caseSensitive: false,
          ),
          evidence,
          DiaryField.clientName,
        ) ??
        '';
    final courtName =
        _singleMatch(
          normalized,
          RegExp(
            r'(?:\bcourt\b|\bcourt name\b|न्यायालय|अदालत)[ \t]*[:：-][ \t]*([^\r\n;]+)',
            caseSensitive: false,
          ),
          evidence,
          DiaryField.courtName,
        ) ??
        '';

    final hearingDate = _dateField(
      normalized,
      RegExp(
        r'(?:next[ \t]+(?:hearing[ \t]+)?date|अगली तारीख|पुढील तारीख|hearing(?![ \t]+purpose)(?:[ \t]+date)?|date[ \t]+of[ \t]+hearing|पेशी[ \t]*तारीख|सुनवाई[ \t]*की[ \t]*तारीख|सुनावणी(?:ची)?[ \t]*तारीख)[ \t]*[:：-]?[ \t]*([^\r\n]+)',
        caseSensitive: false,
      ),
      evidence,
      DiaryField.hearingDate,
    );
    final taskTitle =
        _singleMatch(
          normalized,
          RegExp(
            r'(?:\btask\b|\baction\b|कार्य|काम)[ \t]*[:：-][ \t]*([^\r\n]+)',
            caseSensitive: false,
          ),
          evidence,
          DiaryField.taskTitle,
        ) ??
        '';
    final taskDeadline = _dateField(
      normalized,
      RegExp(
        r'(?:deadline|due[ \t]*date|complete[ \t]*by|अंतिम[ \t]*तारीख|मुदत|कार्य[ \t]*तारीख)[ \t]*[:：-]?[ \t]*([^\r\n]+)',
        caseSensitive: false,
      ),
      evidence,
      DiaryField.taskDeadline,
    );
    final notes =
        _singleMatch(
          normalized,
          RegExp(
            r'(?:\bnotes?\b|टिप्पणी|नोंद|नोट्स?)[ \t]*[:：-][ \t]*([^\r\n]+)',
            caseSensitive: false,
          ),
          evidence,
          DiaryField.notes,
        ) ??
        '';

    String labelled(DiaryField field, String labels) =>
        _singleMatch(
          normalized,
          RegExp(
            '(?:$labels)'
            r'[ \t]*[:：-][ \t]*([^\r\n;]+)',
            caseSensitive: false,
          ),
          evidence,
          field,
        ) ??
        '';

    return DiaryEntryDraft(
      opponent: labelled(
        DiaryField.opponent,
        r'\b(?:opponent|opposing party|respondent|defendant)\b|प्रतिवादी|विरोधी पक्ष',
      ),
      purpose: labelled(
        DiaryField.purpose,
        r'\b(?:hearing purpose|purpose)\b|सुनावणीचे कारण|उद्देश|उद्देश्य',
      ),
      stage: labelled(DiaryField.stage, r'\b(?:case stage|stage)\b|टप्पा|चरण'),
      feeReference: labelled(
        DiaryField.feeReference,
        r'\bfees?(?: reference)?\b|फीस|शुल्क',
      ),
      caseNumber: caseNumber.trim(),
      caseType: caseType,
      caseYear: caseYear,
      cnrNumber: cnrNumber,
      clientName: clientName.trim(),
      courtName: courtName.trim(),
      hearingDate: hearingDate,
      taskTitle: taskTitle.trim(),
      taskDeadline: taskDeadline,
      notes: notes.trim(),
      evidence: evidence,
    );
  }

  String? _singleMatch(
    String text,
    RegExp pattern,
    Map<DiaryField, FieldEvidence> evidence,
    DiaryField field,
  ) {
    final matches = pattern.allMatches(text).toList();
    if (matches.isEmpty) {
      evidence[field] = const FieldEvidence(ExtractionCertainty.missing);
      return null;
    }
    if (matches.length > 1) {
      evidence[field] = const FieldEvidence(
        ExtractionCertainty.ambiguous,
        source: 'More than one labeled value was found.',
      );
      return null;
    }
    final value = matches.single.group(1)?.trim();
    if (value == null || value.isEmpty) {
      evidence[field] = const FieldEvidence(ExtractionCertainty.missing);
      return null;
    }
    evidence[field] = FieldEvidence(
      ExtractionCertainty.reviewRequired,
      source: value,
    );
    return value;
  }

  DateTime? _dateField(
    String text,
    RegExp labelPattern,
    Map<DiaryField, FieldEvidence> evidence,
    DiaryField field,
  ) {
    final matches = labelPattern.allMatches(text).toList();
    if (matches.isEmpty) {
      evidence[field] = const FieldEvidence(ExtractionCertainty.missing);
      return null;
    }
    if (matches.length > 1) {
      evidence[field] = const FieldEvidence(
        ExtractionCertainty.ambiguous,
        source: 'More than one labeled date was found.',
      );
      return null;
    }

    final dateText = RegExp(
      r'(?<!\d)(?:\d{1,2}[./-]\d{1,2}[./-]\d{4}|\d{4}-\d{2}-\d{2})(?!\d)',
    ).allMatches(matches.single.group(1) ?? '').toList();
    if (dateText.length != 1) {
      evidence[field] = FieldEvidence(
        dateText.length > 1
            ? ExtractionCertainty.ambiguous
            : ExtractionCertainty.reviewRequired,
        source: matches.single.group(1)?.trim(),
      );
      return null;
    }

    final rawDate = dateText.single.group(0)!;
    final date = _parseStrictDate(rawDate);
    evidence[field] = FieldEvidence(
      date == null
          ? ExtractionCertainty.reviewRequired
          : ExtractionCertainty.supported,
      source: rawDate,
    );
    return date;
  }

  DateTime? _parseStrictDate(String raw) {
    final parts = raw.split(RegExp(r'[-./]'));
    if (parts.length != 3) return null;

    final yearFirst = parts.first.length == 4;
    final year = int.tryParse(yearFirst ? parts[0] : parts[2]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(yearFirst ? parts[2] : parts[0]);
    if (year == null || month == null || day == null) return null;
    if (year < 1900 || year > 2100 || month < 1 || month > 12) return null;

    final date = DateTime.utc(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return DateTime(year, month, day);
  }
}
