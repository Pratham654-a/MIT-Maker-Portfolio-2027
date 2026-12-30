import '../model/action_plan.dart';
import '../model/command_intent.dart';
import '../model/recognition.dart';

/// Converts recognized intents into inert UI/action descriptions.
///
/// This is the parsing/execution boundary: the planner never writes data,
/// sends money or calls an external service. Mutating intents are rejected
/// unless they arrive through the explicit confirmation path.
final class CommandPlanner {
  const CommandPlanner();

  /// Plans a read-only action from an outcome.
  ///
  /// Returns null for ambiguous/unsupported outcomes and for mutation intents
  /// that have not been confirmed.
  PlannedAction? plan(RecognitionOutcome outcome) {
    if (outcome is! RecognizedOutcome) {
      return null;
    }
    return planReadOnly(outcome.intent);
  }

  /// Plans a read-only action. Task creation is deliberately not read-only.
  PlannedAction? planReadOnly(CommandIntent intent) {
    switch (intent) {
      case HearingQueryIntent(:final period, :final caseNumber):
        return PlannedAction(
          kind: PlannedActionKind.showHearings,
          parameters: <String, Object?>{
            'period': period.code,
            'caseNumber': ?caseNumber,
          },
          mutatesData: false,
        );
      case CaseSearchIntent(:final query):
        return PlannedAction(
          kind: PlannedActionKind.searchCases,
          parameters: <String, Object?>{'query': query},
          mutatesData: false,
        );
      case CaseLookupIntent(:final caseNumber):
        return PlannedAction(
          kind: PlannedActionKind.lookupCase,
          parameters: <String, Object?>{'caseNumber': caseNumber},
          mutatesData: false,
        );
      case PendingTasksIntent():
        return PlannedAction(
          kind: PlannedActionKind.listPendingTasks,
          parameters: {
            if (intent.filter != TaskFilter.pending)
              'filter': intent.filter.name,
          },
          mutatesData: false,
        );
      case PaymentSummaryIntent():
        return PlannedAction(
          kind: PlannedActionKind.showPaymentSummary,
          mutatesData: false,
        );
      case HelpIntent():
        return PlannedAction(
          kind: PlannedActionKind.showHelp,
          mutatesData: false,
        );
      case CreateTaskIntent():
        return null;
    }
  }

  /// Builds the inert plan that may be executed only after explicit consent.
  PlannedAction planConfirmedTask(CreateTaskIntent intent) {
    return PlannedAction(
      kind: PlannedActionKind.createTask,
      parameters: <String, Object?>{
        'title': intent.title,
        if (intent.due != null) 'due': intent.due!.code,
        if (intent.caseNumber != null) 'caseNumber': intent.caseNumber,
      },
      mutatesData: true,
    );
  }
}
