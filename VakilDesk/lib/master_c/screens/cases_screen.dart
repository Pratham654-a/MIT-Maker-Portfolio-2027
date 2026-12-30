import '../labels.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../add_case_screen.dart';
import '../../ecourts/services/case_directory.dart';
import '../data/workspace_snapshot.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';
import 'case_detail_screen.dart';

const caseFilterOptions = ['All', 'Active', 'Pending', 'Disposed', 'Archived'];
const caseSortOptions = ['Recent', 'Hearing date'];

bool isArchivedCase(Map<String, dynamic> row) =>
    row['archivedAt'] != null && row['archivedAt'].toString().trim().isNotEmpty;

bool isDisposedCase(Map<String, dynamic> row) =>
    (row['status']?.toString() ?? '').trim().toLowerCase() == 'disposed';

bool isActiveCaseRecord(Map<String, dynamic> row) =>
    !isArchivedCase(row) && !isDisposedCase(row);

String caseStatusLabel(Map<String, dynamic> row) {
  final status = (row['status']?.toString() ?? '').trim();
  return status.isEmpty ? 'Unspecified' : status;
}

VdTone caseStatusTone(String status) => switch (status.trim().toLowerCase()) {
  'disposed' || 'closed' || 'decided' => VdTone.neutral,
  'archived' => VdTone.neutral,
  'pending' => VdTone.warning,
  'ongoing' || 'active' || 'in progress' => VdTone.success,
  _ => VdTone.primary,
};

/// Matches a case row against free text or a structured case number query.
/// Structured input uses the existing [CaseQuery] parser so a year or type
/// constraint cannot silently broaden into a different case.
bool caseMatchesQuery(Map<String, dynamic> row, String rawQuery) {
  final query = rawQuery.trim();
  if (query.isEmpty) return true;
  final parsed = CaseQuery.parse(query);
  if (parsed != null) {
    final candidate = CaseQuery.parse(row['caseNumber']?.toString() ?? '');
    if (candidate == null) return false;
    if (candidate.number != parsed.number) return false;
    if (parsed.year != null && candidate.year != parsed.year) return false;
    if (parsed.type != null &&
        (candidate.type ?? '').toUpperCase() != parsed.type) {
      return false;
    }
    return true;
  }
  final needle = query.toLowerCase();
  return [
    row['caseNumber'],
    row['clientName'],
    row['courtName'],
    row['status'],
  ].any((value) => (value?.toString() ?? '').toLowerCase().contains(needle));
}

List<Map<String, dynamic>> filterAndSortCases({
  required List<Map<String, dynamic>> cases,
  required String query,
  required String filter,
  required String sort,
}) {
  final rows = <Map<String, dynamic>>[];
  for (final row in cases) {
    if (!caseMatchesQuery(row, query)) continue;
    final archived = isArchivedCase(row);
    final disposed = isDisposedCase(row);
    final status = (row['status']?.toString() ?? '').trim().toLowerCase();
    final included = switch (filter) {
      'Active' => !archived && !disposed,
      'Pending' => !archived && status == 'pending',
      'Disposed' => !archived && disposed,
      'Archived' => archived,
      _ => true,
    };
    if (included) rows.add(row);
  }
  int idOf(Map<String, dynamic> row) => row['id'] is int ? row['id'] as int : 0;
  if (sort == 'Hearing date') {
    rows.sort((a, b) {
      final ad = parseWorkspaceDate(a['hearingDate']);
      final bd = parseWorkspaceDate(b['hearingDate']);
      if (ad == null && bd == null) return idOf(b).compareTo(idOf(a));
      if (ad == null) return 1;
      if (bd == null) return -1;
      final byDate = ad.compareTo(bd);
      return byDate != 0 ? byDate : idOf(b).compareTo(idOf(a));
    });
  } else {
    rows.sort((a, b) => idOf(b).compareTo(idOf(a)));
  }
  return rows;
}

class CasesTab extends StatefulWidget {
  const CasesTab({
    super.key,
    this.service = const WorkspaceDataService(),
    this.initialSnapshot,
  });

  final WorkspaceDataService service;
  final WorkspaceSnapshot? initialSnapshot;

  @override
  State<CasesTab> createState() => _CasesTabState();
}

class _CasesTabState extends State<CasesTab> {
  final _searchController = TextEditingController();
  WorkspaceSnapshot? _snapshot;
  bool _loading = true;
  String? _error;
  String _filter = 'All';
  String _sort = 'Recent';
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialSnapshot;
    if (initial != null) {
      _snapshot = initial;
      _loading = false;
    } else {
      unawaited(_load());
    }
  }

  @override
  void didUpdateWidget(covariant CasesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSnapshot != null &&
        !identical(widget.initialSnapshot, oldWidget.initialSnapshot)) {
      _snapshot = widget.initialSnapshot;
      _loading = false;
      _error = null;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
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
        _error = 'Case records could not be read from the local workspace.';
      });
    }
  }

  Future<void> _addCase() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const AddCaseScreen()),
    );
    if (!mounted) return;
    await _load();
  }

  Future<void> _openCase(int caseId) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => CaseDetailScreen(caseId: caseId)),
    );
    if (!mounted) return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final totalCases = snapshot?.cases.length ?? 0;
    final activeCases = snapshot?.activeCaseCount ?? 0;
    final visible = snapshot == null
        ? const <Map<String, dynamic>>[]
        : filterAndSortCases(
            cases: snapshot.cases,
            query: _searchController.text,
            filter: _filter,
            sort: _sort,
          );
    final feesByCase = <int, int>{};
    for (final fee in snapshot?.fees ?? const <Map<String, dynamic>>[]) {
      final caseId = fee['caseId'];
      if (caseId is! int) continue;
      final amount = fee['amount'] is int ? fee['amount'] as int : 0;
      final paid = fee['paidAmount'] is int ? fee['paidAmount'] as int : 0;
      final due = amount > paid ? amount - paid : 0;
      feesByCase.update(caseId, (value) => value + due, ifAbsent: () => due);
    }
    final pendingByCase = <int, int>{};
    for (final task in snapshot?.tasks ?? const <Map<String, dynamic>>[]) {
      final caseId = task['caseId'];
      if (caseId is! int) continue;
      if ((task['status']?.toString() ?? 'Pending') == 'Completed') continue;
      pendingByCase.update(caseId, (value) => value + 1, ifAbsent: () => 1);
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const PageStorageKey('master_c_cases_tab'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
        children: [
          VdSectionHeader(
            title: PracticeLabels.of(context, 'Case board'),
            subtitle:
                '$totalCases ${PracticeLabels.of(context, 'recorded')} · $activeCases ${PracticeLabels.of(context, 'active · local records only')}',
            actionLabel: PracticeLabels.of(context, 'Add Case'),
            onAction: _addCase,
          ),
          const SizedBox(height: 4),
          VdSearchField(
            key: const ValueKey('casesSearchField'),
            controller: _searchController,
            hintText: PracticeLabels.of(
              context,
              'Search case number, client or court',
            ),
            suffix: _searchController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: PracticeLabels.of(context, 'Clear search'),
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(_searchController.clear),
                  ),
            semanticLabel: 'Search cases by case number, client or court',
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          VdFilterChips(
            options: caseFilterOptions,
            scrollable: false,
            selected: _filter,
            onSelected: (value) => setState(() => _filter = value),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                PracticeLabels.of(context, 'Sort'),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: VdColors.textSecondary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: VdFilterChips(
                  options: caseSortOptions,
                  scrollable: false,
                  selected: _sort,
                  onSelected: (value) => setState(() => _sort = value),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading && snapshot == null)
            const VdCard(child: VdLoadingState(message: 'Loading cases…'))
          else if (_error != null && snapshot == null)
            VdCard(
              child: VdErrorState(message: _error!, onRetry: _load),
            )
          else ...[
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: VdInfoBanner(
                  message: _error!,
                  tone: VdTone.error,
                  icon: Icons.error_outline_rounded,
                ),
              ),
            if (snapshot != null && !snapshot.databaseReady)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: VdInfoBanner(
                  message: 'Local workspace storage is not open here. Start from the installed app to add or read cases.',
                  icon: Icons.storage_rounded,
                ),
              ),
            if (visible.isEmpty)
              VdCard(
                child: VdEmptyState(
                  icon: Icons.folder_off_outlined,
                  title: snapshot != null && snapshot.cases.isNotEmpty
                      ? PracticeLabels.of(context, 'No matching cases')
                      : PracticeLabels.of(context, 'No cases yet'),
                  message: snapshot != null && snapshot.cases.isNotEmpty
                      ? 'Try another case number, client name or filter. Separate number and year searches use the full stored identifier.'
                      : 'Create a case, link a client and record the next hearing to see it here.',
                  actionLabel: PracticeLabels.of(context, 'Add Case'),
                  onAction: _addCase,
                ),
              )
            else
              for (final row in visible) ...[
                _CaseCard(
                  row: row,
                  pendingTasks:
                      pendingByCase[row['id'] is int ? row['id'] as int : -1] ??
                      0,
                  outstandingPaise:
                      feesByCase[row['id'] is int ? row['id'] as int : -1] ?? 0,
                  onTap: row['id'] is int
                      ? () => _openCase(row['id'] as int)
                      : null,
                ),
                const SizedBox(height: 12),
              ],
          ],
        ],
      ),
    );
  }
}

class _CaseCard extends StatelessWidget {
  const _CaseCard({
    required this.row,
    required this.pendingTasks,
    required this.outstandingPaise,
    this.onTap,
  });

  final Map<String, dynamic> row;
  final int pendingTasks;
  final int outstandingPaise;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final status = isArchivedCase(row) ? 'Archived' : caseStatusLabel(row);
    final hearing = parseWorkspaceDate(row['hearingDate']);
    final client = (row['clientName']?.toString() ?? '').trim();
    final court = (row['courtName']?.toString() ?? '').trim();
    final caseNumber = (row['caseNumber']?.toString() ?? '').trim();
    return VdCard(
      onTap: onTap,
      semanticLabel:
          'Case ${caseNumber.isEmpty ? 'unnumbered' : caseNumber}. Status $status.${client.isEmpty ? '' : ' Client $client.'}${court.isEmpty ? '' : ' Court $court.'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  caseNumber.isEmpty ? 'Unnumbered case' : caseNumber,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const SizedBox(width: 8),
              VdStatusBadge(
                label: PracticeLabels.of(context, status),
                tone: caseStatusTone(status),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (client.isNotEmpty)
            Text(client, style: Theme.of(context).textTheme.titleMedium),
          if (court.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.account_balance_outlined,
                    size: 15,
                    color: VdColors.inkMuted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      court,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _metaChip(
                icon: Icons.event_rounded,
                label: hearing == null
                    ? (row['hearingDate']?.toString().trim().isNotEmpty ?? false
                          ? 'Hearing ${row['hearingDate']}'
                          : PracticeLabels.of(context, 'No hearing date'))
                    : '${PracticeLabels.of(context, 'Hearing')} ${PracticeLabels.date(context, hearing)}',
                tone: hearing == null ? VdTone.neutral : VdTone.primary,
              ),
              if (pendingTasks > 0)
                _metaChip(
                  icon: Icons.task_alt_rounded,
                  label:
                      '$pendingTasks pending ${pendingTasks == 1 ? 'task' : 'tasks'}',
                  tone: VdTone.warning,
                ),
              if (outstandingPaise > 0)
                _metaChip(
                  icon: Icons.account_balance_wallet_rounded,
                  label:
                      '${PracticeLabels.of(context, 'Due')} ${formatIndianCurrency(outstandingPaise)}',
                  tone: VdTone.error,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metaChip({
    required IconData icon,
    required String label,
    required VdTone tone,
  }) {
    final colors = switch (tone) {
      VdTone.primary => (VdColors.deep, VdColors.lavender),
      VdTone.warning => (const Color(0xff844000), VdColors.warningSoft),
      VdTone.error => (const Color(0xffa32a43), VdColors.errorSoft),
      VdTone.success => (VdColors.success, VdColors.successSoft),
      VdTone.neutral => (VdColors.textSecondary, const Color(0xFFF1F0F7)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: colors.$2,
        borderRadius: BorderRadius.circular(VdRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: colors.$1),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: colors.$1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
