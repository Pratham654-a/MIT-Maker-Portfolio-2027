import '../master_c/labels.dart';

import 'package:material_ui/material_ui.dart';

import 'speech_recognition_service.dart';

const voiceNavy = Color(0xFF10243D);
const voiceGold = Color(0xFFE4C37B);

extension VoiceLanguageLabel on SpeechLanguage {
  String get label => switch (this) {
    SpeechLanguage.marathi => 'मराठी',
    SpeechLanguage.hindi => 'हिन्दी',
    SpeechLanguage.english => 'English',
  };

  List<String> get examples => switch (this) {
    SpeechLanguage.marathi => [
      'आजच्या सुनावणी दाखवा',
      'उद्याची सुनावणी',
      'माझी कामे दाखवा',
      'बाकी पैसे किती',
    ],
    SpeechLanguage.hindi => [
      'आज की सुनवाई',
      'इस हफ्ते की सुनवाई',
      'मेरे पेंडिंग काम',
      '/payments',
    ],
    SpeechLanguage.english => [
      "Show today's hearings",
      'Pending tasks',
      'Payment summary',
      '/case 123/2024',
    ],
  };
}

class VoiceCapturePanel extends StatelessWidget {
  const VoiceCapturePanel({
    super.key,
    required this.language,
    required this.status,
    required this.partial,
    required this.blocked,
    required this.onLanguage,
    required this.onAction,
    required this.onCancel,
    required this.prompting,
  });

  final SpeechLanguage language;
  final SpeechStatus status;
  final String partial;
  final bool blocked;
  final bool prompting;
  final ValueChanged<SpeechLanguage>? onLanguage;
  final VoidCallback? onAction;
  final VoidCallback onCancel;

  String get _message => switch (status) {
    SpeechStatus.idle => 'Check on-device recognition',
    SpeechStatus.checking => 'Checking on-device recognition…',
    SpeechStatus.available => 'On-device recognition ready',
    SpeechStatus.starting => 'Starting microphone…',
    SpeechStatus.listening => 'Listening…',
    SpeechStatus.stopping => 'Finishing transcription…',
    SpeechStatus.awaitingReview => 'Microphone off • Review your words below',
    SpeechStatus.unavailable =>
      'On-device recognition unavailable. Type a command instead.',
    SpeechStatus.modelMissing =>
      'No installed ${language.label} model. Choose another language or type below.',
    SpeechStatus.permissionDenied =>
      blocked
          ? 'Microphone blocked. Allow access in Android app settings or type below.'
          : 'Microphone access is needed for speech. You can always type instead.',
    SpeechStatus.busy => 'Speech service busy. Try again shortly.',
    SpeechStatus.error => 'Recognition failed. Try again or type below.',
    SpeechStatus.timeout => 'Recognition timed out. Try again or type below.',
    SpeechStatus.interrupted =>
      'Session interrupted. Check availability to try again.',
    SpeechStatus.noMatch => 'No speech recognized. Try again or type below.',
  };

  @override
  Widget build(BuildContext context) {
    final listening = status == SpeechStatus.listening;
    final waiting =
        status == SpeechStatus.checking ||
        status == SpeechStatus.starting ||
        status == SpeechStatus.stopping ||
        prompting;
    final review = status == SpeechStatus.awaitingReview;
    final needPermission = status == SpeechStatus.permissionDenied && !blocked;
    final ready = status == SpeechStatus.available;
    final label = prompting
        ? 'Waiting for permission'
        : listening
        ? 'Stop listening'
        : ready
        ? 'Start listening'
        : needPermission
        ? 'Allow microphone'
        : 'Check again';
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF193B5D), voiceNavy],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
        child: Column(
          children: [
            const Text(
              'Speech language',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final choice in SpeechLanguage.values)
                  Semantics(
                    selected: choice == language,
                    child: TextButton(
                      key: ValueKey(choice.tag),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(64, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        backgroundColor: choice == language
                            ? voiceGold
                            : const Color(0xFF284867),
                        foregroundColor: choice == language
                            ? voiceNavy
                            : Colors.white,
                        disabledForegroundColor: choice == language
                            ? voiceNavy
                            : Colors.white,
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: onLanguage == null
                          ? null
                          : () => onLanguage!(choice),
                      child: Text(choice.label),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (!review && !waiting)
              Semantics(
                button: true,
                label: PracticeLabels.of(context, label),
                onTap: onAction,
                enabled: onAction != null,
                child: ExcludeSemantics(
                  child: InkWell(
                    key: const ValueKey('mic'),
                    onTap: onAction,
                    borderRadius: BorderRadius.circular(30),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Flexible(child: _Wave()),
                            Container(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: voiceGold),
                              ),
                              child: CircleAvatar(
                                radius: 32,
                                backgroundColor: listening
                                    ? Colors.white
                                    : voiceGold,
                                child: Icon(
                                  listening
                                      ? Icons.stop_rounded
                                      : ready || needPermission
                                      ? Icons.mic_rounded
                                      : Icons.refresh_rounded,
                                  size: 36,
                                  color: listening
                                      ? const Color(0xFFAA2828)
                                      : voiceNavy,
                                ),
                              ),
                            ),
                            const Flexible(child: _Wave()),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          PracticeLabels.of(context, label),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (waiting)
              const Icon(
                Icons.hourglass_top_rounded,
                color: voiceGold,
                size: 32,
              ),
            const SizedBox(height: 6),
            Semantics(
              liveRegion: true,
              child: Text(
                PracticeLabels.of(
                  context,
                  prompting ? 'Waiting for permission…' : _message,
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFE0EAF4), height: 1.4),
              ),
            ),
            if (partial.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  partial,
                  key: const ValueKey('partial'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    height: 1.4,
                  ),
                ),
              ),
            if (listening || review || (waiting && !prompting))
              TextButton(
                key: const ValueKey('cancelSpeech'),
                onPressed: onCancel,
                style: TextButton.styleFrom(
                  foregroundColor: voiceGold,
                  minimumSize: const Size(80, 48),
                ),
                child: Text(review ? 'Discard transcript' : 'Cancel'),
              ),
            if (needPermission && !prompting)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'VakilDesk uses the microphone only after you tap Start listening. It requests on-device recognition and saves no audio.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFFE0EAF4), height: 1.4),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Decorative waveform. No audio samples or microphone levels are collected.
class _Wave extends StatelessWidget {
  const _Wave();
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final height in <double>[5, 12, 22, 14, 30, 18, 8, 16, 6])
          Container(
            width: 3,
            height: height,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: voiceGold,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    ),
  );
}
