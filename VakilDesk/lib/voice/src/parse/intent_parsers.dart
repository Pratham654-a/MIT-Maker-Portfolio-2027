import '../model/command_intent.dart';
import '../model/recognition.dart';
import '../text/lexicon.dart';
import 'parse_context.dart';
import 'phrase_extractor.dart';

/// Deterministic parser for "today / tomorrow / this week" hearing queries.
final class HearingQueryParser {
  const HearingQueryParser();

  List<IntentCandidate> parse(ParseContext context) {
    if (!Lexicon.hasHearingCue(context.tokens)) {
      return const <IntentCandidate>[];
    }
    final windows = Lexicon.detectTimeWindows(context.tokens);
    if (windows.isEmpty) {
      return const <IntentCandidate>[];
    }

    final caseNumber = context.caseNumber?.value;
    return windows
        .map(
          (window) => IntentCandidate(
            intent: HearingQueryIntent(period: window, caseNumber: caseNumber),
            score: caseNumber == null ? 12 : 13,
            matchedRules: <String>[
              'hearing.query',
              'time.${window.code}',
              if (caseNumber != null) 'case.number',
            ],
          ),
        )
        .toList(growable: false);
  }
}

/// Deterministic parser for pending-task list queries.
final class PendingTasksParser {
  const PendingTasksParser();

  List<IntentCandidate> parse(ParseContext context) {
    final overdue = Lexicon.equalsAny(context.tokens, const {
      'overdue',
      'विलंबित',
      'मुदतबाह्य',
    });
    final upcoming = Lexicon.equalsAny(context.tokens, const {
      'upcoming',
      'आगामी',
    });
    final deadline = Lexicon.equalsAny(context.tokens, const {
      'deadline',
      'deadlines',
    });
    if (!Lexicon.hasTaskNoun(context.tokens) && !deadline) {
      return const <IntentCandidate>[];
    }
    if (!overdue && !upcoming && !Lexicon.hasTaskQueryCue(context.tokens)) {
      return const <IntentCandidate>[];
    }
    return <IntentCandidate>[
      IntentCandidate(
        intent: PendingTasksIntent(
          filter: overdue
              ? TaskFilter.overdue
              : upcoming || deadline
              ? TaskFilter.upcoming
              : TaskFilter.pending,
        ),
        score: 11,
        matchedRules: <String>['tasks.pending'],
      ),
    ];
  }
}

/// Deterministic parser for task-creation proposals.
final class CreateTaskParser {
  const CreateTaskParser();

  static const PhraseExtractor _extractor = PhraseExtractor();

  List<IntentCandidate> parse(ParseContext context) {
    if (!Lexicon.hasTaskNoun(context.tokens) ||
        !Lexicon.hasCreateCue(context.tokens)) {
      return const <IntentCandidate>[];
    }

    final title = _extractor.taskTitle(context);
    final windows = Lexicon.detectTimeWindows(context.tokens);
    final caseNumber = context.caseNumber?.value;

    if (windows.isEmpty) {
      return <IntentCandidate>[
        IntentCandidate(
          intent: CreateTaskIntent(title: title, caseNumber: caseNumber),
          score: 15,
          matchedRules: const <String>['tasks.create'],
        ),
      ];
    }

    return windows
        .map(
          (window) => IntentCandidate(
            intent: CreateTaskIntent(
              title: title,
              due: window,
              caseNumber: caseNumber,
            ),
            score: 15,
            matchedRules: <String>[
              'tasks.create',
              'time.${window.code}',
              if (caseNumber != null) 'case.number',
            ],
          ),
        )
        .toList(growable: false);
  }
}

/// Deterministic parser for read-only outstanding-payment summaries.
final class PaymentSummaryParser {
  const PaymentSummaryParser();

  List<IntentCandidate> parse(ParseContext context) {
    final tokens = context.tokens;
    if (!Lexicon.hasPaymentNoun(tokens)) {
      return const <IntentCandidate>[];
    }

    final strong = Lexicon.hasPaymentStrongNoun(tokens);
    final queryCue = Lexicon.hasPaymentQueryCue(tokens);
    if (!strong && !queryCue) {
      return const <IntentCandidate>[];
    }

    final hasExplicitPaymentWord = tokens.any(
      (token) =>
          token.startsWith('payment') ||
          token.startsWith('पेमेंट') ||
          token.startsWith('पेमेन्ट') ||
          token.startsWith('भुगतेन') ||
          token.startsWith('भुगतान') ||
          token.startsWith('बकाया') ||
          token.startsWith('थकबाकी') ||
          token.startsWith('dues') ||
          token.startsWith('arrears'),
    );

    // "outstanding tasks" is a pending-task query, not a money query.
    if (Lexicon.hasTaskNoun(tokens) && strong && !hasExplicitPaymentWord) {
      return const <IntentCandidate>[];
    }

    final competingCommand =
        Lexicon.hasHearingCue(tokens) ||
        Lexicon.hasCreateCue(tokens) ||
        Lexicon.hasSearchCue(tokens);
    if (competingCommand && !queryCue) {
      return const <IntentCandidate>[];
    }
    if (Lexicon.hasSearchCue(tokens) &&
        Lexicon.hasCaseCue(tokens) &&
        !hasExplicitPaymentWord) {
      return const <IntentCandidate>[];
    }

    return <IntentCandidate>[
      IntentCandidate(
        intent: const PaymentSummaryIntent(),
        score: strong ? 12 : 11,
        matchedRules: <String>[
          'payments.summary',
          if (strong) 'payments.strong_noun',
          if (queryCue) 'payments.query_cue',
        ],
      ),
    ];
  }
}

/// Deterministic parser for ordinary case-number lookups.
final class CaseLookupParser {
  const CaseLookupParser();

  List<IntentCandidate> parse(ParseContext context) {
    final match = context.caseNumber;
    if (match == null) {
      return const <IntentCandidate>[];
    }
    if (Lexicon.hasHearingCue(context.tokens)) {
      return const <IntentCandidate>[];
    }
    if (Lexicon.hasCreateCue(context.tokens)) {
      return const <IntentCandidate>[];
    }

    return <IntentCandidate>[
      IntentCandidate(
        intent: CaseLookupIntent(caseNumber: match.value),
        score: 13,
        matchedRules: const <String>['case.lookup', 'case.number'],
      ),
    ];
  }
}

/// Deterministic parser for local case searches.
final class CaseSearchParser {
  const CaseSearchParser();

  static const PhraseExtractor _extractor = PhraseExtractor();

  List<IntentCandidate> parse(ParseContext context) {
    if (!Lexicon.hasSearchCue(context.tokens)) {
      return const <IntentCandidate>[];
    }
    if (context.caseNumber != null) {
      return const <IntentCandidate>[];
    }
    if (Lexicon.hasCreateCue(context.tokens) ||
        Lexicon.hasHearingCue(context.tokens)) {
      return const <IntentCandidate>[];
    }

    final hasCaseCue = Lexicon.hasCaseCue(context.tokens);
    final explicitSearch = Lexicon.hasExplicitSearchCue(context.tokens);
    if (!hasCaseCue &&
        !explicitSearch &&
        (Lexicon.hasPaymentNoun(context.tokens) ||
            (Lexicon.hasTaskNoun(context.tokens) &&
                Lexicon.hasTaskQueryCue(context.tokens)))) {
      return const <IntentCandidate>[];
    }

    final query = _extractor.searchQuery(context);

    if (query.isEmpty && !hasCaseCue) {
      return const <IntentCandidate>[];
    }

    return <IntentCandidate>[
      IntentCandidate(
        intent: CaseSearchIntent(query: query),
        score: hasCaseCue ? 11 : 10,
        matchedRules: <String>[
          'case.search',
          if (hasCaseCue) 'case.noun',
          if (query.isNotEmpty) 'case.search_term',
        ],
      ),
    ];
  }
}

/// Result of the pre-parse policy gate.
final class SafetyCheck {
  const SafetyCheck({required this.reason, required this.detail});

  final UnsupportedReason reason;
  final String detail;
}

/// Blocks destructive and financial actions before any intent resolution.
final class SafetyGuard {
  const SafetyGuard();

  SafetyCheck? check(List<String> tokens) {
    // Scan both sides of slashes, including typed verbs.
    final scanTokens = tokens
        .expand((token) => token.split('/'))
        .toList(growable: false);

    if (Lexicon.hasDeletionCue(scanTokens)) {
      return const SafetyCheck(
        reason: UnsupportedReason.forbiddenDestructiveAction,
        detail: 'Deletion and cancellation are out of scope for this phase.',
      );
    }

    if (Lexicon.hasFinancialActionCue(scanTokens)) {
      return const SafetyCheck(
        reason: UnsupportedReason.forbiddenFinancialTransaction,
        detail: 'Financial transactions are out of scope for this phase.',
      );
    }

    if (Lexicon.hasNegation(scanTokens)) {
      return const SafetyCheck(
        reason: UnsupportedReason.unsupportedCommand,
        detail: 'Negated commands are not actionable.',
      );
    }
    return null;
  }
}
