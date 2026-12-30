import '../labels.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../reminder_scheduling.dart';
import '../../voice/vakildesk_voice_service.dart';
import '../../voice/voice_assistant_screen.dart';
import '../../voice/voice_results.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';

const assistantExamples = [
  '/hearing today',
  '/tasks pending',
  '/payments',
  '/hearing tomorrow',
  '/tasks overdue',
  '/tasks upcoming',
  '/help',
];

/// Ask VakilDesk (module C3): a transparent local command surface. It uses the
/// existing deterministic rule engine only; there is no generative model,
/// network call or automatic mutation. Task creation always requires a
/// separate confirmed review.
class AskVakilDeskTab extends StatefulWidget {
  const AskVakilDeskTab({super.key, this.commands});

  final VakilDeskVoiceService? commands;

  @override
  State<AskVakilDeskTab> createState() => _AskVakilDeskTabState();
}

class _AskVakilDeskTabState extends State<AskVakilDeskTab>
    with WidgetsBindingObserver {
  late final VakilDeskVoiceService _commands =
      widget.commands ?? VakilDeskVoiceService.local();
  final _editor = TextEditingController();
  VoiceResult? _result;
  String? _notice;
  VdTone _noticeTone = VdTone.primary;
  String? _lastPrompt;
  bool _busy = false;
  Timer? _expiry;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed || !mounted) return;
    // Invalidate pending reviews and prevent late responses resurfacing after resume.
    _expiry?.cancel();
    _commands.cancel();
    _generation++;
    _editor.clear();
    setState(() {
      _result = null;
      _lastPrompt = null;
      _notice = null;
      _busy = false;
    });
  }

  void _edited(String value) {
    if (_result is TaskReview && value.trim() != _lastPrompt) {
      _cancelReview();
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiry?.cancel();
    _generation++;
    _commands.cancel();
    _editor.dispose();
    super.dispose();
  }

  Future<void> _submit([String? preset]) async {
    if (_busy) return;
    final text = (preset ?? _editor.text).trim();
    if (text.isEmpty) return;
    if (preset != null) _editor.text = preset;
    FocusScope.of(context).unfocus();
    _expiry?.cancel();
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _notice = null;
      _result = null;
      _lastPrompt = text;
    });
    try {
      final result = await _commands.review(text);
      if (!mounted || generation != _generation) return;
      setState(() {
        _result = result;
        _busy = false;
      });
      if (result is TaskReview) {
        final remaining = result.challenge.expiresAt.difference(
          result.challenge.createdAt,
        );
        _expiry = Timer(remaining, () {
          if (!mounted || generation != _generation) return;
          if (identical(_result, result)) {
            setState(() {
              _result = null;
              _notice = 'Review expired. Submit the command again.';
              _noticeTone = VdTone.warning;
            });
          }
        });
      }
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _busy = false;
        _result = null;
        _notice = 'Could not review this command locally. Check the wording and try again.';
        _noticeTone = VdTone.error;
      });
    }
  }

  Future<void> _confirm(TaskReview task) async {
    if (_busy || !identical(task, _result)) return;
    _expiry?.cancel();
    final generation = ++_generation;
    setState(() {
      _result = null;
      _busy = true;
      _notice = null;
    });
    String message;
    var tone = VdTone.success;
    try {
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
        TaskDecision.expired => 'Review expired. Submit the command again.',
        TaskDecision.caseChanged =>
          'Case changed. Review the command again before creating a task.',
        TaskDecision.denied => 'Confirmation denied. Review the command again.',
      };
      if (decision != TaskDecision.created) tone = VdTone.warning;
    } catch (_) {
      message =
          'Could not verify task creation. Check Task Manager before retrying.';
      tone = VdTone.error;
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _busy = false;
      _notice = message;
      _noticeTone = tone;
      _lastPrompt = null;
    });
    if (tone == VdTone.success) _editor.clear();
  }

  void _cancelReview() {
    _expiry?.cancel();
    _generation++;
    _commands.cancel();
    setState(() {
      _result = null;
      _busy = false;
      _notice = 'Task cancelled.';
      _noticeTone = VdTone.neutral;
      _lastPrompt = null;
    });
  }

  void _useExample(String text) {
    if (_busy) return;
    _expiry?.cancel();
    _commands.cancel();
    setState(() {
      _editor.text = text;
      _result = null;
      _notice = null;
    });
  }

  void _openMicrophone() {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (_result is TaskReview) _cancelReview();
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const VoiceAssistantScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      key: const PageStorageKey('master_c_assistant_tab'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFECE5FF), Color(0xFFF6F3FF)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(VdRadii.cardLarge),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          color: VdColors.deep,
                          size: 19,
                        ),
                        SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            PracticeLabels.of(context, 'Ask VakilDesk'),
                            style: TextStyle(
                              color: VdColors.deep,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      PracticeLabels.of(
                        context,
                        'Search local records or draft a task. You confirm before anything is saved.',
                      ),
                      style: const TextStyle(
                        color: VdColors.textSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x33FFFFFF),
                        borderRadius: BorderRadius.circular(VdRadii.pill),
                      ),
                      child: Text(
                        PracticeLabels.of(
                          context,
                          'Offline · no generative AI · no legal advice',
                        ),
                        style: const TextStyle(
                          color: VdColors.deep,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_notice != null) ...[
          VdInfoBanner(
            key: ValueKey('assistantNotice:$_notice'),
            message: PracticeLabels.of(context, _notice!),
            tone: _noticeTone,
            icon: switch (_noticeTone) {
              VdTone.success => Icons.check_circle_outline_rounded,
              VdTone.error => Icons.error_outline_rounded,
              VdTone.warning => Icons.schedule_rounded,
              _ => Icons.info_outline_rounded,
            },
          ),
          const SizedBox(height: 12),
        ],
        VdCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  PracticeLabels.of(context, 'Type a command'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('assistantCommand'),
                controller: _editor,
                enabled: !_busy,
                minLines: 2,
                maxLines: 4,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onChanged: _edited,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  hintText: PracticeLabels.of(
                    context,
                    'For example: /hearing today',
                  ),
                  hintMaxLines: 2,
                  suffixIcon: _editor.text.isEmpty || _busy
                      ? null
                      : IconButton(
                          tooltip: PracticeLabels.of(context, 'Clear command'),
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _editor.clear();
                            _edited('');
                          },
                        ),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const ValueKey('assistantSubmit'),
                onPressed: _busy || _editor.text.trim().isEmpty
                    ? null
                    : _submit,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: VdColors.deep,
                        ),
                      )
                    : const Icon(Icons.send_rounded, size: 18),
                label: Text(
                  _busy
                      ? PracticeLabels.of(context, 'Reviewing…')
                      : PracticeLabels.of(context, 'Review command'),
                ),
              ),
              const SizedBox(height: 8),
              Tooltip(
                message: PracticeLabels.of(
                  context,
                  'Open microphone assistant',
                ),
                child: OutlinedButton.icon(
                  key: const ValueKey('assistantMicrophone'),
                  onPressed: _busy ? null : _openMicrophone,
                  icon: const Icon(Icons.mic_none_rounded, size: 19),
                  label: Text(PracticeLabels.of(context, 'Microphone input')),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (result == null) ...[
          Text(
            PracticeLabels.of(context, 'Choose a command to edit'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final example in assistantExamples)
                ActionChip(
                  label: Text(example),
                  onPressed: _busy ? null : () => _useExample(example),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        if (result != null) ...[
          if (_lastPrompt != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Command: $_lastPrompt',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: VdColors.textSecondary,
                ),
              ),
            ),
          if (result is TaskReview)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: VdStatusBadge(
                label: PracticeLabels.of(context, 'Awaiting confirmation'),
                icon: Icons.pending_actions,
                tone: VdTone.warning,
              ),
            ),
          VoiceResults(
            key: ObjectKey(result),
            result: result,
            onConfirm: () {
              if (result is TaskReview) _confirm(result);
            },
            onCancel: _cancelReview,
            onExample: _useExample,
          ),
        ] else
          VdCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.tips_and_updates_outlined,
                      size: 19,
                      color: VdColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'What this assistant can do',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const _CapabilityLine(
                  icon: Icons.event_available_rounded,
                  title: 'Hearings',
                  detail: 'Lists today, tomorrow, week or upcoming dates from local records.',
                ),
                const _CapabilityLine(
                  icon: Icons.task_alt_rounded,
                  title: 'Tasks',
                  detail: 'Shows pending items. Creating a task always opens a review with a confirmation button and expiry.',
                ),
                const _CapabilityLine(
                  icon: Icons.account_balance_wallet_rounded,
                  title: 'Payments',
                  detail: 'Summarises billed, received and outstanding fee balances.',
                ),
                const _CapabilityLine(
                  icon: Icons.search_rounded,
                  title: 'Case lookup',
                  detail: 'Finds a case by full stored number. Ask for /help to see every supported typed command.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'It cannot give legal advice, draft arguments, predict judges or call a live court service. Microphone dictation opens the separate on-device voice assistant.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: VdColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CapabilityLine extends StatelessWidget {
  const _CapabilityLine({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: VdColors.lavender,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: VdColors.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: VdColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  detail,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: VdColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
