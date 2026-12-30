import '../text/text_normalizer.dart';
import 'case_number_extractor.dart';

/// Shared, immutable input for every parser.
final class ParseContext {
  ParseContext({
    required this.rawText,
    required this.normalizedText,
    required this.tokens,
    this.caseNumber,
    this.typed = false,
  });

  final String rawText;
  final String normalizedText;
  final List<String> tokens;
  final CaseNumberMatch? caseNumber;

  /// True when the utterance came through the typed-command channel.
  final bool typed;

  /// Keep original spelling, punctuation and case where a source span aligns.
  String sourcePhrase(int start, int end) {
    if (start >= end) return '';
    const normalizer = TextNormalizer();
    final target = tokens.sublist(start, end).join(' ');
    final words = RegExp(r'\S+').allMatches(rawText).toList();
    // Find the matching slice even if a dotted prefix folded into one token.
    var first = 0;
    var last = words.length;
    if (start > 0) {
      final prefix = tokens.take(start).join(' ');
      for (final word in words) {
        if (normalizer.normalize(rawText.substring(0, word.end)) == prefix) {
          first = words.indexOf(word) + 1;
          break;
        }
      }
    }
    if (end < tokens.length) {
      final suffix = tokens.skip(end).join(' ');
      for (final word in words.reversed) {
        if (normalizer.normalize(rawText.substring(word.start)) == suffix) {
          last = words.indexOf(word);
          break;
        }
      }
    }
    if (first >= last) return target;
    final source = rawText.substring(words[first].start, words[last - 1].end);
    return normalizer.normalize(source) == target ? source : target;
  }
}
