import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app_config.dart';
import '../../practice_analytics_screen.dart';
import '../data/workspace_snapshot.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';

class InsightsScreen extends StatelessWidget {
  const InsightsScreen({
    super.key,
    this.initialSnapshot,
    this.service = const WorkspaceDataService(),
  });

  final WorkspaceSnapshot? initialSnapshot;
  final WorkspaceDataService service;

  @override
  Widget build(BuildContext context) {
    if (initialSnapshot != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Practice reports')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          children: [
            InsightsView(
              snapshot: initialSnapshot!,
              onOpenDetailed: AppConfig.initialized
                  ? () => _openDetailed(context)
                  : null,
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Practice reports')),
      body: _InsightsLoader(service: service),
    );
  }

  static void _openDetailed(BuildContext context) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const PracticeAnalyticsScreen()),
    );
  }
}

class _InsightsLoader extends StatefulWidget {
  const _InsightsLoader({required this.service});
  final WorkspaceDataService service;

  @override
  State<_InsightsLoader> createState() => _InsightsLoaderState();
}

class _InsightsLoaderState extends State<_InsightsLoader> {
  WorkspaceSnapshot? _snapshot;
  bool _loading = true;
  String? _error;
  int _generation = 0;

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
        _error = 'Practice insights could not be read from local storage.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _snapshot == null) {
      return const Center(child: VdLoadingState(message: 'Loading insights…'));
    }
    if (_snapshot == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: VdErrorState(
            title: 'Insights unavailable',
            message: _error ?? 'No local snapshot could be read.',
            onRetry: _load,
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          InsightsView(
            snapshot: _snapshot!,
            onRefresh: _load,
            onOpenDetailed: AppConfig.initialized
                ? () => InsightsScreen._openDetailed(context)
                : null,
          ),
        ],
      ),
    );
  }
}

class InsightsTab extends StatefulWidget {
  const InsightsTab({
    super.key,
    this.service = const WorkspaceDataService(),
    this.initialSnapshot,
  });

  final WorkspaceDataService service;
  final WorkspaceSnapshot? initialSnapshot;

  @override
  State<InsightsTab> createState() => _InsightsTabState();
}

class _InsightsTabState extends State<InsightsTab> {
  WorkspaceSnapshot? _snapshot;
  bool _loading = true;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialSnapshot != null) {
      _snapshot = widget.initialSnapshot;
      _loading = false;
    } else {
      unawaited(_load());
    }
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
        _error = 'Practice insights could not be read from local storage.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _snapshot == null) {
      return const Center(child: VdLoadingState(message: 'Loading insights…'));
    }
    if (_snapshot == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: VdErrorState(
            title: 'Insights unavailable',
            message: _error ?? 'No local snapshot could be read.',
            onRetry: _load,
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const PageStorageKey('master_c_insights_tab'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
        children: [
          InsightsView(
            snapshot: _snapshot!,
            onRefresh: _load,
            onOpenDetailed: AppConfig.initialized
                ? () => InsightsScreen._openDetailed(context)
                : null,
          ),
        ],
      ),
    );
  }
}

class InsightsView extends StatelessWidget {
  const InsightsView({
    super.key,
    required this.snapshot,
    this.onRefresh,
    this.onOpenDetailed,
  });

  final WorkspaceSnapshot snapshot;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onOpenDetailed;

  @override
  Widget build(BuildContext context) {
    final months = snapshot.lastSixMonths();
    final counts = snapshot.monthlyHearingCounts;
    final totals = snapshot.monthlyPaymentPaise;
    final hearingEntries = [
      for (var i = 0; i < months.length; i++)
        VdChartEntry(
          '${_monthShort(months[i])} ${months[i].year % 100}',
          counts[i],
        ),
    ];
    final paymentEntries = [
      for (var i = 0; i < months.length; i++)
        VdChartEntry(
          '${_monthShort(months[i])} ${months[i].year % 100}',
          totals[i],
        ),
    ];
    final statusEntries = [
      for (final entry in _sortedCounts(snapshot.statusCounts))
        VdChartEntry(entry.key, entry.value),
    ];
    final courtEntries = [
      for (final entry in _sortedCounts(snapshot.courtWorkload))
        VdChartEntry(entry.key, entry.value),
    ];
    final totalTasks = snapshot.tasks.length;
    final completedTasks = snapshot.tasks
        .where((task) => task['status'] == 'Completed')
        .length;
    final completion = totalTasks == 0 ? 0.0 : completedTasks / totalTasks;
    final balance = snapshot.balance;

    final clients = <Map<String, dynamic>>[];
    final clientNames = {
      for (final client in snapshot.clients)
        if (client['id'] is int)
          client['id'] as int: (client['name']?.toString() ?? 'Unnamed client'),
    };
    for (final client in snapshot.clients) {
      final id = client['id'];
      if (id is! int) continue;
      final clientBalance = snapshot.clientBalances[id];
      final relatedCases = snapshot.cases
          .where((row) => row['clientId'] == id)
          .toList(growable: false);
      final active = relatedCases
          .where(
            (row) =>
                row['archivedAt'] == null &&
                (row['status']?.toString().trim().toLowerCase() ?? '') !=
                    'disposed',
          )
          .length;
      clients.add({
        'id': id,
        'name': clientNames[id] ?? 'Unnamed client',
        'cases': relatedCases.length,
        'active': active,
        'billed': clientBalance?.billed ?? 0,
        'received': clientBalance?.received ?? 0,
        'outstanding': clientBalance?.outstanding ?? 0,
      });
    }
    clients.sort(
      (a, b) => (b['outstanding'] as int).compareTo(a['outstanding'] as int),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [VdColors.lavender, VdColors.lavenderSoft],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(VdRadii.cardLarge),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.insights_rounded, color: VdColors.deep, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Practice insights',
                      style: TextStyle(
                        color: VdColors.deep,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Observed counts from your local records. Historical charts use stored hearing and payment dates; nothing is predicted or compared with other practices.',
                style: const TextStyle(
                  color: VdColors.inkMuted,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              if (onOpenDetailed != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: onOpenDetailed,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: VdColors.deep,
                    backgroundColor: const Color(0x22FFFFFF),
                    side: const BorderSide(color: Color(0x66FFFFFF)),
                  ),
                  icon: const Icon(Icons.date_range_rounded, size: 18),
                  label: const Text('Open date-range analytics'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final scaled = MediaQuery.textScalerOf(context).scale(14);
            final single = constraints.maxWidth < 320 || scaled > 17.5;
            final width = single
                ? constraints.maxWidth
                : (constraints.maxWidth - 10) / 2;
            final cards = [
              VdStatCard(
                label: 'Total billed',
                value: formatIndianCurrency(balance.billed),
                icon: Icons.receipt_long_rounded,
                caption: '${snapshot.fees.length} fee records',
              ),
              VdStatCard(
                label: 'Received',
                value: formatIndianCurrency(balance.received),
                icon: Icons.south_west_rounded,
                caption: balance.billed == 0
                    ? 'No fees to compare'
                    : '${(snapshot.collectionRate * 100).round()}% of billed',
                tone: VdTone.success,
              ),
              VdStatCard(
                label: 'Outstanding',
                value: formatIndianCurrency(balance.outstanding),
                icon: Icons.hourglass_bottom_rounded,
                tone: balance.outstanding > 0 ? VdTone.error : VdTone.success,
                caption: snapshot.unpaidFees.isEmpty
                    ? 'No unpaid fee records'
                    : '${snapshot.unpaidFees.length} unpaid fee records',
              ),
              VdStatCard(
                label: 'Collection rate',
                value: balance.billed == 0
                    ? '—'
                    : '${(snapshot.collectionRate * 100).round()}%',
                icon: Icons.percent_rounded,
                caption: 'Received ÷ billed',
              ),
              VdStatCard(
                label: 'Active cases',
                value: '${snapshot.activeCaseCount}',
                icon: Icons.folder_copy_rounded,
                caption: '${snapshot.cases.length} total records',
              ),
              VdStatCard(
                label: 'Open tasks',
                value: '${snapshot.pendingTaskCount}',
                icon: Icons.task_alt_rounded,
                tone: snapshot.overdueTaskCount > 0
                    ? VdTone.warning
                    : VdTone.primary,
                caption: snapshot.overdueTaskCount == 0
                    ? 'No overdue tasks'
                    : '${snapshot.overdueTaskCount} overdue',
              ),
            ];
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final card in cards) SizedBox(width: width, child: card),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        VdSectionHeader(
          title: 'Task health',
          subtitle: '$completedTasks completed of $totalTasks recorded',
        ),
        VdCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      totalTasks == 0
                          ? 'No tasks recorded yet'
                          : '${(completion * 100).round()}% complete',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text(
                    '${snapshot.overdueTaskCount} overdue',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: snapshot.overdueTaskCount > 0
                          ? VdColors.error
                          : VdColors.success,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: completion,
                  minHeight: 8,
                  backgroundColor: VdColors.lavender,
                  semanticsLabel:
                      'Task completion rate, ${(completion * 100).round()} percent',
                  semanticsValue: '${(completion * 100).round()}',
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  VdStatusBadge(
                    label: '$completedTasks completed',
                    tone: VdTone.success,
                  ),
                  VdStatusBadge(
                    label: '${snapshot.pendingTaskCount} open',
                    tone: VdTone.primary,
                  ),
                  if (snapshot.overdueTaskCount > 0)
                    VdStatusBadge(
                      label: '${snapshot.overdueTaskCount} overdue',
                      tone: VdTone.error,
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        VdSectionHeader(
          title: 'Case mix',
          subtitle: 'Recorded status of non-archived cases',
        ),
        VdCard(
          child: VdDonutChart(
            entries: statusEntries,
            centerValue: '${snapshot.cases.length}',
            centerLabel: 'cases',
          ),
        ),
        const SizedBox(height: 14),
        VdCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Active caseload by court',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              VdDonutChart(
                entries: courtEntries,
                centerValue: '${snapshot.activeCaseCount}',
                centerLabel: 'active',
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        VdSectionHeader(
          title: 'Hearing record',
          subtitle: 'Scheduled dates by month · last six months',
        ),
        VdCard(
          child: VdBarChart(
            entries: hearingEntries,
            color: VdColors.primary,
            semanticsLabel:
                'Hearing dates per month for the last six months: ${hearingEntries.map((entry) => '${entry.label} ${entry.value}').join(', ')}',
          ),
        ),
        const SizedBox(height: 14),
        VdSectionHeader(
          title: 'Collections',
          subtitle: 'Payments received by month · last six months',
        ),
        VdCard(
          child: VdBarChart(
            entries: paymentEntries,
            color: VdColors.success,
            valueFormatter: (value) =>
                formatIndianCurrency(value is int ? value : value.round()),
            semanticsLabel:
                'Payments received per month for the last six months: ${paymentEntries.map((entry) => '${entry.label} ${formatIndianCurrency(entry.value is int ? entry.value as int : entry.value.round())}').join(', ')}',
          ),
        ),
        const SizedBox(height: 20),
        VdSectionHeader(
          title: 'Client balances',
          subtitle: clients.isEmpty
              ? 'No clients recorded'
              : '${clients.length} clients · sorted by outstanding amount',
        ),
        if (clients.isEmpty)
          const VdCard(
            child: VdEmptyState(
              icon: Icons.people_outline_rounded,
              title: 'No client records',
              message:
                  'Add clients and link cases with fees to see balances here.',
            ),
          )
        else
          for (final client in clients) ...[
            VdCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          client['name'] as String,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatIndianCurrency(client['outstanding'] as int),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: (client['outstanding'] as int) > 0
                              ? VdColors.error
                              : VdColors.success,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${client['cases']} cases · ${client['active']} active · billed ${formatIndianCurrency(client['billed'] as int)} · received ${formatIndianCurrency(client['received'] as int)}',
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: VdColors.textSecondary,
                    ),
                  ),
                  if ((client['outstanding'] as int) > 0) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: (client['billed'] as int) <= 0
                            ? 0
                            : ((client['received'] as int) /
                                      (client['billed'] as int))
                                  .clamp(0.0, 1.0),
                        minHeight: 6,
                        backgroundColor: VdColors.lavender,
                        semanticsLabel:
                            'Collection progress for ${client['name']}',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 10),
        const Text(
          'Private, on-device summary. No external benchmark, court prediction or automated legal conclusion is produced.',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.4,
            color: VdColors.textSecondary,
          ),
        ),
      ],
    );
  }

  static List<MapEntry<String, int>> _sortedCounts(Map<String, int> counts) {
    final entries = counts.entries.toList()
      ..sort((a, b) {
        final byValue = b.value.compareTo(a.value);
        return byValue != 0 ? byValue : a.key.compareTo(b.key);
      });
    return entries;
  }

  static String _monthShort(DateTime date) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][date.month - 1];
}
