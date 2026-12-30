import 'command_intent.dart';

/// One scored interpretation produced by a deterministic parser.
final class IntentCandidate {
  const IntentCandidate({
    required this.intent,
    required this.score,
    this.matchedRules = const <String>[],
  });

  final CommandIntent intent;
  final int score;

  /// Human-readable rule identifiers useful for debugging and auditing.
  final List<String> matchedRules;

  String get label => intent.kind;

  @override
  String toString() =>
      'IntentCandidate(${intent.kind}, score: $score, rules: $matchedRules)';
}

/// Why a command could not be classified.
enum UnsupportedReason {
  emptyInput,
  unsupportedCommand,
  forbiddenDestructiveAction,
  forbiddenFinancialTransaction,
  missingSearchTerm,
  missingTaskTitle,
  missingTimeWindow,
  invalidTypedCommand,
}

/// Why a command has more than one reasonable interpretation.
enum AmbiguityReason {
  ambiguousDate,
  multipleCaseNumbers,
  conflictingTimeWindows,
  conflictingIntentKinds,
  bareTaskNoun,
  nearTie,
}

/// Result of recognising one utterance.
sealed class RecognitionOutcome {
  RecognitionOutcome({required this.rawText, required this.normalizedText});

  final String rawText;
  final String normalizedText;
}

/// Exactly one intent was recognised.
final class RecognizedOutcome extends RecognitionOutcome {
  RecognizedOutcome({
    required super.rawText,
    required super.normalizedText,
    required this.intent,
    required this.score,
    List<String> matchedRules = const <String>[],
  }) : matchedRules = List<String>.unmodifiable(matchedRules);

  final CommandIntent intent;
  final int score;
  final List<String> matchedRules;

  bool get requiresConfirmation => intent.isMutation;

  @override
  String toString() =>
      'RecognizedOutcome(${intent.kind}, score: $score, '
      'requiresConfirmation: $requiresConfirmation)';
}

/// More than one interpretation is plausible; the caller must ask the user.
final class AmbiguousOutcome extends RecognitionOutcome {
  AmbiguousOutcome({
    required super.rawText,
    required super.normalizedText,
    required List<IntentCandidate> candidates,
    required this.reason,
    List<String> suggestions = const <String>[],
  }) : candidates = List<IntentCandidate>.unmodifiable(candidates),
       suggestions = List<String>.unmodifiable(suggestions);

  final List<IntentCandidate> candidates;
  final AmbiguityReason reason;
  final List<String> suggestions;

  @override
  String toString() =>
      'AmbiguousOutcome(reason: ${reason.name}, '
      'candidates: ${candidates.map((c) => c.label).toList()})';
}

/// The utterance is outside the supported command surface.
final class UnsupportedOutcome extends RecognitionOutcome {
  UnsupportedOutcome({
    required super.rawText,
    required super.normalizedText,
    required this.reason,
    List<String> suggestions = const <String>[],
    this.detail,
  }) : suggestions = List<String>.unmodifiable(suggestions);

  final UnsupportedReason reason;
  final List<String> suggestions;
  final String? detail;

  @override
  String toString() => 'UnsupportedOutcome(reason: ${reason.name})';
}
