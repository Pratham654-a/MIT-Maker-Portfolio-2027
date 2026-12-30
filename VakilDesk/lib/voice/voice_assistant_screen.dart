import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../reminder_scheduling.dart';
import '../settings_service.dart';
import 'speech_recognition_service.dart';
import 'vakildesk_voice_service.dart';
import 'voice_capture_panel.dart';
import 'voice_results.dart';

final voiceRouteObserver = RouteObserver<PageRoute<dynamic>>();

class VoiceAssistantScreen extends StatefulWidget {
  const VoiceAssistantScreen({super.key, this.commands, this.settingsService});
  final VakilDeskVoiceService? commands;
  final SettingsService? settingsService;

  @override
  State<VoiceAssistantScreen> createState() => _VoiceAssistantScreenState();
}

class _VoiceAssistantScreenState extends State<VoiceAssistantScreen>
    with WidgetsBindingObserver, RouteAware {
  late final _commands = widget.commands ?? VakilDeskVoiceService.local();
  late final SpeechRecognitionService _speech;
  final _editor = TextEditingController();
  final _response = GlobalKey();
  final _input = GlobalKey();
  PageRoute<dynamic>? _route;
  Timer? _expiry;
  SpeechLanguage _language = SpeechLanguage.english;
  SpeechStatus _availability = SpeechStatus.idle;
  Transcript? _draft;
  VoiceResult? _result;
  String? _notice;
  int _generation = 0;
  int _editorSession = 0;
  bool _blocked = false;
  bool _busy = false;
  bool _prompting = false;
  bool _hidden = false;
  bool _closed = false;

  bool get _visible =>
      mounted &&
      !_hidden &&
      !_closed &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool get _capturing => const {
    SpeechStatus.starting,
    SpeechStatus.listening,
    SpeechStatus.stopping,
  }.contains(_speech.status);

  @override
  void initState() {
    super.initState();
    _speech = AndroidSpeechService(_commands)..addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_visible && _generation == 0) _check();
    });
    unawaited(_loadPreferredLanguage());
  }

  Future<void> _loadPreferredLanguage() async {
    try {
      final settings =
          await (widget.settingsService ?? SettingsService.instance).load();
      if (!mounted ||
          _closed ||
          _capturing ||
          _prompting ||
          _busy ||
          _generation > 1 ||
          _editor.text.isNotEmpty ||
          _result != null) {
        return;
      }
      final tag = settings.preferredVoiceLanguage;
      final match = SpeechLanguage.values
          .where((language) => language.tag == tag)
          .toList();
      if (match.isEmpty || match.first == _language) return;
      setState(() => _language = match.first);
      if (_visible) await _check();
    } catch (_) {
      // English remains the default when preferences are unavailable.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      voiceRouteObserver.unsubscribe(this);
      _route = route;
      voiceRouteObserver.subscribe(this, route);
    }
  }

  void _invalidate() {
    _generation++;
    _expiry?.cancel();
    _commands.cancel();
    _result = null;
    _notice = null;
    _busy = false;
  }

  void _clear({String? message}) {
    _invalidate();
    // Discard the previous EditableText undo stack as well as visible text.
    _editorSession++;
    if (_availability == SpeechStatus.checking) {
      _availability = SpeechStatus.idle;
    }
    _draft = null;
    _editor.clear();
    _speech.cancel();
    if (mounted && !_closed) setState(() => _notice = message);
  }

  void _hide() {
    _hidden = true;
    _availability = SpeechStatus.idle;
    _clear();
  }

  @override
  void didPushNext() => _hide();

  @override
  void didPopNext() {
    _hidden = false;
    if (_visible) _check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_closed) return;
    if (state != AppLifecycleState.resumed) {
      _clear();
      _availability = SpeechStatus.idle;
    } else if (_visible && !_prompting) {
      _check();
    }
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    _invalidate();
    voiceRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _speech.removeListener(_changed);
    _speech.dispose();
    _editor.clear();
    _draft = null;
  }

  @override
  void dispose() {
    _close();
    _editor.dispose();
    super.dispose();
  }

  void _reveal(GlobalKey key) {
    final id = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key.currentContext;
      if (_visible && id == _generation && target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 0.08,
          duration: const Duration(milliseconds: 200),
        );
      }
    });
  }

  void _changed() {
    if (!_visible) return;
    final draft = _speech.transcript;
    if (draft != null && !identical(draft, _draft)) {
      _draft = draft;
      _editor.text = draft.text;
      _reveal(_input);
    }
    if (_speech.status == SpeechStatus.permissionDenied) {
      _availability = SpeechStatus.permissionDenied;
    }
    setState(() {});
  }

  Future<void> _check({bool request = false}) async {
    if (!_visible || _prompting || _busy) return;
    _invalidate();
    _speech.cancel();
    final id = _generation;
    setState(() {
      _prompting = request;
      _availability = SpeechStatus.checking;
    });
    final permission = await _speech.permission(request: request);
    if (!mounted || _closed) return;
    setState(() => _prompting = false);
    // The Android permission sheet may temporarily remove focus.
    if (!_visible) return;
    if (id != _generation) {
      if (request &&
          _availability == SpeechStatus.idle &&
          _editor.text.isEmpty &&
          !_busy) {
        await _check();
      }
      return;
    }
    _blocked = permission == MicrophonePermission.blocked;
    if (permission != MicrophonePermission.granted) {
      setState(
        () => _availability = permission == MicrophonePermission.unavailable
            ? SpeechStatus.unavailable
            : SpeechStatus.permissionDenied,
      );
      return;
    }
    final status = await _speech.availability(_language);
    if (_visible && id == _generation) setState(() => _availability = status);
  }

  SpeechStatus get _status =>
      _speech.status == SpeechStatus.idle ? _availability : _speech.status;

  void _microphone() {
    if (!_visible || _busy || _prompting) return;
    FocusScope.of(context).unfocus();
    if (_speech.status == SpeechStatus.listening) {
      _speech.stop();
    } else if (_status == SpeechStatus.available) {
      _clear();
      _speech.start(_language);
    } else {
      _check(request: _status == SpeechStatus.permissionDenied && !_blocked);
    }
  }

  void _edit(String value) {
    if (_result != null ||
        _notice != null ||
        _capturing ||
        _status == SpeechStatus.checking) {
      _invalidate();
      if (_status == SpeechStatus.checking) _availability = SpeechStatus.idle;
      _speech.cancel();
    }
    setState(() {});
  }

  void _example(String text) {
    if (!_visible || _busy) return;
    _clear();
    _editor.text = text;
    _reveal(_input);
  }

  Future<void> _submit() async {
    final text = _editor.text.trim();
    if (!_visible || _busy || text.isEmpty || _capturing) return;
    FocusScope.of(context).unfocus();
    final draft = _draft;
    _draft = null;
    _invalidate();
    final id = _generation;
    if (_availability == SpeechStatus.checking) {
      _availability = SpeechStatus.idle;
    }
    setState(() => _busy = true);
    try {
      final result = draft != null && draft.text == text
          ? await _speech.submitReviewed(draft)
          : await _speech.submitTyped(text);
      if (!_visible || id != _generation) return;
      _result = result;
      if (result is TaskReview) {
        final challenge = result.challenge;
        _expiry = Timer(
          challenge.expiresAt.difference(challenge.createdAt),
          () {
            if (mounted && identical(_result, result)) {
              _clear(message: _expired);
            }
          },
        );
      }
      setState(() => _busy = false);
      _reveal(_response);
    } catch (_) {
      if (_visible && id == _generation) {
        _clear(message: 'Could not review this command. Please try again.');
      }
    }
  }

  static const _expired = 'Review expired. Submit the command again.';

  Future<void> _confirm(TaskReview task) async {
    if (!_visible || _busy || !identical(task, _result)) return;
    _expiry?.cancel();
    final id = ++_generation;
    setState(() {
      _result = null;
      _busy = true;
    });
    String message;
    try {
      // This action is reachable only from the separate review button.
      final decision = await _commands.confirm(
        task,
        token: task.challenge.token,
        reply: 'confirm',
      );
      if (decision == TaskDecision.created) {
        await safeSyncLocalReminders();
      }
      message = switch (decision) {
        TaskDecision.created => 'Task created.',
        TaskDecision.expired => _expired,
        TaskDecision.caseChanged => 'Case changed. Review the command again.',
        TaskDecision.denied => 'Confirmation denied. Review the command again.',
      };
    } catch (_) {
      message =
          'Could not verify creation. Check Task Manager before retrying.';
    }
    if (_visible && id == _generation) {
      _clear(message: message);
      _reveal(_response);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final active = _busy || _prompting;
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'Voice Assistant',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          foregroundColor: Colors.white,
          backgroundColor: voiceNavy,
          actions: [
            IconButton(
              tooltip: 'Clear session',
              onPressed: _busy ? null : () => _clear(),
              icon: const Icon(Icons.restart_alt_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    VoiceCapturePanel(
                      status: _status,
                      language: _language,
                      partial: _speech.partial,
                      blocked: _blocked,
                      prompting: _prompting,
                      onAction: active ? null : _microphone,
                      onLanguage: active
                          ? null
                          : (choice) {
                              if (choice == _language) return;
                              _clear();
                              _language = choice;
                              _check();
                            },
                      onCancel: () => _clear(),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      key: _input,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFDDE4ED)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              _draft == null
                                  ? 'Type a command'
                                  : 'Review transcription',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: voiceNavy,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          KeyedSubtree(
                            key: ValueKey(_editorSession),
                            child: TextField(
                              key: const ValueKey('command'),
                              controller: _editor,
                              enabled: !_busy,
                              minLines: 2,
                              maxLines: 5,
                              autocorrect: false,
                              enableSuggestions: false,
                              enableIMEPersonalizedLearning: false,
                              onChanged: _edit,
                              decoration: InputDecoration(
                                hintText: 'Enter a command',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                suffixIcon: _editor.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Clear command',
                                        icon: const Icon(Icons.clear),
                                        onPressed: () => _clear(),
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            key: const ValueKey('submit'),
                            style: FilledButton.styleFrom(
                              backgroundColor: voiceNavy,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(48, 50),
                            ),
                            onPressed:
                                _busy ||
                                    _editor.text.trim().isEmpty ||
                                    _capturing
                                ? null
                                : _submit,
                            child: Text(
                              _busy
                                  ? 'Working…'
                                  : _draft == null
                                  ? 'Submit command'
                                  : 'Submit reviewed command',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          if (_draft != null)
                            TextButton(
                              onPressed: () => _clear(),
                              child: const Text('Discard changes'),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Column(
                      key: _response,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_notice != null)
                          Semantics(
                            liveRegion: true,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: Text(
                                _notice!,
                                style: const TextStyle(
                                  color: voiceNavy,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        if (result != null)
                          VoiceResults(
                            key: ObjectKey(result),
                            result: result,
                            onConfirm: () {
                              if (result is TaskReview) _confirm(result);
                            },
                            onCancel: () => _clear(message: 'Task cancelled.'),
                            onExample: _example,
                          )
                        else ...[
                          const Text(
                            'Try a command',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: voiceNavy,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Choose an example to edit before submitting.',
                            style: TextStyle(color: Color(0xFF475970)),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final text in [
                                ..._language.examples,
                                '/help',
                              ])
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                    foregroundColor: voiceNavy,
                                    backgroundColor: Colors.white,
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () => _example(text),
                                  child: Text(text),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
