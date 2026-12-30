import 'action_plan.dart';
import 'command_intent.dart';

/// Reasons a confirmation request or confirmation attempt may be denied.
enum ConfirmationDenialReason {
  notRecognized,
  notMutation,
  invalidProposal,
  unknownToken,
  tokenExpired,
  affirmationRequired,
  negationDetected,
  tokenMismatch,
}

/// An in-memory challenge for one task-creation proposal.
final class PendingConfirmation {
  const PendingConfirmation({
    required this.token,
    required this.proposal,
    required this.createdAt,
    required this.expiresAt,
  });

  final String token;
  final CreateTaskIntent proposal;
  final DateTime createdAt;
  final DateTime expiresAt;
}

/// Result of asking the confirmation service to hold a mutation.
sealed class ConfirmationRequestOutcome {
  const ConfirmationRequestOutcome();
}

final class ConfirmationRequested extends ConfirmationRequestOutcome {
  const ConfirmationRequested(this.pending);

  final PendingConfirmation pending;

  @override
  String toString() => 'ConfirmationRequested()';
}

final class ConfirmationRequestDenied extends ConfirmationRequestOutcome {
  const ConfirmationRequestDenied(this.reason);

  final ConfirmationDenialReason reason;

  @override
  String toString() => 'ConfirmationRequestDenied(${reason.name})';
}

/// Result of attempting to confirm a pending mutation.
sealed class ConfirmationDecision {
  const ConfirmationDecision();
}

final class ConfirmationApproved extends ConfirmationDecision {
  const ConfirmationApproved(this.confirmation);

  final ConfirmedTaskProposal confirmation;

  @override
  String toString() => 'ConfirmationApproved()';
}

final class ConfirmationDenied extends ConfirmationDecision {
  const ConfirmationDenied(this.reason);

  final ConfirmationDenialReason reason;

  @override
  String toString() => 'ConfirmationDenied(${reason.name})';
}

/// The approved, inert proposal. The host application still decides whether
/// and how to execute it; this package never executes it.
final class ConfirmedTaskProposal {
  const ConfirmedTaskProposal({
    required this.token,
    required this.intent,
    required this.plan,
  });

  final String token;
  final CreateTaskIntent intent;
  final PlannedAction plan;
}
