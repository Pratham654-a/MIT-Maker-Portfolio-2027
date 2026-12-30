/// A case number located in normalised text.
final class CaseNumberMatch {
  const CaseNumberMatch({
    required this.value,
    required this.raw,
    required this.start,
    required this.end,
  });

  /// Canonical, human-facing case number, e.g. `RCS/123/2024`.
  final String value;

  /// Exact matched slice in the normalised text (used for title extraction).
  final String raw;

  final int start;
  final int end;

  @override
  String toString() => 'CaseNumberMatch()';
}

/// Extracts ordinary Indian case numbers such as `123/2024`, `RCS/123/2024`
/// or `१२३/२०२४` (after digit conversion).
///
/// This is deliberately conservative:
/// * a trailing `/` means the match is part of a date (`14/12/2026`) and is
///   rejected;
/// * a preceding digit, letter or slash invalidates the match;
/// * four-digit year parts must be between 1900 and 2100;
/// * only two- or four-digit year parts are accepted.
final class CaseNumberExtractor {
  const CaseNumberExtractor();

  static final RegExp _pattern = RegExp(
    r'(?:([a-z]{2,6})\s*/\s*)?(\d{1,6})\s*/\s*(\d{2,4})',
  );

  /// Returns a number only when the input contains exactly one match.
  CaseNumberMatch? extract(String normalizedText) {
    final matches = extractAll(normalizedText);
    return matches.singleOrNull;
  }

  /// Returns every non-overlapping valid case number.
  List<CaseNumberMatch> extractAll(String normalizedText) {
    if (normalizedText.isEmpty) {
      return const <CaseNumberMatch>[];
    }

    final results = <CaseNumberMatch>[];
    for (final match in _pattern.allMatches(normalizedText)) {
      final start = match.start;
      final end = match.end;

      if (!_boundaryBefore(normalizedText, start) ||
          !_boundaryAfter(normalizedText, end)) {
        continue;
      }

      final year = match.group(3)!;
      if (!_validYear(year)) {
        continue;
      }

      final prefix = match.group(1)?.toUpperCase();
      final number = match.group(2)!;
      final value = prefix == null ? '$number/$year' : '$prefix/$number/$year';

      results.add(
        CaseNumberMatch(
          value: value,
          raw: match.group(0)!,
          start: start,
          end: end,
        ),
      );
    }
    return results;
  }

  bool _validYear(String year) {
    if (year.length == 2) {
      return true;
    }
    if (year.length != 4) {
      return false;
    }
    final value = int.tryParse(year);
    return value != null && value >= 1900 && value <= 2100;
  }

  bool _boundaryBefore(String text, int index) {
    if (index == 0) {
      return true;
    }
    return !_isWordOrSlash(text.codeUnitAt(index - 1));
  }

  bool _boundaryAfter(String text, int index) {
    if (index >= text.length) {
      return true;
    }
    return !_isWordOrSlash(text.codeUnitAt(index));
  }

  bool _isWordOrSlash(int codeUnit) {
    final isDigit = codeUnit >= 0x30 && codeUnit <= 0x39;
    final isLower = codeUnit >= 0x61 && codeUnit <= 0x7A;
    final isUpper = codeUnit >= 0x41 && codeUnit <= 0x5A;
    final isSlash = codeUnit == 0x2F;
    return isDigit || isLower || isUpper || isSlash;
  }
}
