import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';

const CommandRecognizer recognizer = CommandRecognizer();

RecognizedOutcome expectRecognized(String text) {
  final outcome = recognizer.recognize(text);
  expect(
    outcome,
    isA<RecognizedOutcome>(),
    reason: 'Expected a recognised outcome for "$text", got $outcome',
  );
  return outcome as RecognizedOutcome;
}

T expectIntent<T extends CommandIntent>(String text) {
  final outcome = expectRecognized(text);
  expect(
    outcome.intent,
    isA<T>(),
    reason: 'Expected $T for "$text", got ${outcome.intent}',
  );
  return outcome.intent as T;
}

AmbiguousOutcome expectAmbiguous(String text) {
  final outcome = recognizer.recognize(text);
  expect(
    outcome,
    isA<AmbiguousOutcome>(),
    reason: 'Expected ambiguity for "$text", got $outcome',
  );
  return outcome as AmbiguousOutcome;
}

UnsupportedOutcome expectUnsupported(String text, {UnsupportedReason? reason}) {
  final outcome = recognizer.recognize(text);
  expect(
    outcome,
    isA<UnsupportedOutcome>(),
    reason: 'Expected unsupported for "$text", got $outcome',
  );
  final unsupported = outcome as UnsupportedOutcome;
  if (reason != null) {
    expect(unsupported.reason, reason, reason: 'Reason for "$text"');
  }
  return unsupported;
}
