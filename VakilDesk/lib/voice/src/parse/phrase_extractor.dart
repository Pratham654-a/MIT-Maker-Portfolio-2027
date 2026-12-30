import '../text/lexicon.dart';
import '../text/text_normalizer.dart';
import 'parse_context.dart';

/// Extracts task titles and search phrases by removing only known command
/// words. The extractor never invents words and preserves source order.
final class PhraseExtractor {
  const PhraseExtractor();

  static const Set<String> _auxiliaryWords = <String>{
    'करा',
    'कर',
    'करून',
    'करें',
    'करो',
    'करिये',
    'द्या',
    'दे',
    'देणे',
    'दो',
    'do',
  };

  /// Returns a task title, or an empty string when only command words remain.
  String taskTitle(ParseContext context) {
    final tokens = context.tokens;
    final controls = <int>{};
    final number = context.caseNumber;
    if (number != null) {
      final first = const TextNormalizer()
          .tokenize(context.normalizedText.substring(0, number.start))
          .length;
      final after = first + number.raw.split(' ').length;
      controls.addAll([for (var i = first; i < after; i++) i]);
      if (first > 0 && Lexicon.isCaseCueToken(tokens[first - 1])) {
        controls.add(first - 1);
      }
      if (after < tokens.length && tokens[after] == 'साठी') controls.add(after);
      if (first > 1 &&
          tokens[first - 2] == 'for' &&
          controls.contains(first - 1)) {
        controls.add(first - 2);
      }
    }

    // Consume one command frame, preserving repeated command words in the title.
    final noun = tokens.indexWhere(Lexicon.isTaskNoun);
    final verb = tokens.indexWhere(Lexicon.isCreateCueToken);
    controls.addAll([noun, verb]);
    if (noun >= 0 && noun + 1 < tokens.length && tokens[noun + 1] == 'to') {
      controls.add(noun + 1);
    }
    if (verb + 1 < tokens.length &&
        _auxiliaryWords.contains(tokens[verb + 1])) {
      controls.add(verb + 1);
    }
    if (noun == verb + 2 &&
        const {'a', 'the', 'एक'}.contains(tokens[verb + 1])) {
      controls.add(verb + 1);
    }
    if (tokens.first == 'please' || tokens.first == 'कृपया') controls.add(0);
    for (var i = 0; i < tokens.length; i++) {
      if (Lexicon.isTimeWindowToken(tokens[i])) {
        controls.add(i);
        if (i > 0 &&
            const {'due', 'this', 'for', 'या', 'इस'}.contains(tokens[i - 1])) {
          controls.add(i - 1);
        }
      }
    }
    final parts = <String>[];
    var start = 0;
    for (var i = 0; i <= tokens.length; i++) {
      if (i == tokens.length || controls.contains(i)) {
        if (i > start) parts.add(context.sourcePhrase(start, i));
        start = i + 1;
      }
    }
    final title = parts.join(' ');
    return _hasLetter(title) ? title : '';
  }

  /// Returns a case-search phrase. Internal words such as "of" are preserved;
  /// only control words and edge fillers are removed.
  String searchQuery(ParseContext context) {
    final text = _textWithoutCaseNumber(context);
    final tokens = const TextNormalizer().tokenize(text);
    final kept = <String>[];
    for (final token in tokens) {
      if (_isSearchControlWord(token)) {
        continue;
      }
      kept.add(token);
    }

    while (kept.isNotEmpty && Lexicon.isFiller(kept.first)) {
      kept.removeAt(0);
    }
    while (kept.isNotEmpty && Lexicon.isFiller(kept.last)) {
      kept.removeLast();
    }
    return _joinMeaningful(kept);
  }

  String _textWithoutCaseNumber(ParseContext context) {
    final match = context.caseNumber;
    if (match == null) {
      return context.normalizedText;
    }
    return context.normalizedText.replaceFirst(match.raw, ' ');
  }

  bool _isSearchControlWord(String token) {
    if (token == '/') {
      return true;
    }
    return Lexicon.isSearchToken(token) ||
        Lexicon.isCaseCueToken(token) ||
        Lexicon.isTimeWindowToken(token) ||
        Lexicon.isPendingCueToken(token) ||
        _auxiliaryWords.contains(token);
  }

  String _joinMeaningful(List<String> tokens) {
    final cleaned = tokens
        .where((token) => token.isNotEmpty && token != '/')
        .toList(growable: false);
    final text = cleaned.join(' ').trim();
    if (text.isEmpty || !_hasLetter(text)) {
      return '';
    }
    return text;
  }

  bool _hasLetter(String text) =>
      RegExp(r'[A-Za-z\u0900-\u097F]').hasMatch(text);
}
