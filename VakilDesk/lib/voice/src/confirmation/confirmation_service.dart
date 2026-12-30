import 'dart:math';

import '../model/command_intent.dart';
import '../model/confirmation.dart';
import '../model/recognition.dart';
import '../planner/command_planner.dart';
import '../text/lexicon.dart';
import '../text/text_normalizer.dart';

typedef ConfirmationTokenFactory = String Function();
typedef ConfirmationClock = DateTime Function();

/// A session can review one immutable proposal at a time. Approval produces
/// inert data only. The host must own the session and the resolved review.
final class ConfirmationService {
  ConfirmationService({
    this.planner = const CommandPlanner(),
    this._tokenFactory,
    ConfirmationClock? clock,
    this.timeToLive = const Duration(minutes: 2),
  }) : _clock = clock ?? DateTime.now;

  final CommandPlanner planner;
  final Duration timeToLive;
  final ConfirmationTokenFactory? _tokenFactory;
  final ConfirmationClock _clock;
  final TextNormalizer _normalizer = const TextNormalizer();
  final _issued = <String>{};
  PendingConfirmation? _pending;

  int get pendingCount => _pending == null ? 0 : 1;

  PendingConfirmation? pending(String token) =>
      _pending?.token == token ? _pending : null;

  void cancel() => _pending = null;

  ConfirmationRequestOutcome request(RecognitionOutcome outcome) {
    cancel();
    if (outcome is! RecognizedOutcome) {
      return const ConfirmationRequestDenied(
        ConfirmationDenialReason.notRecognized,
      );
    }
    final intent = outcome.intent;
    if (intent is! CreateTaskIntent) {
      return const ConfirmationRequestDenied(
        ConfirmationDenialReason.notMutation,
      );
    }
    if (intent.title.trim().isEmpty) {
      return const ConfirmationRequestDenied(
        ConfirmationDenialReason.invalidProposal,
      );
    }

    final token = _tokenFactory?.call() ?? _newToken();
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(token) || !_issued.add(token)) {
      return const ConfirmationRequestDenied(
        ConfirmationDenialReason.invalidProposal,
      );
    }
    final now = _clock();
    final challenge = PendingConfirmation(
      token: token,
      proposal: intent,
      createdAt: now,
      expiresAt: now.add(timeToLive),
    );
    _pending = challenge;
    return ConfirmationRequested(challenge);
  }

  ConfirmationDecision confirm({
    required String token,
    required String utterance,
  }) {
    final challenge = pending(token);
    if (challenge == null) {
      return const ConfirmationDenied(ConfirmationDenialReason.unknownToken);
    }
    final now = _clock();
    if (now.isBefore(challenge.createdAt) ||
        !now.isBefore(challenge.expiresAt)) {
      cancel();
      return const ConfirmationDenied(ConfirmationDenialReason.tokenExpired);
    }

    // Never apply lossy command normalization to a token or to grant consent.
    final reply = utterance.trim();
    final parts = reply.split(RegExp(r'\s+'));
    if (parts.length == 2 && parts.first.toLowerCase() == '/confirm') {
      if (parts.last != token) {
        return const ConfirmationDenied(ConfirmationDenialReason.tokenMismatch);
      }
    } else {
      final tokens = _normalizer.tokenize(_normalizer.normalize(reply));
      if (Lexicon.hasNegation(tokens)) {
        cancel();
        return const ConfirmationDenied(
          ConfirmationDenialReason.negationDetected,
        );
      }
      if (!const {
        'yes',
        'confirm',
        'approve',
        'होय',
        'हो',
        'हाँ',
        'हां',
        'पुष्टी',
        'पुष्टी करा',
        'पुष्टि करें',
      }.contains(reply.toLowerCase())) {
        return const ConfirmationDenied(
          ConfirmationDenialReason.affirmationRequired,
        );
      }
    }

    cancel();
    return ConfirmationApproved(
      ConfirmedTaskProposal(
        token: token,
        intent: challenge.proposal,
        plan: planner.planConfirmedTask(challenge.proposal),
      ),
    );
  }

  String _newToken() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}
