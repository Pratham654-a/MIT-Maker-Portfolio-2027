import '../model/command_intent.dart';
import '../model/recognition.dart';
import '../text/command_suggestions.dart';
import '../text/lexicon.dart';
import '../text/text_normalizer.dart';
import 'case_number_extractor.dart';
import 'intent_parsers.dart';
import 'parse_context.dart';
import 'typed_command_parser.dart';

/// Entry point for deterministic multilingual command recognition.
///
/// Pipeline:
/// 1. normalise (digits, punctuation, nukta, whitespace, case);
/// 2. reject unsafe or unclear commands;
/// 3. route `/...` utterances through the strict typed fallback;
/// 4. collect scored candidates from every parser;
/// 5. resolve to recognized, ambiguous or unsupported.
///
/// The recognizer is pure: it performs no I/O and executes no action.
final class CommandRecognizer {
  const CommandRecognizer({
    this.normalizer = const TextNormalizer(),
    this.typedParser = const TypedCommandParser(),
    this.caseNumberExtractor = const CaseNumberExtractor(),
    this.safetyGuard = const SafetyGuard(),
    this.hearingParser = const HearingQueryParser(),
    this.pendingTasksParser = const PendingTasksParser(),
    this.createTaskParser = const CreateTaskParser(),
    this.paymentParser = const PaymentSummaryParser(),
    this.lookupParser = const CaseLookupParser(),
    this.searchParser = const CaseSearchParser(),
  });

  final TextNormalizer normalizer;
  final TypedCommandParser typedParser;
  final CaseNumberExtractor caseNumberExtractor;
  final SafetyGuard safetyGuard;
  final HearingQueryParser hearingParser;
  final PendingTasksParser pendingTasksParser;
  final CreateTaskParser createTaskParser;
  final PaymentSummaryParser paymentParser;
  final CaseLookupParser lookupParser;
  final CaseSearchParser searchParser;

  static const Set<String> _conflictingPairs = <String>{
    'case_search|create_task',
    'case_search|payment_summary',
    'case_lookup|payment_summary',
    'case_lookup|pending_tasks',
    'create_task|pending_tasks',
    'create_task|payment_summary',
    'create_task|hearing_query',
    'case_search|hearing_query',
    'hearing_query|payment_summary',
    'hearing_query|pending_tasks',
    'payment_summary|pending_tasks',
  };

  RecognitionOutcome recognize(String rawText) {
    if (rawText.length > 1024) {
      return UnsupportedOutcome(
        rawText: rawText,
        normalizedText: '',
        reason: UnsupportedReason.unsupportedCommand,
      );
    }
    final normalized = normalizer
        .normalize(rawText)
        .replaceAllMapped(
          RegExp(r'(?<!\S)(case|केस|प्रकरण|मामला) (\d{1,6}) of (\d{4})\b'),
          (m) => '${m[1]} ${m[2]}/${m[3]}',
        );
    if (normalized.isEmpty) {
      return UnsupportedOutcome(
        rawText: rawText,
        normalizedText: normalized,
        reason: UnsupportedReason.emptyInput,
        suggestions: CommandSuggestions.fallback,
      );
    }

    final tokens = normalizer.tokenize(normalized);
    final matches = caseNumberExtractor.extractAll(normalized);
    final typedInput = normalized.startsWith('/');
    final safety = safetyGuard.check(tokens);
    if (safety != null) {
      return UnsupportedOutcome(
        rawText: rawText,
        normalizedText: normalized,
        reason: safety.reason,
        detail: safety.detail,
        suggestions: CommandSuggestions.fallback,
      );
    }

    if (matches.length > 1 || tokens.contains('कल')) {
      return AmbiguousOutcome(
        rawText: rawText,
        normalizedText: normalized,
        candidates: const [],
        reason: matches.length > 1
            ? AmbiguityReason.multipleCaseNumbers
            : AmbiguityReason.ambiguousDate,
        suggestions: _suggestionsFor(tokens),
      );
    }

    // Never downgrade an invalid scope to a global query or unlinked task.
    final remainder = matches.isEmpty
        ? normalized
        : normalized.replaceRange(matches.single.start, matches.single.end, '');
    final unscopedShortDate =
        matches.isNotEmpty &&
        RegExp(r'^\d{1,2}/\d{2}$').hasMatch(matches.single.value) &&
        !Lexicon.hasCaseCue(tokens) &&
        tokens.first != '/case';
    final conflictingFilters =
        Lexicon.equalsAny(tokens, const {'overdue', 'विलंबित', 'मुदतबाह्य'}) &&
        Lexicon.detectTimeWindows(tokens).isNotEmpty;
    final invalidScope =
        !typedInput &&
        (RegExp(r'(?:^| )(?:case|केस|प्रकरण|मामला) (?:no |number )?\d')
                .hasMatch(remainder) ||
            (matches.isEmpty &&
                Lexicon.hasCaseCue(tokens) &&
                Lexicon.hasHearingCue(tokens)));
    // Do not silently return all pending tasks for a narrower date request.
    final unsupportedTaskPeriod =
        !typedInput &&
        !Lexicon.hasCreateCue(tokens) &&
        !Lexicon.hasHearingCue(tokens) &&
        Lexicon.hasTaskQueryCue(tokens) &&
        (Lexicon.hasTaskNoun(tokens) ||
            Lexicon.equalsAny(tokens, const {'deadline', 'deadlines'})) &&
        Lexicon.detectTimeWindows(tokens)
            .any((period) => period.code != 'upcoming');
    if (unsupportedTaskPeriod ||
        conflictingFilters ||
        invalidScope ||
        remainder.substring(typedInput ? 1 : 0).contains('/') ||
        unscopedShortDate ||
        Lexicon.equalsAny(tokens, const {
          'काल',
          'कालची',
          'कालच्या',
          'कलच',
          'परसों',
          'परवा',
          'yesterday',
          'weekend',
          'अगले',
          'पिछले',
          'पुढील',
          'पुढच्या',
          'मागील',
        }) ||
        Lexicon.containsAnyPhrase(tokens, const [
          ['next', 'week'],
          ['last', 'week'],
        ])) {
      return UnsupportedOutcome(
        rawText: rawText,
        normalizedText: normalized,
        reason: typedInput
            ? UnsupportedReason.invalidTypedCommand
            : UnsupportedReason.unsupportedCommand,
        suggestions: CommandSuggestions.fallback,
      );
    }
    final context = ParseContext(
      rawText: rawText,
      normalizedText: normalized,
      tokens: tokens,
      caseNumber: matches.singleOrNull,
    );

    if (normalized.startsWith('/')) {
      final typed = typedParser.parse(context);
      if (typed != null) {
        return typed;
      }
    }

    final candidates = _collectCandidates(context);

    if (candidates.isEmpty) {
      return _handleNoCandidates(context);
    }

    final deduped = _dedupe(candidates);
    final sorted = _sort(deduped);

    final windowConflict = _timeWindowConflict(sorted);
    if (windowConflict != null) {
      return AmbiguousOutcome(
        rawText: rawText,
        normalizedText: normalized,
        candidates: sorted,
        reason: AmbiguityReason.conflictingTimeWindows,
        suggestions: _suggestionsFor(tokens),
      );
    }

    if (_hasIntentConflict(sorted)) {
      return AmbiguousOutcome(
        rawText: rawText,
        normalizedText: normalized,
        candidates: sorted,
        reason: AmbiguityReason.conflictingIntentKinds,
        suggestions: _suggestionsFor(tokens),
      );
    }

    if (sorted.length > 1 &&
        sorted[0].score == sorted[1].score &&
        sorted[0].intent != sorted[1].intent) {
      return AmbiguousOutcome(
        rawText: rawText,
        normalizedText: normalized,
        candidates: sorted,
        reason: AmbiguityReason.nearTie,
        suggestions: _suggestionsFor(tokens),
      );
    }

    final top = sorted.first;
    final intent = top.intent;

    if (intent is CreateTaskIntent && intent.title.trim().isEmpty) {
      return UnsupportedOutcome(
        rawText: rawText,
        normalizedText: normalized,
        reason: UnsupportedReason.missingTaskTitle,
        detail: 'A task proposal needs a non-empty title.',
        suggestions: const <String>[
          CommandSuggestions.createTask,
          CommandSuggestions.pendingTasks,
        ],
      );
    }

    if (intent is CaseSearchIntent && intent.query.trim().isEmpty) {
      return UnsupportedOutcome(
        rawText: rawText,
        normalizedText: normalized,
        reason: UnsupportedReason.missingSearchTerm,
        detail: 'Provide a name or keyword after the case search command.',
        suggestions: const <String>[
          CommandSuggestions.caseSearch,
          CommandSuggestions.caseLookup,
        ],
      );
    }

    return RecognizedOutcome(
      rawText: rawText,
      normalizedText: normalized,
      intent: intent,
      score: top.score,
      matchedRules: top.matchedRules,
    );
  }

  List<IntentCandidate> _collectCandidates(ParseContext context) {
    final candidates = <IntentCandidate>[
      ...hearingParser.parse(context),
      ...pendingTasksParser.parse(context),
      ...createTaskParser.parse(context),
      ...paymentParser.parse(context),
      ...lookupParser.parse(context),
      ...searchParser.parse(context),
    ];
    return candidates;
  }

  List<IntentCandidate> _dedupe(List<IntentCandidate> candidates) {
    final best = <CommandIntent, IntentCandidate>{};
    for (final candidate in candidates) {
      final existing = best[candidate.intent];
      if (existing == null || candidate.score > existing.score) {
        best[candidate.intent] = candidate;
      }
    }
    return best.values.toList(growable: false);
  }

  List<IntentCandidate> _sort(List<IntentCandidate> candidates) {
    final sorted = List<IntentCandidate>.of(candidates);
    sorted.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) {
        return byScore;
      }
      return a.label.compareTo(b.label);
    });
    return sorted;
  }

  AmbiguityReason? _timeWindowConflict(List<IntentCandidate> candidates) {
    final hearingPeriods = <Object>{};
    final taskWindows = <Object>{};
    for (final candidate in candidates) {
      final intent = candidate.intent;
      if (intent is HearingQueryIntent) {
        hearingPeriods.add(intent.period);
      } else if (intent is CreateTaskIntent && intent.due != null) {
        taskWindows.add(intent.due!);
      }
    }
    if (hearingPeriods.length > 1 || taskWindows.length > 1) {
      return AmbiguityReason.conflictingTimeWindows;
    }
    return null;
  }

  bool _hasIntentConflict(List<IntentCandidate> candidates) {
    final labels = candidates.map((candidate) => candidate.label).toSet();
    for (final first in labels) {
      for (final second in labels) {
        if (first == second) {
          continue;
        }
        final key = first.compareTo(second) <= 0
            ? '$first|$second'
            : '$second|$first';
        if (_conflictingPairs.contains(key)) {
          return true;
        }
      }
    }
    return false;
  }

  RecognitionOutcome _handleNoCandidates(ParseContext context) {
    final tokens = context.tokens;

    if (Lexicon.hasTaskNoun(tokens)) {
      final windows = Lexicon.detectTimeWindows(tokens);
      final candidates = <IntentCandidate>[
        const IntentCandidate(
          intent: PendingTasksIntent(),
          score: 3,
          matchedRules: <String>['clarification.pending_tasks'],
        ),
        if (windows.isEmpty)
          const IntentCandidate(
            intent: CreateTaskIntent(title: ''),
            score: 3,
            matchedRules: <String>['clarification.create_task'],
          )
        else
          ...windows.map(
            (window) => IntentCandidate(
              intent: CreateTaskIntent(title: '', due: window),
              score: 3,
              matchedRules: <String>[
                'clarification.create_task',
                'time.${window.code}',
              ],
            ),
          ),
      ];
      return AmbiguousOutcome(
        rawText: context.rawText,
        normalizedText: context.normalizedText,
        candidates: candidates,
        reason: AmbiguityReason.bareTaskNoun,
        suggestions: const <String>[
          CommandSuggestions.pendingTasks,
          CommandSuggestions.createTask,
        ],
      );
    }

    if (Lexicon.hasHearingCue(tokens)) {
      return UnsupportedOutcome(
        rawText: context.rawText,
        normalizedText: context.normalizedText,
        reason: UnsupportedReason.missingTimeWindow,
        detail: 'Specify today, tomorrow or week.',
        suggestions: const <String>[
          CommandSuggestions.hearingToday,
          CommandSuggestions.hearingTomorrow,
          CommandSuggestions.hearingWeek,
        ],
      );
    }

    return UnsupportedOutcome(
      rawText: context.rawText,
      normalizedText: context.normalizedText,
      reason: UnsupportedReason.unsupportedCommand,
      detail: 'No supported command matched this utterance.',
      suggestions: _suggestionsFor(tokens),
    );
  }

  List<String> _suggestionsFor(List<String> tokens) {
    if (Lexicon.hasHearingCue(tokens)) {
      return const <String>[
        CommandSuggestions.hearingToday,
        CommandSuggestions.hearingTomorrow,
        CommandSuggestions.hearingWeek,
      ];
    }
    if (Lexicon.hasTaskNoun(tokens)) {
      return const <String>[
        CommandSuggestions.pendingTasks,
        CommandSuggestions.createTask,
      ];
    }
    if (Lexicon.hasPaymentNoun(tokens)) {
      return const <String>[CommandSuggestions.payments];
    }
    if (Lexicon.hasCaseCue(tokens) || Lexicon.hasSearchCue(tokens)) {
      return const <String>[
        CommandSuggestions.caseSearch,
        CommandSuggestions.caseLookup,
      ];
    }
    return CommandSuggestions.fallback;
  }
}
