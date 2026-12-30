import '../confirmation/confirmation_service.dart';
import '../model/action_plan.dart';
import '../model/confirmation.dart';
import '../model/recognition.dart';
import '../parse/command_recognizer.dart';
import '../planner/command_planner.dart';

/// Thin composition root. It wires recognition, confirmation and read-only
/// planning together but deliberately exposes no execution method.
final class VoiceCommandSession {
  VoiceCommandSession({
    CommandRecognizer? recognizer,
    CommandPlanner? planner,
    ConfirmationService? confirmations,
  }) : recognizer = recognizer ?? const CommandRecognizer(),
       planner = planner ?? const CommandPlanner(),
       confirmations = confirmations ?? ConfirmationService();

  final CommandRecognizer recognizer;
  final CommandPlanner planner;
  final ConfirmationService confirmations;

  RecognitionOutcome recognize(String utterance) =>
      recognizer.recognize(utterance);

  ConfirmationRequestOutcome requestConfirmation(RecognitionOutcome outcome) =>
      confirmations.request(outcome);

  ConfirmationDecision confirm({
    required String token,
    required String utterance,
  }) => confirmations.confirm(token: token, utterance: utterance);

  PlannedAction? plan(RecognitionOutcome outcome) => planner.plan(outcome);
}
