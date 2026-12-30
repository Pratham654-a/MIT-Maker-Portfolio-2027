import '../master_c/labels.dart';

import 'package:material_ui/material_ui.dart';

import '../fee_balance.dart';
import 'vakildesk_voice_service.dart';
import 'voice_command.dart';

const _navy = Color(0xFF10243D);
const _gold = Color(0xFFE4C37B);
const _slate = Color(0xFF475970);
const _line = Color(0xFFDDE4ED);
const _heading = TextStyle(
  color: _navy,
  fontSize: 18,
  fontWeight: FontWeight.w700,
);
const _body = TextStyle(color: _slate, fontSize: 15, height: 1.4);
const _value = TextStyle(
  color: _navy,
  fontSize: 16,
  fontWeight: FontWeight.w600,
);

/// Presents only the current response. Suggestions populate the editor.
/// Only the task review button can ask the host to confirm a mutation.
class VoiceResults extends StatelessWidget {
  const VoiceResults({
    super.key,
    required this.result,
    required this.onConfirm,
    required this.onCancel,
    required this.onExample,
  });

  final VoiceResult result;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final ValueChanged<String> onExample;

  @override
  Widget build(BuildContext context) => switch (result) {
    TaskReview task => _review(context, task),
    PaymentTotals(:final balance) => _fees(balance),
    LocalResults local => _records(local),
    CommandHelp(:final examples) => _panel(Icons.help_outline, 'Command help', [
      const Text(
        'Tap a command to edit it. Replace any text in angle brackets.',
        style: _body,
      ),
      for (final example in examples)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: _navy,
              alignment: Alignment.centerLeft,
            ),
            onPressed: () => onExample(example),
            child: Text(example),
          ),
        ),
    ]),
    ReviewBlocked(:final issue) => _blocked(issue),
    UnresolvedCommand(:final outcome) => _clarify(outcome),
  };

  Widget _panel(IconData icon, String title, List<Widget> content) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: Colors.white,
        border: Border.all(color: result is TaskReview ? _gold : _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: _navy,
                child: Icon(icon, size: 20, color: _gold),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(title, style: _heading),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...content,
        ],
      ),
    );
  }

  Widget _field(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: _body),
            Text(value, style: _value),
          ],
        ),
      ),
    );
  }

  Widget _review(BuildContext context, TaskReview task) {
    final expiry = task.challenge.expiresAt
        .toLocal()
        .toIso8601String()
        .split('.')
        .first
        .replaceFirst('T', ' ');
    return _panel(
      Icons.fact_check_outlined,
      PracticeLabels.of(context, 'Review task'),
      [
        _field(PracticeLabels.of(context, 'Task title'), task.title),
        _field(PracticeLabels.of(context, 'Case number'), task.caseNumber),
        _field(PracticeLabels.of(context, 'Client'), task.clientName),
        _field(PracticeLabels.of(context, 'Court'), task.courtName),
        _field(
          PracticeLabels.of(context, 'Due date'),
          task.dueDate ?? PracticeLabels.of(context, 'No due date'),
        ),
        Text(
          '${PracticeLabels.of(context, 'Confirm by')} $expiry ${PracticeLabels.of(context, 'local time. Only the button below creates this task.')}',
          style: _body,
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('confirmTask'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            backgroundColor: const Color(0xff6245c6),
            foregroundColor: Colors.white,
          ),
          onPressed: onConfirm,
          child: Text(PracticeLabels.of(context, 'Create task')),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const ValueKey('cancelTask'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: _navy,
          ),
          onPressed: onCancel,
          child: Text(PracticeLabels.of(context, 'Cancel')),
        ),
      ],
    );
  }

  Widget _fees(FeeBalance balance) =>
      _panel(Icons.account_balance_wallet_outlined, 'Fee summary', [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _navy,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Outstanding',
                style: TextStyle(color: _gold, fontWeight: FontWeight.w600),
              ),
              Text(
                FeeBalance.currency(balance.outstanding),
                style: _heading.copyWith(color: Colors.white, fontSize: 24),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _field('Billed', FeeBalance.currency(balance.billed)),
        _field('Received', FeeBalance.currency(balance.received)),
        _field('Overpayments', FeeBalance.currency(balance.overpayments)),
        const Text(
          'Overpayments are shown separately from outstanding fees.',
          style: _body,
        ),
      ]);

  Widget _records(LocalResults local) {
    final (icon, title) = switch (local.query) {
      HearingQueryIntent() => (Icons.calendar_month, 'Hearings'),
      PendingTasksIntent(:final filter) => (
        Icons.task_alt,
        switch (filter) {
          TaskFilter.overdue => 'Overdue tasks',
          TaskFilter.upcoming => 'Deadlines from today',
          TaskFilter.pending => 'Pending tasks',
        },
      ),
      _ => (Icons.folder_open, 'Cases'),
    };
    return _panel(icon, title, [
      if (local.query case HearingQueryIntent(:final period))
        Text(switch (period) {
          TimeWindow.upcoming => 'Upcoming (after today)',
          TimeWindow.today => 'Today',
          TimeWindow.tomorrow => 'Tomorrow',
          TimeWindow.thisWeek => 'This week',
        }, style: _value),
      if (local.rows.isEmpty)
        const Text('No results found.', style: _body)
      else
        _Rows(key: ObjectKey(local), data: local),
    ]);
  }

  Widget _notice(String title, String message) =>
      _panel(Icons.info_outline, title, [Text(message, style: _body)]);

  Widget _blocked(ReviewIssue issue) => switch (issue) {
    ReviewIssue.caseRequired => _notice(
      'Case required',
      'Include the full case number before the task title. Example: /task create due tomorrow case 104/2026 Prepare documents.',
    ),
    ReviewIssue.noMatch => _notice(
      'No matching case',
      'Check the case prefix, number and year in My Cases.',
    ),
    ReviewIssue.multipleMatches => _notice(
      'Clarify the case',
      'Several cases match. Enter the full prefix, number and year. If they are identical, open My Cases and check the court and client.',
    ),
    ReviewIssue.inactiveCase => _notice(
      'Inactive case',
      'Choose an active case for this task.',
    ),
    ReviewIssue.specificDayRequired => _notice(
      'Clarify the date',
      'Choose today or tomorrow for the due date, or leave it out.',
    ),
    ReviewIssue.superseded => _notice(
      'Review cancelled',
      'Submit your current command again.',
    ),
  };

  Widget _clarify(RecognitionOutcome outcome) {
    if (outcome is AmbiguousOutcome) {
      return switch (outcome.reason) {
        AmbiguityReason.ambiguousDate => _notice(
          'Clarify the date',
          'कल can mean yesterday or tomorrow. If you mean tomorrow, replace कल with “tomorrow”. Past dates are unavailable.',
        ),
        AmbiguityReason.conflictingTimeWindows => _notice(
          'Clarify the date',
          'Use only one time period in your command.',
        ),
        AmbiguityReason.multipleCaseNumbers => _notice(
          'Clarify the case',
          'Enter one full case number at a time.',
        ),
        AmbiguityReason.bareTaskNoun => _notice(
          'Clarify your request',
          'Ask for pending tasks or give a task title and case number.',
        ),
        _ => _notice('Clarify your request', 'Ask for one action at a time.'),
      };
    }
    final reason = outcome is UnsupportedOutcome ? outcome.reason : null;
    return _notice('Command unavailable', switch (reason) {
      UnsupportedReason.forbiddenFinancialTransaction =>
        'You can view fees here. Payments and transfers are unavailable.',
      UnsupportedReason.forbiddenDestructiveAction =>
        'You cannot delete or cancel records here.',
      UnsupportedReason.missingSearchTerm =>
        'Enter a name or keyword after /search.',
      UnsupportedReason.missingTaskTitle => 'Include a title for the task.',
      UnsupportedReason.missingTimeWindow =>
        'Choose today, tomorrow or this week for hearings.',
      _ => 'Try one of the examples or type /help for supported commands.',
    });
  }
}

/// Bound the initial widget count for large local case lists.
class _Rows extends StatefulWidget {
  const _Rows({super.key, required this.data});

  final LocalResults data;

  @override
  State<_Rows> createState() => _RowsState();
}

class _RowsState extends State<_Rows> {
  int _limit = 10;

  @override
  Widget build(BuildContext context) {
    final rows = widget.data.rows;
    final tasks = widget.data.query is PendingTasksIntent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${rows.length} ${rows.length == 1 ? "result" : "results"}',
          style: _body,
        ),
        for (final row in rows.take(_limit)) ...[
          const Divider(height: 24, color: _line),
          if (tasks) Text(row['title'] as String, style: _value),
          Text(row['caseNumber'] as String, style: tasks ? _body : _value),
          if (row['caseYear'] != null)
            Text(
              [
                row['caseType'],
                row['caseYear'],
              ].whereType<Object>().join(' • '),
              style: _body,
            ),
          Text(row['clientName'] as String, style: _body),
          if (row['courtName'] case String court) Text(court, style: _body),
          if (tasks)
            Text(
              row['dueDate'] == null ? 'No due date' : 'Due ${row['dueDate']}',
              style: _value,
            )
          else ...[
            if (row['hearingDate'] case String date when date.isNotEmpty)
              Text(date, style: _value),
            if (row['archivedAt'] != null)
              const Text('Archived', style: _body)
            else if (row['status'] case String status)
              Text(status, style: _body),
          ],
        ],
        if (rows.length > _limit)
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => setState(() => _limit += 10),
            child: const Text('Show more'),
          ),
      ],
    );
  }
}
