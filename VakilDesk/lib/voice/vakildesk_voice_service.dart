import 'package:sqflite/sqflite.dart';

import '../database_helper.dart';
import '../fee_balance.dart';
import '../hearing_preparation_service.dart';
import '../hearing_schedule_service.dart';
import 'voice_command.dart';

sealed class VoiceResult {
  const VoiceResult();
}

final class UnresolvedCommand extends VoiceResult {
  const UnresolvedCommand(this.outcome);
  final RecognitionOutcome outcome;
}

enum ReviewIssue {
  caseRequired,
  noMatch,
  multipleMatches,
  inactiveCase,
  specificDayRequired,
  superseded,
}

final class ReviewBlocked extends VoiceResult {
  const ReviewBlocked(this.issue);
  final ReviewIssue issue;
}

final class LocalResults extends VoiceResult {
  const LocalResults(this.query, this.rows);
  final CommandIntent query;
  final HearingRows rows;
}

final class PaymentTotals extends VoiceResult {
  const PaymentTotals(this.balance);
  final FeeBalance balance;
}

final class CommandHelp extends VoiceResult {
  const CommandHelp();
  List<String> get examples => CommandSuggestions.all;
}

/// The host displays this exact review and returns it with the user's reply.
final class TaskReview extends VoiceResult {
  TaskReview._(this.challenge, this.dueDate, Map<String, dynamic> row)
    : _snapshot = Map.unmodifiable(row);
  final PendingConfirmation challenge;
  final String? dueDate;
  final Map<String, dynamic> _snapshot;
  int get caseId => _snapshot['id'] as int;
  String get caseNumber => _snapshot['caseYear'] == null
      ? _snapshot['caseNumber'] as String
      : challenge.proposal.caseNumber!;
  String get courtName => _snapshot['courtName'] as String;
  String get clientName => _snapshot['clientName'] as String;
  String get title => challenge.proposal.title;
}

enum TaskDecision { created, denied, caseChanged, expired }

/// One local session per reviewer. Inject the host's open V13 database.
final class VakilDeskVoiceService {
  VakilDeskVoiceService(Database database, {DateTime Function()? clock})
    : _db = database,
      _clock = clock ?? DateTime.now,
      _gate = ConfirmationService(clock: clock);

  /// Let DatabaseHelper open the app database only for a submitted command.
  VakilDeskVoiceService.local()
    : _db = null,
      _clock = DateTime.now,
      _gate = ConfirmationService();

  final Database? _db;
  final DateTime Function() _clock;
  final ConfirmationService _gate;
  final _store = DatabaseHelper.instance;
  TaskReview? _current;
  int _generation = 0;

  void cancel() {
    _generation++;
    _current = null;
    _gate.cancel();
  }

  Future<VoiceResult> review(String command) async {
    cancel();
    final generation = _generation;
    final outcome = const CommandRecognizer().recognize(command);
    if (outcome is! RecognizedOutcome) return UnresolvedCommand(outcome);
    final intent = outcome.intent;
    final now = _clock().toLocal();
    DateTime day(int offset) => DateTime(now.year, now.month, now.day + offset);
    switch (intent) {
      case HelpIntent():
        return const CommandHelp();
      case PendingTasksIntent():
        final rows = await _store.getTasks(executor: _db);
        return LocalResults(
          intent,
          rows.where((r) {
            if (r['status'] != 'Pending') return false;
            if (intent.filter == TaskFilter.pending) return true;
            final date = HearingPreparationService.instance.parseDate(
              r['dueDate'],
            );
            return date != null &&
                (intent.filter == TaskFilter.overdue
                    ? date.isBefore(day(0))
                    : !date.isBefore(day(0)));
          }).toList(),
        );
      case PaymentSummaryIntent():
        return PaymentTotals(
          FeeBalance.fromFees(await _store.getFees(executor: _db)),
        );
      case CaseSearchIntent():
        final cases = await _store.getCases(executor: _db);
        return LocalResults(
          intent,
          cases
              .where(
                (row) => ['caseNumber', 'clientName', 'courtName'].any(
                  (key) => const TextNormalizer()
                      .normalize(row[key] as String)
                      .contains(intent.query),
                ),
              )
              .toList(),
        );
      case CaseLookupIntent():
        final matches = _matches(
          await _store.getCases(executor: _db),
          intent.caseNumber,
        );
        return _ambiguity(matches) ?? LocalResults(intent, matches);
      case HearingQueryIntent():
        final data = await HearingScheduleService.read(
          _db ?? await _store.database,
        );
        final number = intent.caseNumber;
        final cases = number == null
            ? data.cases
            : _matches(data.cases, number);
        if (number != null) {
          final issue = _ambiguity(cases);
          if (issue != null) return issue;
        }
        final rows = HearingScheduleService.build(
          cases: cases,
          diary: data.diary,
          referenceDate: day(0),
        );
        // Local Monday through Sunday, including earlier days of this week.
        final start = switch (intent.period) {
          TimeWindow.upcoming => 1,
          TimeWindow.today => 0,
          TimeWindow.tomorrow => 1,
          TimeWindow.thisWeek => 1 - now.weekday,
        };
        final from = day(start);
        final until = day(
          start + (intent.period == TimeWindow.thisWeek ? 7 : 1),
        );
        return LocalResults(
          intent,
          rows.where((row) {
            final date = HearingPreparationService.instance.parseDate(
              row['hearingDate'],
            );
            return date != null &&
                !date.isBefore(from) &&
                (intent.period == TimeWindow.upcoming || date.isBefore(until));
          }).toList(),
        );
      case CreateTaskIntent():
        final number = intent.caseNumber;
        if (number == null) {
          return const ReviewBlocked(ReviewIssue.caseRequired);
        }
        if (intent.due == TimeWindow.thisWeek ||
            intent.due == TimeWindow.upcoming) {
          return const ReviewBlocked(ReviewIssue.specificDayRequired);
        }
        final matches = _matches(await _store.getCases(executor: _db), number);
        if (generation != _generation) {
          return const ReviewBlocked(ReviewIssue.superseded);
        }
        final issue = _ambiguity(matches);
        if (issue != null) return issue;
        final row = matches.single;
        if (row['archivedAt'] != null ||
            row['status'].toString().trim().toLowerCase() == 'disposed') {
          return const ReviewBlocked(ReviewIssue.inactiveCase);
        }
        final due = intent.due == null
            ? null
            : day(intent.due == TimeWindow.today ? 0 : 1)
                  .toIso8601String()
                  .split('T')
                  .first;
        final request = _gate.request(outcome);
        if (request is! ConfirmationRequested) {
          return UnresolvedCommand(outcome);
        }
        return _current = TaskReview._(request.pending, due, row);
    }
  }

  Future<TaskDecision> confirm(
    TaskReview review, {
    required String token,
    required String reply,
  }) async {
    if (!identical(review, _current)) return TaskDecision.denied;
    final decision = _gate.confirm(token: token, utterance: reply);
    if (decision is! ConfirmationApproved) {
      if (decision is ConfirmationDenied &&
          decision.reason == ConfirmationDenialReason.tokenExpired) {
        return TaskDecision.expired;
      }
      return TaskDecision.denied;
    }
    _current = null; // Consume before yielding, including on database failure.
    try {
      await _store.insertTask(
        {
          'caseId': review.caseId,
          'title': review.title,
          'description': '',
          'dueDate': review.dueDate,
          'createdAt': _clock().toLocal().toIso8601String(),
        },
        database: _db,
        beforeInsert: (txn) async {
          final rows = _matches(
            await _store.getCases(executor: txn),
            review.challenge.proposal.caseNumber!,
          );
          if (rows.length != 1 ||
              review._snapshot.entries.any(
                (e) => rows.single[e.key] != e.value,
              )) {
            throw TaskDecision.caseChanged;
          }
          final now = _clock();
          if (now.isBefore(review.challenge.createdAt) ||
              !now.isBefore(review.challenge.expiresAt)) {
            throw TaskDecision.expired;
          }
        },
      );
      return TaskDecision.created;
    } on TaskDecision catch (reason) {
      return reason;
    }
  }

  ReviewBlocked? _ambiguity(HearingRows rows) => switch (rows.length) {
    0 => const ReviewBlocked(ReviewIssue.noMatch),
    1 => null,
    _ => const ReviewBlocked(ReviewIssue.multipleMatches),
  };

  HearingRows _matches(HearingRows rows, String number) {
    // Require the complete stored identifier, never a substring of a longer one.
    final pattern = RegExp(r'^([a-z]{2,6})\s+(?=\d)');
    final bare = RegExp(r'^\d').hasMatch(number);
    final exact = <Map<String, dynamic>>[];
    final possible = <Map<String, dynamic>>[];
    for (final row in rows) {
      var raw = (row['caseNumber'] as String).trim();
      // Diary imports keep the serial, type and year in distinct V13 columns.
      final year = row['caseYear'];
      if (year is int &&
          RegExp(r'^\d{1,6}$')
              .hasMatch(const TextNormalizer().convertDigits(raw))) {
        final type = (row['caseType']?.toString() ?? '').replaceAll(
          RegExp(r'[.\s]'),
          '',
        );
        if (type.isNotEmpty && !RegExp(r'^[a-zA-Z]{2,6}$').hasMatch(type)) {
          continue;
        }
        raw = [if (type.isNotEmpty) type, raw, year].join('/');
      }
      if (RegExp(r'[^a-zA-Z0-9०-९٠-٩۰-۹./\s-]').hasMatch(raw)) continue;
      final value = const TextNormalizer()
          .normalize(raw)
          .replaceFirstMapped(pattern, (m) => '${m[1]}/');
      final match = const CaseNumberExtractor().extract(value);
      if (match == null || match.raw != value) continue;
      if (match.value == number) {
        exact.add(row);
      } else if (bare && match.value.endsWith('/$number')) {
        possible.add(row);
      }
    }
    // A suffix can establish ambiguity but can never select a case.
    return exact.length + possible.length > 1 ? [...exact, ...possible] : exact;
  }
}
