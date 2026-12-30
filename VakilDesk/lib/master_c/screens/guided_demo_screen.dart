import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app_config.dart';
import '../../judicial_search_screen.dart';
import '../../judicial_twin_service.dart';
import '../data/workspace_snapshot.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';
import 'case_detail_screen.dart';

const guidedDemoSteps = [
  (
    title: 'Start with fictional records',
    detail:
        'Create or review the two synthetic matters: Aarav Test (104/2026) and Meera Demo (205/2026). Nothing is downloaded.',
  ),
  (
    title: 'Open Judicial search',
    detail:
        'Search the synthetic register for 104/2026. The register contains several records that intentionally share a number or year.',
  ),
  (
    title: 'Inspect before linking',
    detail:
        'Choose a candidate and select “Inspect and link”. Linking is a separate confirmation and never changes a hearing date.',
  ),
  (
    title: 'Confirm the synthetic link',
    detail:
        'The link is stored in the local Digital Twin. No source record or local client detail is overwritten by linking.',
  ),
  (
    title: 'Refresh the simulated source',
    detail:
        'The synthetic provider proposes a changed date. A same-day clash with 205/2026 is surfaced as a potential conflict because local times are not stored.',
  ),
  (
    title: 'Record a reasoned decision',
    detail:
        'Approve or reject the proposal with a reason. Approval updates the local hearing date only after confirmation and writes audit history.',
  ),
  (
    title: 'Compare workload policies',
    detail:
        'Open the workflow simulation lab to compare deterministic fictional policies. It reads no case records and makes no predictions about real courts.',
  ),
  (
    title: 'Inspect provenance',
    detail:
        'Open the Twin timeline and reconciliation history to see the checked source, review state and applied change.',
  ),
];

class GuidedDemoScreen extends StatefulWidget {
  const GuidedDemoScreen({
    super.key,
    this.service = const WorkspaceDataService(),
    this.workspaceFactory,
  });

  final WorkspaceDataService service;
  final JudicialWorkspace Function()? workspaceFactory;

  @override
  State<GuidedDemoScreen> createState() => _GuidedDemoScreenState();
}

class _GuidedDemoScreenState extends State<GuidedDemoScreen> {
  WorkspaceSnapshot? _snapshot;
  bool _loading = true;
  bool _creating = false;
  String? _notice;
  VdTone _noticeTone = VdTone.primary;
  int _generation = 0;

  bool get _eligible =>
      AppConfig.initialized &&
      AppConfig.current.isEvaluation &&
      AppConfig.current.databaseName == AppConfig.evaluationDatabaseName;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
    });
    try {
      final snapshot = await widget.service.load();
      if (!mounted || generation != _generation) return;
      setState(() {
        _snapshot = snapshot;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
      });
    }
  }

  bool get _hasDemoRecords {
    final snapshot = _snapshot;
    if (snapshot == null) return false;
    final numbers = snapshot.cases
        .map((row) => row['caseNumber']?.toString().trim())
        .whereType<String>()
        .toSet();
    return numbers.contains('104/2026') && numbers.contains('205/2026');
  }

  int? _caseIdFor(String number) {
    final snapshot = _snapshot;
    if (snapshot == null) return null;
    for (final row in snapshot.cases) {
      if (row['caseNumber']?.toString().trim() == number &&
          row['id'] is int) {
        return row['id'] as int;
      }
    }
    return null;
  }

  Future<void> _createDemo() async {
    if (_creating) return;
    if (!_eligible) {
      setState(() {
        _notice =
            'The guided demo is available only in the evaluation build with the synthetic database. No records were changed.';
        _noticeTone = VdTone.warning;
      });
      return;
    }
    final confirmed = await showVdConfirmation(
      context,
      title: 'Create fictional records?',
      message:
          'Add Aarav Test (104/2026) and Meera Demo (205/2026) to this evaluation database only. Existing records are never replaced, and overlapping demo names cause the action to stop safely.',
      confirmLabel: 'Create records',
      cancelLabel: 'Cancel',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _creating = true;
      _notice = null;
    });
    try {
      final workspace =
          widget.workspaceFactory?.call() ?? JudicialWorkspace();
      await workspace.createDemo();
      if (!mounted) return;
      setState(() {
        _creating = false;
        _notice = 'Two fictional demo cases are ready in the evaluation workspace.';
        _noticeTone = VdTone.success;
      });
      await _load();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _notice =
            'Demo records could not be created. They may already exist, overlap existing names, or this workspace is not the isolated evaluation database. No existing record was replaced.';
        _noticeTone = VdTone.error;
      });
    }
  }

  void _openSearch() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const JudicialSearchScreen()),
    ).then((_) {
      if (mounted) unawaited(_load());
    });
  }

  void _openCase(String number) {
    final id = _caseIdFor(number);
    if (id == null) return;
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => CaseDetailScreen(caseId: id)),
    ).then((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasDemo = _hasDemoRecords;
    return Scaffold(
      appBar: AppBar(title: const Text('Guided fictional demo')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: VdColors.lavenderSoft,
                borderRadius: BorderRadius.circular(VdRadii.cardLarge),
                border: Border.all(color: const Color(0xFFDCD3FF)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: VdColors.primary,
                      borderRadius: BorderRadius.circular(VdRadii.pill),
                    ),
                    child: const Text(
                      'EVALUATION BUILD — SYNTHETIC DATA ONLY',
                      style: TextStyle(
                        color: VdColors.onPrimary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'A guided tour of the legal intelligence workspace',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Follow eight steps with two fictional matters. Every name, court and date is synthetic and stored only on this device.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  const Row(
                    children: [
                      Icon(
                        Icons.wifi_off_rounded,
                        size: 16,
                        color: VdColors.deep,
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'No internet, live court service or real client record is used.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: VdColors.deep,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_notice != null) ...[
              const SizedBox(height: 12),
              VdInfoBanner(message: _notice!, tone: _noticeTone),
            ],
            if (!_eligible) ...[
              const SizedBox(height: 12),
              const VdInfoBanner(
                title: 'Evaluation-only guide',
                message:
                    'Creating demo records is disabled outside the evaluation build and synthetic evaluation database. You can still read the walkthrough.',
                tone: VdTone.warning,
                icon: Icons.lock_outline_rounded,
              ),
            ],
            const SizedBox(height: 18),
            VdSectionHeader(
              title: 'Fictional records',
              subtitle: _loading
                  ? 'Checking the local workspace…'
                  : hasDemo
                  ? 'Both synthetic demo matters are present'
                  : 'Not created yet',
            ),
            const _DemoRecordCard(
              name: 'Aarav Test',
              caseNumber: '104/2026',
              court: 'Dhule District Court (Test)',
              email: 'aarav@example.com',
              note: 'Primary synthetic client and case for link/conflict steps.',
            ),
            const SizedBox(height: 10),
            const _DemoRecordCard(
              name: 'Meera Demo',
              caseNumber: '205/2026',
              court: 'Synthetic Civil Court',
              email: 'meera@example.com',
              note: 'Second synthetic matter used to demonstrate a potential same-day clash.',
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const ValueKey('createDemoRecords'),
                  onPressed: _eligible && !_creating ? _createDemo : null,
                  icon: _creating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: VdColors.onPrimary,
                          ),
                        )
                      : const Icon(Icons.add_circle_outline_rounded, size: 18),
                  label: Text(
                    _creating
                        ? 'Creating…'
                        : hasDemo
                        ? 'Add demo records again'
                        : 'Create demo records',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _openSearch,
                  icon: const Icon(Icons.manage_search_rounded, size: 18),
                  label: const Text('Open Judicial search'),
                ),
              ],
            ),
            if (hasDemo) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_caseIdFor('104/2026') != null)
                    OutlinedButton(
                      onPressed: () => _openCase('104/2026'),
                      child: const Text('Open 104/2026'),
                    ),
                  if (_caseIdFor('205/2026') != null)
                    OutlinedButton(
                      onPressed: () => _openCase('205/2026'),
                      child: const Text('Open 205/2026'),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            VdSectionHeader(
              title: 'Walkthrough',
              subtitle: 'Deterministic, synthetic-only steps',
            ),
            for (var i = 0; i < guidedDemoSteps.length; i++) ...[
              VdCard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: VdColors.lavender,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${i + 1}',
                        style: const TextStyle(
                          color: VdColors.deep,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            guidedDemoSteps[i].title,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: VdColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            guidedDemoSteps[i].detail,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: VdColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 10),
            const VdInfoBanner(
              title: 'Isolation guarantees',
              message:
                  'Demo seeding is refused in production, refused when the database is not the synthetic evaluation file, and rolls back if either demo client name already exists. It never deletes or overwrites existing records.',
              icon: Icons.verified_user_outlined,
            ),
          ],
        ),
      ),
    );
  }
}

class _DemoRecordCard extends StatelessWidget {
  const _DemoRecordCard({
    required this.name,
    required this.caseNumber,
    required this.court,
    required this.email,
    required this.note,
  });

  final String name;
  final String caseNumber;
  final String court;
  final String email;
  final String note;

  @override
  Widget build(BuildContext context) {
    return VdCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: VdColors.lavender,
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.person_outline_rounded,
              color: VdColors.primary,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const VdStatusBadge(
                      label: 'Synthetic',
                      tone: VdTone.primary,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '$caseNumber · $court',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: VdColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$email · $note',
                  style: const TextStyle(
                    fontSize: 12,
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
