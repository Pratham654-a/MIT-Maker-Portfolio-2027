/// Script-aware, deterministic normalisation for Marathi, Hindi and English.
///
/// The normaliser intentionally uses no natural-language model. It performs
/// deterministic transformations for matching: digit conversion, punctuation
/// flattening, common nukta folding, whitespace collapse and lower-casing.
final class TextNormalizer {
  const TextNormalizer();

  static const Map<int, String> _digitMap = <int, String>{
    // Devanagari ०..९
    0x0966: '0',
    0x0967: '1',
    0x0968: '2',
    0x0969: '3',
    0x096A: '4',
    0x096B: '5',
    0x096C: '6',
    0x096D: '7',
    0x096E: '8',
    0x096F: '9',
    // Arabic-Indic ٠..٩
    0x0660: '0',
    0x0661: '1',
    0x0662: '2',
    0x0663: '3',
    0x0664: '4',
    0x0665: '5',
    0x0666: '6',
    0x0667: '7',
    0x0668: '8',
    0x0669: '9',
    // Extended Arabic-Indic ۰..۹
    0x06F0: '0',
    0x06F1: '1',
    0x06F2: '2',
    0x06F3: '3',
    0x06F4: '4',
    0x06F5: '5',
    0x06F6: '6',
    0x06F7: '7',
    0x06F8: '8',
    0x06F9: '9',
  };

  static const Map<String, String> _nuktaFolds = <String, String>{
    '\u0958': '\u0915', // क़ -> क
    '\u0959': '\u0916', // ख़ -> ख
    '\u095A': '\u0917', // ग़ -> ग
    '\u095B': '\u091C', // ज़ -> ज
    '\u095C': '\u0921', // ड़ -> ड
    '\u095D': '\u0922', // ढ़ -> ढ
    '\u095E': '\u092B', // फ़ -> फ
    '\u095F': '\u092F', // य़ -> य
  };

  /// Converts Devanagari (and, defensively, Arabic-Indic) digits to ASCII.
  String convertDigits(String input) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      buffer.write(_digitMap[rune] ?? String.fromCharCode(rune));
    }
    return buffer.toString();
  }

  /// Kept as an explicit, testable alias for the documented phase-A feature.
  String convertDevanagariDigits(String input) => convertDigits(input);

  /// Normalises one raw utterance into the canonical token stream input.
  String normalize(String input) {
    if (input.isEmpty) {
      return '';
    }

    var text = input;

    // Invisible formatting characters add no linguistic meaning.
    text = text.replaceAll(RegExp('[\u200B-\u200D\uFEFF\u00AD]'), '');
    text = text.replaceAll('\u00A0', ' ');

    text = convertDigits(text);

    // Keep hyphenated identifiers such as SYN-17/2024 scoped to their type.
    text = text.replaceAllMapped(
      RegExp(r'\b([a-zA-Z]{2,6})-(?=\d+\s*/)'),
      (match) => '${match[1]}/',
    );
    // Fold dotted case types before punctuation removal loses the prefix.
    text = text.replaceAllMapped(
      RegExp(r'\b((?:[a-zA-Z]\.\s*)+[a-zA-Z]\.?)\s*/?\s*(?=\d+\s*/)'),
      (match) => "${match[1]!.replaceAll(RegExp(r'[.\s]'), '')}/",
    );

    // Fold pre-composed nukta characters and remove the combining nukta.
    for (final entry in _nuktaFolds.entries) {
      text = text.replaceAll(entry.key, entry.value);
    }
    text = text.replaceAll('\u093C', '');
    text = text.replaceAll('\u0931', '\u0930'); // ऱ -> र
    text = text.replaceAll('\u0934', '\u0933'); // ऴ -> ळ
    text = text.replaceAll('\u0929', '\u0928'); // ऩ -> न

    // Apostrophes join words: today's -> todays, client's -> clients.
    text = text.replaceAll(RegExp("['\u2018\u2019]"), '');

    // Keep '/' because it is meaningful in case numbers and typed commands.
    text = text.replaceAll(
      RegExp(
        '[.,;:!?"\u201C\u201D()\\[\\]{}<>|@#\$%^&*_+=~`\\\\\\-'
        '\u2013\u2014\u0964\u0965]',
      ),
      ' ',
    );

    text = text.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
    return text;
  }

  /// Splits already-normalised text into whitespace tokens.
  List<String> tokenize(String normalizedText) {
    if (normalizedText.trim().isEmpty) {
      return const <String>[];
    }
    return normalizedText
        .trim()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList(growable: false);
  }
}
