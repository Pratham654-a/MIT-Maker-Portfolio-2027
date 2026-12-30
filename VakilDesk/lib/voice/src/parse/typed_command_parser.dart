import '../model/command_intent.dart';
import '../model/recognition.dart';
import '../model/time_window.dart';
import '../text/command_suggestions.dart';
import '../text/lexicon.dart';
import 'case_number_extractor.dart';
import 'parse_context.dart';

/// Strict, deterministic fallback syntax.
///
/// ```
/// /hearing today|tomorrow|week [case <case-number>]
/// /case <case-number>
/// /search <name or keyword>
/// /tasks [pending]
/// /task create [due <window>] [case <case-number>] <title>
/// /payments
/// /help
/// ```
///
/// Options for `/task create` must precede the title. Confirmation of a task
/// proposal is handled separately by `ConfirmationService` (the `/confirm`
/// utterance is accepted there), never by this parser.
final class TypedCommandParser {
  const TypedCommandParser();

  static const CaseNumberExtractor _caseExtractor = CaseNumberExtractor();

  RecognitionOutcome? parse(ParseContext context) {
    if (!context.normalizedText.startsWith('/')) {
      return null;
    }

    final tokens = context.tokens;
    final command = tokens.first;

    if (command == '/help') {
      if (tokens.length != 1) {
        return _invalid(context, 'The /help command takes no arguments.');
      }
      return _recognized(context, const HelpIntent(), const <String>[
        'typed.help',
      ]);
    }

    if (command == '/hearing') {
      return _parseHearing(context);
    }
    if (command == '/case') {
      return _parseCase(context);
    }
    if (command == '/search') {
      return _parseSearch(context);
    }
    if (command == '/tasks') {
      return _parseTasks(context);
    }
    if (command == '/task') {
      return _parseTaskCreate(context);
    }
    if (command == '/payments') {
      if (tokens.length != 1) {
        return _invalid(context, 'The /payments command takes no arguments.');
      }
      return _recognized(context, const PaymentSummaryIntent(), const <String>[
        'typed.payments',
      ]);
    }

    return _invalid(
      context,
      'Unknown typed command "$command".',
      suggestions: CommandSuggestions.all,
    );
  }

  RecognitionOutcome _parseHearing(ParseContext context) {
    final tokens = context.tokens;
    final remainder = tokens.sublist(1);
    final windows = Lexicon.detectTimeWindows(remainder);
    final caseMatch = _caseExtractor.extract(remainder.join(' '));

    if (windows.isEmpty) {
      return _unsupported(
        context,
        UnsupportedReason.missingTimeWindow,
        detail: 'Specify today, tomorrow or week.',
        suggestions: const <String>[
          CommandSuggestions.hearingToday,
          CommandSuggestions.hearingTomorrow,
          CommandSuggestions.hearingWeek,
        ],
      );
    }

    final leftover = _leftover(remainder, caseNumberRaw: caseMatch?.raw);
    if (leftover.isNotEmpty ||
        (remainder.contains('case') && caseMatch == null)) {
      return _invalid(context, 'Unexpected tokens: ${leftover.join(' ')}');
    }

    final caseNumber = caseMatch?.value;
    final candidates = windows
        .map(
          (window) => IntentCandidate(
            intent: HearingQueryIntent(period: window, caseNumber: caseNumber),
            score: 100,
            matchedRules: <String>[
              'typed.hearing',
              'time.${window.code}',
              if (caseNumber != null) 'case.number',
            ],
          ),
        )
        .toList(growable: false);

    if (candidates.length > 1) {
      return AmbiguousOutcome(
        rawText: context.rawText,
        normalizedText: context.normalizedText,
        candidates: candidates,
        reason: AmbiguityReason.conflictingTimeWindows,
        suggestions: const <String>[CommandSuggestions.hearingToday],
      );
    }

    return _fromCandidate(context, candidates.single);
  }

  RecognitionOutcome _parseCase(ParseContext context) {
    final remainder = context.tokens.sublist(1);
    if (remainder.isEmpty) {
      return _unsupported(
        context,
        UnsupportedReason.invalidTypedCommand,
        detail: 'Provide a case number, for example /case 123/2024.',
        suggestions: const <String>[CommandSuggestions.caseLookup],
      );
    }

    final match = _caseExtractor.extract(remainder.join(' '));
    if (match == null) {
      return _unsupported(
        context,
        UnsupportedReason.invalidTypedCommand,
        detail: 'No ordinary case number was found.',
        suggestions: const <String>[CommandSuggestions.caseLookup],
      );
    }

    if (remainder.join(' ') != match.raw) {
      return _invalid(context, 'Unexpected tokens after case number.');
    }

    return _recognized(
      context,
      CaseLookupIntent(caseNumber: match.value),
      const <String>['typed.case', 'case.number'],
    );
  }

  RecognitionOutcome _parseSearch(ParseContext context) {
    final query = context.tokens.sublist(1).join(' ').trim();
    if (query.isEmpty) {
      return _unsupported(
        context,
        UnsupportedReason.missingSearchTerm,
        detail: 'Provide a name or keyword after /search.',
        suggestions: const <String>[CommandSuggestions.caseSearch],
      );
    }
    return _recognized(context, CaseSearchIntent(query: query), const <String>[
      'typed.search',
    ]);
  }

  RecognitionOutcome _parseTasks(ParseContext context) {
    final tokens = context.tokens;
    if (tokens.length == 2 &&
        (tokens.last == 'overdue' || tokens.last == 'upcoming')) {
      return _recognized(
        context,
        PendingTasksIntent(
          filter: tokens.last == 'overdue'
              ? TaskFilter.overdue
              : TaskFilter.upcoming,
        ),
        const ['typed.tasks'],
      );
    }
    if (tokens.length == 1 || (tokens.length == 2 && tokens[1] == 'pending')) {
      return _recognized(context, const PendingTasksIntent(), const <String>[
        'typed.tasks',
      ]);
    }
    return _invalid(
      context,
      'Use /tasks pending, /tasks overdue or /tasks upcoming.',
      suggestions: const <String>[CommandSuggestions.pendingTasks],
    );
  }

  RecognitionOutcome _parseTaskCreate(ParseContext context) {
    final tokens = context.tokens;
    if (tokens.length < 2 || tokens[1] != 'create') {
      return _invalid(
        context,
        'Use /task create <title>.',
        suggestions: const <String>[CommandSuggestions.createTask],
      );
    }

    var index = 2;
    TimeWindow? due;
    String? caseNumber;

    while (index < tokens.length) {
      final token = tokens[index];
      if (token == 'due') {
        if (due != null) return _invalid(context, 'Duplicate due option.');
        final consumed = _consumeWindow(tokens, index + 1);
        if (consumed == null) {
          return _invalid(
            context,
            'Expected today, tomorrow or week after "due".',
            suggestions: const <String>[CommandSuggestions.createTask],
          );
        }
        due = consumed.window;
        index = consumed.next;
        continue;
      }
      if (token == 'case') {
        if (caseNumber != null) {
          return _invalid(context, 'Duplicate case option.');
        }
        if (index + 1 >= tokens.length) {
          return _invalid(
            context,
            'Expected a case number after "case".',
            suggestions: const <String>[CommandSuggestions.createTask],
          );
        }
        final match = _caseExtractor.extract(tokens[index + 1]);
        if (match == null || match.raw != tokens[index + 1]) {
          return _invalid(
            context,
            'Invalid case number "${tokens[index + 1]}".',
            suggestions: const <String>[CommandSuggestions.createTask],
          );
        }
        caseNumber = match.value;
        index += 2;
        continue;
      }
      break;
    }

    if (context.caseNumber != null && caseNumber == null) {
      return _invalid(context, 'Place case before the task title.');
    }
    final title = context.sourcePhrase(index, tokens.length);
    if (title.isEmpty) {
      return _unsupported(
        context,
        UnsupportedReason.missingTaskTitle,
        detail: 'Task proposals need a title.',
        suggestions: const <String>[CommandSuggestions.createTask],
      );
    }

    return _recognized(
      context,
      CreateTaskIntent(title: title, due: due, caseNumber: caseNumber),
      <String>[
        'typed.task.create',
        if (due != null) 'time.${due.code}',
        if (caseNumber != null) 'case.number',
      ],
    );
  }

  ({TimeWindow window, int next})? _consumeWindow(
    List<String> tokens,
    int index,
  ) {
    if (index >= tokens.length) {
      return null;
    }
    final single = _windowFor(<String>[tokens[index]]);
    if (single != null) {
      return (window: single, next: index + 1);
    }
    if (index + 1 < tokens.length) {
      final pair = _windowFor(<String>[tokens[index], tokens[index + 1]]);
      if (pair == TimeWindow.thisWeek && tokens[index] == 'this') {
        return (window: TimeWindow.thisWeek, next: index + 2);
      }
    }
    return null;
  }

  TimeWindow? _windowFor(List<String> words) {
    final windows = Lexicon.detectTimeWindows(words);
    return windows.length == 1 ? windows.first : null;
  }

  List<String> _leftover(List<String> tokens, {String? caseNumberRaw}) {
    final caseTokens = caseNumberRaw == null
        ? const <String>[]
        : caseNumberRaw.split(RegExp(r'\s+'));
    final leftover = <String>[];
    for (final token in tokens) {
      if (token == 'case' ||
          token == 'नं' ||
          Lexicon.isTimeWindowToken(token) ||
          Lexicon.isFiller(token) ||
          caseTokens.contains(token)) {
        continue;
      }
      leftover.add(token);
    }
    return leftover;
  }

  RecognitionOutcome _recognized(
    ParseContext context,
    CommandIntent intent,
    List<String> rules,
  ) => RecognizedOutcome(
    rawText: context.rawText,
    normalizedText: context.normalizedText,
    intent: intent,
    score: 100,
    matchedRules: rules,
  );

  RecognitionOutcome _fromCandidate(
    ParseContext context,
    IntentCandidate candidate,
  ) => RecognizedOutcome(
    rawText: context.rawText,
    normalizedText: context.normalizedText,
    intent: candidate.intent,
    score: candidate.score,
    matchedRules: candidate.matchedRules,
  );

  RecognitionOutcome _invalid(
    ParseContext context,
    String detail, {
    List<String> suggestions = CommandSuggestions.fallback,
  }) => _unsupported(
    context,
    UnsupportedReason.invalidTypedCommand,
    detail: detail,
    suggestions: suggestions,
  );

  RecognitionOutcome _unsupported(
    ParseContext context,
    UnsupportedReason reason, {
    String? detail,
    List<String> suggestions = CommandSuggestions.fallback,
  }) => UnsupportedOutcome(
    rawText: context.rawText,
    normalizedText: context.normalizedText,
    reason: reason,
    detail: detail,
    suggestions: suggestions,
  );
}
