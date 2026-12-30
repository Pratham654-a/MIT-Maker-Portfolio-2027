import '../labels.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app_config.dart';
import '../../documents_screen.dart';
import '../../judicial_search_screen.dart';
import '../../judicial_twin_service.dart';
import '../widgets/hearing_comparison.dart';
import '../../edit_case_screen.dart';
import '../../judicial_twin_dashboard_screen.dart';
import '../data/workspace_snapshot.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';
import 'cases_screen.dart';
import 'client360_screen.dart';

class CaseDetailScreen extends StatefulWidget {
  const CaseDetailScreen({
    super.key,
    required this.caseId,
    this.dataService = const MasterCDataService(),
  });

  final int caseId;
  final MasterCDataService dataService;

  @override
  State<CaseDetailScreen> createState() => _CaseDetailScreenState();
}

class _CaseDetailScreenState extends State<CaseDetailScreen> {
  CaseDetailData? _detail;
  bool _loading = true;
  String? _error;
  int _generation = 0;
  int _section = 0;
  final _workspace = JudicialWorkspace();
  TwinReview? _review;
  Future<void> _visit(Widget screen) async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _load();
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await widget.dataService.loadCaseDetail(widget.caseId);
      TwinReview? review;
      if (detail?.twin?['externalCaseId'] != null &&
          AppConfig.initialized &&
          AppConfig.current.isEvaluation) {
        try {
          review = await _workspace.load(widget.caseId);
        } on StateError {
          // Unverified or unrelated links must use the existing Twin workflow.
        }
      }
      if (!mounted || generation != _generation) return;
      _review = review;
      setState(() {
        _detail = detail;
        _loading = false;
        if (detail == null) {
          _error = 'This case is not available in the local workspace.';
        }
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _review = null;
        _detail = null;
        _error = 'The case details could not be read from local storage.';
      });
    }
  }

  Future<void> _edit() async {
    final detail = _detail;
    if (detail == null) return;
    await _visit(EditCaseScreen(caseData: detail.caseRow));
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final row = detail?.caseRow;
    final caseNumber = (row?['caseNumber']?.toString() ?? '').trim();
    return Scaffold(
      appBar: AppBar(
        title: detail == null ? const Text('Case details') : null,
        actions: [
          if (row?['clientId'] is int)
            IconButton(
              tooltip: 'Open Client 360',
              onPressed: () => _visit(
                Client360DetailScreen(clientId: row!['clientId'] as int),
              ),
              icon: const Icon(Icons.person_outline),
            ),
          if (detail != null)
            IconButton(
              tooltip: 'Case documents',
              onPressed: () => _visit(
                DocumentsScreen(caseId: widget.caseId, caseNumber: caseNumber),
              ),
              icon: const Icon(Icons.folder_open),
            ),
          if (detail != null)
            IconButton(
              tooltip: 'Edit case',
              onPressed: _edit,
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          children: [
            if (_loading && detail == null)
              const VdCard(
                child: VdLoadingState(message: 'Loading case details…'),
              )
            else if (detail == null)
              VdCard(
                child: VdErrorState(
                  title: 'Case unavailable',
                  message:
                      _error ??
                      'This case could not be found in the local workspace.',
                  onRetry: _load,
                ),
              )
            else ...[
              _header(context, detail),
              const SizedBox(height: 12),
              _tabs(context),
              const SizedBox(height: 10),
              if (_section == 0) ...[
                _overview(detail),
                const SizedBox(height: 16),
              ],
              if (_section == 0 || _section == 1) ...[
                VdSectionHeader(
                  title: 'Hearing timeline',
                  subtitle: 'Stored case hearing date and linked diary entries',
                ),
                VdCard(
                  child: detail.hearings.isEmpty
                      ? Text(
                          'No hearing date is recorded for this case.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        )
                      : VdTimeline(
                          items: [
                            for (final hearing in detail.hearings)
                              VdTimelineItemData(
                                title: hearing.date == null
                                    ? 'Date not recorded'
                                    : formatShortDate(hearing.date!),
                                subtitle: hearing.isDiaryEntry
                                    ? 'Diary entry · ${hearing.rawDate}'
                                    : 'Case next hearing · ${hearing.rawDate}',
                                icon: hearing.isDiaryEntry
                                    ? Icons.menu_book_rounded
                                    : Icons.gavel_rounded,
                                tone: hearing.date == dateOnly(DateTime.now())
                                    ? VdTone.primary
                                    : VdTone.neutral,
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 22),
              ],
              if (_section == 0 || _section == 4) ...[
                VdSectionHeader(
                  title: 'Case tasks',
                  subtitle:
                      '${detail.pendingTaskCount} pending of ${detail.tasks.length}',
                ),
                if (detail.tasks.isEmpty)
                  const VdCard(
                    child: _EmptyLine('No tasks linked to this case.'),
                  )
                else
                  for (final task in detail.tasks) ...[
                    VdCard(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            task['status'] == 'Completed'
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: task['status'] == 'Completed'
                                ? VdColors.success
                                : VdColors.warning,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  task['title']?.toString() ?? 'Task',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: VdColors.textPrimary,
                                  ),
                                ),
                                if ((task['dueDate']?.toString() ?? '')
                                    .trim()
                                    .isNotEmpty)
                                  Text(
                                    'Due ${task['dueDate']} · ${_taskPriority(task)}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: VdColors.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          VdStatusBadge(
                            label: task['status']?.toString() ?? 'Pending',
                            tone: task['status'] == 'Completed'
                                ? VdTone.success
                                : VdTone.warning,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                const SizedBox(height: 22),
              ],
              if (_section == 0 || _section == 3) ...[
                VdSectionHeader(
                  title: 'Fees & payments',
                  subtitle: 'Amounts in Indian rupees, stored as integer paise',
                ),
                VdCard(
                  child: Column(
                    children: [
                      VdValueRow(
                        label: 'Total billed',
                        value: formatIndianCurrency(detail.balance.billed),
                        icon: Icons.receipt_long_rounded,
                      ),
                      VdValueRow(
                        label: 'Received',
                        value: formatIndianCurrency(detail.balance.received),
                        icon: Icons.south_west_rounded,
                      ),
                      VdValueRow(
                        label: 'Outstanding',
                        value: formatIndianCurrency(detail.balance.outstanding),
                        valueColor: detail.balance.outstanding > 0
                            ? VdColors.error
                            : VdColors.success,
                        icon: Icons.hourglass_bottom_rounded,
                      ),
                      if (detail.balance.overpayments > 0)
                        VdValueRow(
                          label: 'Overpayments',
                          value: formatIndianCurrency(
                            detail.balance.overpayments,
                          ),
                          valueColor: VdColors.warning,
                          icon: Icons.info_outline_rounded,
                        ),
                      if (detail.fees.isNotEmpty) ...[
                        const Divider(height: 24),
                        for (final fee in detail.fees)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        fee['description']?.toString() ??
                                            'Fee record',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.5,
                                          color: VdColors.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        '${formatIndianCurrency(fee['amount'] is int ? fee['amount'] as int : 0)} billed · ${formatIndianCurrency(fee['paidAmount'] is int ? fee['paidAmount'] as int : 0)} received',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: VdColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 22),
              ],
              if (_section == 0 || _section == 2) ...[
                VdSectionHeader(
                  title: 'Case documents',
                  subtitle: '${detail.documents.length} linked vault items',
                ),
                VdCard(
                  child: detail.documents.isEmpty
                      ? const _EmptyLine('No documents linked to this case.')
                      : Column(
                          children: [
                            for (final doc in detail.documents)
                              VdValueRow(
                                label: doc['name']?.toString() ?? 'Document',
                                value: (doc['category']?.toString() ?? 'File')
                                    .toUpperCase(),
                                icon: Icons.description_outlined,
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 22),
              ],
              if (_section == 0) ...[
                VdSectionHeader(
                  title: 'Notes',
                  subtitle: '${detail.notes.length} saved case notes',
                ),
                VdCard(
                  child: detail.notes.isEmpty
                      ? const _EmptyLine('No notes recorded for this case.')
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final note in detail.notes) ...[
                              Text(
                                note['title']?.toString() ?? 'Untitled note',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: VdColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                note['content']?.toString() ?? '',
                                style: const TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: VdColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                          ],
                        ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _tabs(BuildContext context) {
    const labels = ['Overview', 'Hearings', 'Documents', 'Fees', 'Tasks'];
    return LayoutBuilder(
      builder: (context, b) {
        final large = MediaQuery.textScalerOf(context).scale(340) > b.maxWidth;
        return Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            for (var i = 0; i < labels.length; i++)
              Semantics(
                selected: i == _section,
                button: true,
                child: InkWell(
                  onTap: () => setState(() => _section = i),
                  child: AnimatedContainer(
                    duration: VdMotion.of(context, 180),
                    constraints: const BoxConstraints(
                      minHeight: 48,
                      minWidth: 48,
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: large ? 6 : 2,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: 2,
                          color: i == _section
                              ? VdColors.primary
                              : Colors.transparent,
                        ),
                      ),
                    ),
                    child: Text(
                      PracticeLabels.of(context, labels[i]),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: i == _section
                            ? VdColors.deep
                            : VdColors.textPrimary,
                        fontWeight: i == _section
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _header(BuildContext context, CaseDetailData detail) {
    final row = detail.caseRow;
    final status = isArchivedCase(row) ? 'Archived' : caseStatusLabel(row);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${PracticeLabels.of(context, 'Case')} ${row['caseNumber']}',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            VdStatusBadge(
              label: PracticeLabels.of(context, status),
              tone: caseStatusTone(status),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          row['clientName']?.toString() ?? 'Client unavailable',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const Icon(Icons.account_balance_outlined, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Text(row['courtName']?.toString() ?? 'Court unavailable'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _overview(CaseDetailData detail) {
    final row = detail.caseRow;
    final date = parseWorkspaceDate(row['hearingDate']);
    final review = _review;
    final source = review?.state;
    final proposed = source?.values['nextHearingDate'];
    final different = proposed != null && parseWorkspaceDate(proposed) != date;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VdCard(
          padding: const EdgeInsets.all(4),
          child: VdActionTile(
            icon: Icons.event_available_outlined,
            title: PracticeLabels.of(context, 'Next Hearing'),
            emphasizeSubtitle: true,
            subtitle: date == null
                ? PracticeLabels.of(context, 'No date recorded')
                : PracticeLabels.date(context, date),
            onTap: () => setState(() => _section = 1),
          ),
        ),
        if (detail.twin != null) ...[
          const SizedBox(height: 12),
          VdCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.balance_rounded, color: VdColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        PracticeLabels.of(context, 'Judicial Digital Twin'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (source != null) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: VdStatusBadge(
                      label: different
                          ? PracticeLabels.of(context, 'Discrepancy detected')
                          : proposed == null
                          ? PracticeLabels.of(context, 'Check source')
                          : PracticeLabels.of(context, 'Dates match'),
                      tone: different ? VdTone.warning : VdTone.neutral,
                    ),
                  ),
                  const SizedBox(height: 6),
                  HearingComparison(
                    local: row['hearingDate']?.toString(),
                    proposed: proposed,
                    source: source.externalId,
                  ),
                ] else
                  Text(
                    '${detail.twin!['syncStatus'] ?? 'Local only'} · ${detail.reconciliations.length} review records',
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (review != null)
                      FilledButton(
                        onPressed: () => _visit(
                          JudicialReviewScreen(
                            caseId: widget.caseId,
                            workspace: _workspace,
                          ),
                        ),
                        child: Text(
                          review.block == null
                              ? PracticeLabels.of(context, 'Review & Approve')
                              : PracticeLabels.of(context, 'Review source'),
                        ),
                      ),
                    OutlinedButton(
                      onPressed: () => _visit(
                        JudicialTwinDashboardScreen(caseId: widget.caseId),
                      ),
                      child: Text(PracticeLabels.of(context, 'View Details')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        VdCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                PracticeLabels.of(context, 'Case Information'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final field in [
                ('Case number', 'caseNumber', Icons.folder_outlined),
                ('Client', 'clientName', Icons.person_outline),
                if ((row['caseType']?.toString() ?? '').trim().isNotEmpty)
                  ('Case type', 'caseType', Icons.category_outlined),
                ('Court', 'courtName', Icons.account_balance_outlined),
                ('Status', 'status', Icons.flag_outlined),
              ])
                VdValueRow(
                  label: PracticeLabels.of(context, field.$1),
                  value: row[field.$2]?.toString() ?? 'Not recorded',
                  icon: field.$3,
                ),
            ],
          ),
        ),
      ],
    );
  }

  static String _taskPriority(Map<String, dynamic> task) {
    final priority = (task['priority']?.toString() ?? '').trim();
    return priority.isEmpty ? 'Normal priority' : '$priority priority';
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: Theme.of(context).textTheme.bodyMedium);
  }
}
