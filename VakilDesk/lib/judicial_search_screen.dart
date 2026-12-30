import 'master_c/labels.dart';

import 'package:material_ui/material_ui.dart';

import 'ecourts/services/case_directory.dart';
import 'judicial_twin_dashboard_screen.dart';
import 'judicial_twin_service.dart';
import 'reminder_scheduling.dart';
import 'master_c/widgets/hearing_comparison.dart';
import 'master_c/widgets/vd_widgets.dart';
import 'workflow_lab_screen.dart';

class JudicialSearchScreen extends StatefulWidget {
  const JudicialSearchScreen({super.key});
  @override
  State<JudicialSearchScreen> createState() => _SearchState();
}

class _SearchState extends State<JudicialSearchScreen> {
  final workspace = JudicialWorkspace();
  final input = TextEditingController();
  final region = TextEditingController();
  final court = TextEditingController();
  List<CaseRow> local = [];
  Matches? results;
  String? notice, recentId;
  String searched = '';
  bool busy = false;
  @override
  void dispose() {
    input.dispose();
    region.dispose();
    court.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await action();
    } catch (_) {
      notice = 'Unable to complete this action. Check for existing records or a changed link, then search again.';
      results = null;
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> search() async {
    FocusScope.of(context).unfocus();
    searched = input.text;
    results = workspace.directory.search(
      searched,
      jurisdiction: region.text,
      court: court.text,
      preferredId: recentId,
    );
    local = await workspace.localCases();
  }

  Future<bool> confirm(String title, String message, String label) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(message)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(PracticeLabels.of(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(label),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> seed() async {
    if (!await confirm(
          'Create fictional records?',
          'Add Aarav Test and Meera Demo with cases 104/2026 and 205/2026 in this evaluation database. Existing records will never be replaced.',
          'Create records',
        ) ||
        !mounted) {
      return;
    }
    await workspace.createDemo();
    if (!mounted) return;
    input.text = '104/2026';
    region.clear();
    court.clear();
    await search();
    notice = 'Two fictional cases added. Inspect a candidate before linking.';
  }

  Future<void> open(RegistryCase c, CaseRow row) async {
    final id = row['id'] as int;
    if (row['externalCaseId'] == null) {
      if (!await confirm(
            'Confirm synthetic link',
            'Local record #$id · ${row['caseNumber']} · ${row['clientName']}\n${row['courtName']}\nHearing ${row['hearingDate'] ?? 'unknown'}\n\nSelected source\n${c.type} ${c.number} · ${c.party}\n${c.court} · ${c.id}\n\nThis links the record only. Hearing changes require a separate decision.',
            'Confirm link',
          ) ||
          !mounted) {
        return;
      }
      await workspace.link(id, c);
    }
    if (!mounted) return;
    recentId = c.id;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => JudicialReviewScreen(caseId: id, workspace: workspace),
      ),
    );
    if (mounted) await search();
  }

  Widget candidate(RegistryCase c) {
    final linked = local.where((row) => row['externalCaseId'] == c.id);
    final matching = (linked.isEmpty ? local : linked)
        .where(
          (row) =>
              (row['externalCaseId'] == null ||
                  workspace.belongsToRegister(row)) &&
              [MatchState.verified, MatchState.strong].contains(
                c.compare(row, linked: row['externalCaseId'] as String?),
              ),
        )
        .toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${c.type} ${c.number} · ${c.party}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('${c.court} · ${c.jurisdiction}'),
            SelectableText(c.id),
            if (c.id == recentId) const Text('Recently opened in this session'),
            if (linked.isNotEmpty && matching.isEmpty)
              const Text(
                'This ID already has a different provider or conflicting local details. Inspect the original Twin before proceeding.',
              )
            else if (matching.isEmpty)
              const Text(
                'No eligible local match. Check year, court, party and existing links.',
              ),
            for (final row in matching) ...[
              const Divider(),
              Text(
                'Local #${row['id']} · ${row['hearingDate'] ?? 'No hearing'}',
              ),
              Text(
                row['externalCaseId'] == null
                    ? 'Number, year, court and party match. Confirmation required.'
                    : 'Linked identifier and local details match.',
              ),
              FilledButton(
                onPressed: busy ? null : () => run(() => open(c, row)),
                child: Text(
                  row['externalCaseId'] == null
                      ? 'Inspect and link'
                      : 'Open Digital Twin',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Judicial search')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Synthetic register · Offline evaluation',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const Text('Fictional cases only. No official court data.'),
          LabButton(enabled: !busy),
          OutlinedButton(
            onPressed: busy ? null : () => run(seed),
            child: const Text('Add demonstration cases'),
          ),
          TextField(
            controller: input,
            enabled: !busy,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Case number',
              hintText: '104, 104/2026 or RCC 104/2026',
            ),
            onChanged: (_) => setState(() => results = null),
            onSubmitted: (_) => run(search),
          ),
          ExpansionTile(
            title: const Text('Optional court and jurisdiction'),
            children: [
              TextField(
                controller: region,
                enabled: !busy,
                decoration: const InputDecoration(labelText: 'Jurisdiction'),
                onChanged: (_) => setState(() => results = null),
              ),
              TextField(
                controller: court,
                enabled: !busy,
                decoration: const InputDecoration(labelText: 'Court name'),
                onChanged: (_) => setState(() => results = null),
              ),
            ],
          ),
          FilledButton(
            onPressed: busy ? null : () => run(search),
            child: const Text('Search register'),
          ),
          if (busy) const Text('Waiting for the current action…'),
          if (notice != null) Text(notice!),
          if (results != null) ...[
            Text('“$searched” · ${results!.explanation}'),
            const Text('Order: recent selection, latest year, source ID.'),
            for (final c in results!.candidates) candidate(c),
          ],
        ],
      ),
    ),
  );
}

class JudicialReviewScreen extends StatefulWidget {
  final int caseId;
  final JudicialWorkspace workspace;
  const JudicialReviewScreen({
    super.key,
    required this.caseId,
    required this.workspace,
  });
  @override
  State<JudicialReviewScreen> createState() => _ReviewState();
}

class _ReviewState extends State<JudicialReviewScreen> {
  TwinReview? review;
  bool busy = false;
  String? notice;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({
    bool refresh = false,
    ReviewAction? action,
    String reason = '',
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      notice = null;
    });
    var saved = false;
    try {
      if (action != null) {
        await widget.workspace.decide(review!, action, reason);
        saved = true;
        if (action == ReviewAction.approve) {
          final result = await safeSyncLocalReminders();
          if (result == null || result.hasFailures) {
            notice = 'Date saved. Check reminders in Settings.';
          }
        }
      }
      review = refresh
          ? await widget.workspace.refresh(widget.caseId)
          : await widget.workspace.load(widget.caseId);
    } catch (_) {
      review = null;
      notice = saved ? 'Decision saved. Reload history.' : 'Unable to continue. Reload and verify the current case and source.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static const actions = {
    ReviewAction.approve: 'Approve',
    ReviewAction.reject: 'Reject',
    ReviewAction.defer: 'Defer',
  };
  Future<void> decide(ReviewAction action) async {
    final r = review!;
    final form = GlobalKey<FormState>();
    String reason = '';
    String l(String key) => PracticeLabels.of(context, key);
    final consequence = switch (action) {
      ReviewAction.approve =>
        'Only the local hearing date will change. Check reminders afterwards.',
      ReviewAction.reject => 'Keep the local date and close this proposal.',
      ReviewAction.defer => 'Keep the local date and review again later.',
    };
    final value = await showDialog<String>(
      context: context,
      builder: (dialog) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      l('${actions[action]} hearing change?'),
                      style: Theme.of(dialog).textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${r.state.local['caseNumber']} · ${r.state.externalId}',
                    style: Theme.of(dialog).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 12),
                  HearingComparison(
                    local: r.state.local['hearingDate']?.toString(),
                    proposed: r.state.values['nextHearingDate'],
                    source: null,
                  ),
                  const SizedBox(height: 12),
                  Text(l(consequence)),
                  if (r.clashes.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _conflicts(dialog, r),
                  ],
                  const SizedBox(height: 16),
                  ExcludeSemantics(
                    child: Text(
                      l('Decision reason'),
                      style: Theme.of(dialog).textTheme.labelLarge,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Semantics(
                    label: l('Decision reason'),
                    child: TextFormField(
                      maxLength: 240,
                      minLines: 2,
                      maxLines: 4,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(errorMaxLines: 3),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? l('Give a reason')
                          : null,
                      onChanged: (v) => reason = v,
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog),
                        child: Text(l('Cancel')),
                      ),
                      FilledButton(
                        onPressed: () {
                          if (form.currentState!.validate() &&
                              ModalRoute.of(dialog)?.isCurrent == true) {
                            Navigator.pop(dialog, reason);
                          }
                        },
                        child: Text(l('Record decision')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted && value != null) await load(action: action, reason: value);
  }

  Widget _conflicts(BuildContext context, TwinReview r) => VdInfoBanner(
    tone: VdTone.warning,
    icon: Icons.warning_amber_rounded,
    message:
        "${PracticeLabels.of(context, 'Potential same-day conflict with')} ${r.clashes.join(', ')}. ${PracticeLabels.of(context, 'Check times manually.')}",
  );

  @override
  Widget build(BuildContext context) {
    final r = review;
    final s = r?.state;
    String l(String key) => PracticeLabels.of(context, key);
    String when(Object? raw) => PracticeLabels.timestamp(context, raw);
    final changes =
        r?.differences
            .where((d) => d.kind != DifferenceKind.duplicate)
            .toList() ??
        [];
    final current = r?.history
        .where((h) => r.sourceId != null && h['selectedSourceId'] == r.sourceId)
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(l('Judicial Digital Twin')),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (busy) const LinearProgressIndicator(),
                if (notice != null) Text(notice!),
                if (r == null && !busy)
                  TextButton(
                    onPressed: () => load(),
                    child: const Text('Reload'),
                  ),
                if (r != null && s != null) ...[
                  Text(
                    '${s.local['caseNumber']} · ${s.local['clientName']}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '${s.local['courtName']} · ${l(s.local['status'].toString())}',
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (current != null)
                        VdStatusBadge(
                          label: l(current['decisionStatus'].toString()),
                          icon: Icons.history_rounded,
                          tone: VdTone.primary,
                        ),
                      if (r.block == null)
                        VdStatusBadge(
                          label: l('Human review required'),
                          icon: Icons.person_search_outlined,
                          tone: VdTone.primary,
                        ),
                      if (changes.any(
                        (d) =>
                            d.kind == DifferenceKind.changed ||
                            d.kind == DifferenceKind.identity ||
                            d.kind == DifferenceKind.missing,
                      ))
                        VdStatusBadge(
                          label: l('Discrepancy detected'),
                          icon: Icons.warning_amber_rounded,
                          tone: VdTone.warning,
                        ),
                    ],
                  ),
                  if (r.block != null) ...[
                    const SizedBox(height: 8),
                    VdInfoBanner(message: l(r.block!), tone: VdTone.warning),
                  ],
                  const SizedBox(height: 12),
                  VdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (s.lastRetrieved != null) ...[
                          HearingComparison(
                            local: s.local['hearingDate']?.toString(),
                            proposed: s.values['nextHearingDate'],
                            source: null,
                          ),
                          const SizedBox(height: 10),
                        ],
                        Text(
                          '${l('Simulated judicial source')} · ${s.externalId}',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        if (s.lastRetrieved != null)
                          Text('${l('Retrieved')} ${when(s.lastRetrieved)}'),
                        if (r.expires != null)
                          Text('${l('Refresh due')} ${when(r.expires)}'),
                        if (s.metadata['freshness'] != null &&
                            !changes.any((d) => d.kind == DifferenceKind.stale))
                          Text(
                            l(s.metadata['freshness'].toString()),
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        if (s.message.isNotEmpty)
                          Text(
                            l(s.message),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: busy ? null : () => load(refresh: true),
                          icon: const Icon(Icons.refresh),
                          label: Text(l('Refresh simulated source')),
                        ),
                      ],
                    ),
                  ),
                  if (changes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      l('Field review'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    VdCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final d in changes) ...[
                            if (d != changes.first) const Divider(height: 20),
                            Text(
                              l(switch (d.field) {
                                'nextHearingDate' => 'Next hearing',
                                'hearingPurpose' => 'Hearing purpose',
                                'courtroom' => 'Courtroom',
                                'caseNumber' => 'Case number',
                                'courtName' => 'Court',
                                'status' => 'Status',
                                _ => d.field,
                              }),
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                            Text(
                              '${d.current.isEmpty ? l('Missing') : d.current} → ${d.proposed.isEmpty ? l('Missing') : d.proposed}',
                            ),
                            Text(
                              l(d.action),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (r.clashes.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _conflicts(context, r),
                  ],
                  const SizedBox(height: 14),
                  if (r.block == null)
                    Text(
                      l('Review decision'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  const SizedBox(height: 6),
                  if (r.block == null)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final a in actions.entries)
                          OutlinedButton(
                            onPressed: busy ? null : () => decide(a.key),
                            child: Text(l(a.value)),
                          ),
                      ],
                    ),
                  const Divider(height: 28),
                  Text(
                    l('Decision history'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (r.history.isEmpty) Text(l('No decisions recorded.')),
                  for (final h in r.history)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${l(h['decisionStatus'].toString())} · ${h['previousValue']} → ${h['proposedValue']}',
                      ),
                      subtitle: Text(
                        '${h['decisionReason']}\n${l('Reviewed')} ${when(h['reviewedAt'])}\n${l('Source observed')} ${when(h['observedAt'])}',
                      ),
                    ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(l('Technical details')),
                    children: [
                      Text(
                        '${s.provider} · ${s.externalId}\nReference ${s.reference}\nLast check ${s.metadata['attempted']} · ${s.metadata['freshness']}\nRetrieved ${s.lastRetrieved}\nRefresh due ${r.expires?.toIso8601String()}',
                      ),
                      for (final h in r.history)
                        Text(
                          '${h['sourceReference']} · ${h['decisionStatus']}\nReviewed ${h['reviewedAt']}\nSource observed ${h['observedAt']}',
                        ),
                      Text(
                        l('Source snapshots'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      for (final row in r.snapshots)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${row['caseNumber']} · ${row['courtName']}',
                          ),
                          subtitle: Text(
                            '${row['externalId']} · ${row['status']}\nHearing ${row['nextHearingDate']}\nSource updated ${row['updated']}\nRetrieved ${row['retrieved']}',
                          ),
                        ),
                    ],
                  ),
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => JudicialTwinDashboardScreen(
                                  caseId: r.caseId,
                                ),
                              ),
                            );
                            if (mounted) await load();
                          },
                    child: const Text('Full Twin timeline and provenance'),
                  ),
                  LabButton(enabled: !busy),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
