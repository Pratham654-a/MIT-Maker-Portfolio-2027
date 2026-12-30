import 'time_window.dart';

/// A structured, provider-independent user intent.
///
/// Parsing produces these objects. No intent can talk to a database, network,
/// speech service or language model.
sealed class CommandIntent {
  const CommandIntent();

  /// Stable identifier used by UI code and diagnostics.
  String get kind;

  /// True when acting on the intent would change persisted data.
  ///
  /// Only task creation is a mutation in this phase. Deletion and financial
  /// transactions are intentionally unsupported.
  bool get isMutation => false;
}

/// Query the hearing diary for a relative time window.
final class HearingQueryIntent extends CommandIntent {
  const HearingQueryIntent({required this.period, this.caseNumber});

  final TimeWindow period;

  /// Optional ordinary case number used to scope the query.
  final String? caseNumber;

  @override
  String get kind => 'hearing_query';

  @override
  bool operator ==(Object other) =>
      other is HearingQueryIntent &&
      other.period == period &&
      other.caseNumber == caseNumber;

  @override
  int get hashCode => Object.hash(period, caseNumber);

  @override
  String toString() => 'HearingQueryIntent(period: ${period.code})';
}

/// Search locally stored cases by a free-text query.
final class CaseSearchIntent extends CommandIntent {
  const CaseSearchIntent({required this.query});

  final String query;

  @override
  String get kind => 'case_search';

  @override
  bool operator ==(Object other) =>
      other is CaseSearchIntent && other.query == query;

  @override
  int get hashCode => query.hashCode;

  @override
  String toString() => 'CaseSearchIntent()';
}

/// Look up one ordinary case by its case number.
final class CaseLookupIntent extends CommandIntent {
  const CaseLookupIntent({required this.caseNumber});

  final String caseNumber;

  @override
  String get kind => 'case_lookup';

  @override
  bool operator ==(Object other) =>
      other is CaseLookupIntent && other.caseNumber == caseNumber;

  @override
  int get hashCode => caseNumber.hashCode;

  @override
  String toString() => 'CaseLookupIntent()';
}

enum TaskFilter { pending, overdue, upcoming }

/// List pending tasks, optionally filtering by deadline.
final class PendingTasksIntent extends CommandIntent {
  const PendingTasksIntent({this.filter = TaskFilter.pending});
  final TaskFilter filter;

  @override
  String get kind => 'pending_tasks';

  @override
  bool operator ==(Object other) =>
      other is PendingTasksIntent && other.filter == filter;

  @override
  int get hashCode => filter.hashCode;

  @override
  String toString() => 'PendingTasksIntent()';
}

/// Read-only outstanding payment summary.
final class PaymentSummaryIntent extends CommandIntent {
  const PaymentSummaryIntent();

  @override
  String get kind => 'payment_summary';

  @override
  bool operator ==(Object other) => other is PaymentSummaryIntent;

  @override
  int get hashCode => 1;

  @override
  String toString() => 'PaymentSummaryIntent()';
}

/// A proposal to create a task. Always requires explicit confirmation.
final class CreateTaskIntent extends CommandIntent {
  const CreateTaskIntent({required this.title, this.due, this.caseNumber});

  final String title;
  final TimeWindow? due;
  final String? caseNumber;

  @override
  String get kind => 'create_task';

  @override
  bool get isMutation => true;

  @override
  bool operator ==(Object other) =>
      other is CreateTaskIntent &&
      other.title == title &&
      other.due == due &&
      other.caseNumber == caseNumber;

  @override
  int get hashCode => Object.hash(title, due, caseNumber);

  @override
  String toString() => 'CreateTaskIntent(due: ${due?.code})';
}

/// Show the typed-command help card.
final class HelpIntent extends CommandIntent {
  const HelpIntent();

  @override
  String get kind => 'help';

  @override
  bool operator ==(Object other) => other is HelpIntent;

  @override
  int get hashCode => 2;

  @override
  String toString() => 'HelpIntent()';
}
