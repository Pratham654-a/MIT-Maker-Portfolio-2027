/// Kinds of read-only screens or proposals the UI can open.
///
/// A [PlannedAction] is data. This package never executes it, never opens a
/// database, and never performs a write or a financial operation.
enum PlannedActionKind {
  showHearings('show_hearings'),
  searchCases('search_cases'),
  lookupCase('lookup_case'),
  listPendingTasks('list_pending_tasks'),
  createTask('create_task'),
  showPaymentSummary('show_payment_summary'),
  showHelp('show_help');

  const PlannedActionKind(this.code);

  final String code;
}

/// An inert description of what the host application may do next.
final class PlannedAction {
  PlannedAction({
    required this.kind,
    Map<String, Object?> parameters = const <String, Object?>{},
    required this.mutatesData,
  }) : parameters = Map<String, Object?>.unmodifiable(parameters);

  final PlannedActionKind kind;
  final Map<String, Object?> parameters;

  /// Metadata only. A plan never grants authority to execute a mutation.
  final bool mutatesData;

  @override
  String toString() =>
      'PlannedAction(kind: ${kind.code}, '
      'mutatesData: $mutatesData)';
}
