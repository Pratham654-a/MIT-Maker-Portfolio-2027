import 'package:material_ui/material_ui.dart';

import 'practice_analytics_service.dart';

const _navy = Color(0xFF10243D);
const _gold = Color(0xFFE4C37B);
const _ink = Color(0xFF243247);
const _muted = Color(0xFF64748B);
const _panel = Colors.white;

class PracticeAnalyticsScreen extends StatefulWidget {
  const PracticeAnalyticsScreen({
    super.key,
    this.service = const PracticeAnalyticsService(),
  });

  final PracticeAnalyticsService service;

  @override
  State<PracticeAnalyticsScreen> createState() =>
      _PracticeAnalyticsScreenState();
}

class _PracticeAnalyticsScreenState extends State<PracticeAnalyticsScreen> {
  late DateTime _startDate;
  late DateTime _endDate;
  PracticeAnalyticsSnapshot? _analytics;
  bool _isLoading = true;
  bool _hasError = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _endDate = DateTime(today.year, today.month, today.day);
    _startDate = DateTime(today.year, today.month - 5, 1);
    _loadAnalytics();
  }

  Future<void> _loadAnalytics() async {
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    try {
      final result = await widget.service.load(
        startDate: _startDate,
        endDate: _endDate,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _analytics = result;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  Future<void> _chooseDateRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
      helpText: 'Filter monthly collections',
    );
    if (range == null || !mounted) return;
    setState(() {
      _startDate = DateTime(
        range.start.year,
        range.start.month,
        range.start.day,
      );
      _endDate = DateTime(range.end.year, range.end.month, range.end.day);
    });
    await _loadAnalytics();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: const Text(
          'Practice Analytics',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            onPressed: _isLoading ? null : _loadAnalytics,
            tooltip: 'Refresh analytics',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _isLoading && _analytics == null
          ? const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Loading practice analytics',
              ),
            )
          : _hasError && _analytics == null
          ? _ErrorState(onRetry: _loadAnalytics)
          : RefreshIndicator(
              onRefresh: _loadAnalytics,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  _header(),
                  if (_hasError)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text(
                        'Refresh failed. Showing the last loaded figures.',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                  const SizedBox(height: 18),
                  _financialSection(_analytics!),
                  const SizedBox(height: 18),
                  _caseSection(_analytics!),
                  const SizedBox(height: 18),
                  _workloadSection(_analytics!),
                  const SizedBox(height: 18),
                  _clientSection(_analytics!),
                  const SizedBox(height: 16),
                  const Text(
                    'Private, on-device summary • Snapshot counts reflect the '
                    'current local records. Historical charts use stored dates.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _header() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_navy, Color(0xFF1D4268)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.insights, color: _gold),
              SizedBox(width: 10),
              Text(
                'Practice overview',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Local case, finance and workload indicators.',
            style: TextStyle(color: Color(0xFFD8E1EC)),
          ),
          const SizedBox(height: 16),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _chooseDateRange,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: _gold),
                ),
                icon: const Icon(Icons.date_range, size: 18),
                label: Text(
                  '${_formatDate(_startDate)} – ${_formatDate(_endDate)}',
                ),
              ),
              const Text(
                'Range applies to monthly collections',
                style: TextStyle(color: Color(0xFFD8E1EC), fontSize: 12),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _financialSection(PracticeAnalyticsSnapshot data) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle(title: 'Financial snapshot', icon: Icons.payments),
        const SizedBox(height: 10),
        _responsiveCards([
          _SummaryCard(
            label: 'Total billed',
            value: _formatMoney(data.totalBilledPaise),
            detail: 'All stored fee records',
            icon: Icons.receipt_long,
            accent: _navy,
          ),
          _SummaryCard(
            label: 'Received',
            value: _formatMoney(data.totalReceivedPaise),
            detail: 'All stored payments',
            icon: Icons.account_balance_wallet,
            accent: const Color(0xFF24805D),
          ),
          _SummaryCard(
            label: 'Outstanding',
            value: _formatMoney(data.outstandingPaise),
            detail:
                'Unpaid fee balances • ${_formatPercent(data.collectionEfficiency)} collected',
            icon: Icons.hourglass_bottom,
            accent: const Color(0xFF9A6B17),
          ),
          _SummaryCard(
            label: 'Overpayments',
            value: _formatMoney(data.overpaymentsPaise),
            detail: 'Excess payments held against individual fees',
            icon: Icons.savings,
            accent: _navy,
          ),
          _SummaryCard(
            label: 'Net balance',
            value: _formatMoney(data.netBalancePaise),
            detail: 'Billed minus received',
            icon: Icons.balance,
            accent: _navy,
          ),
        ]),
        const SizedBox(height: 12),
        _Panel(
          title: 'Monthly collections',
          subtitle:
              'Payment dates in the selected range; invalid or missing dates '
              'are excluded from this history.',
          child: data.monthlyPayments.isEmpty
              ? const _EmptyMessage('No dated payments in this range.')
              : Column(
                  children: data.monthlyPayments.map((item) {
                    final maxAmount = data.monthlyPayments.fold<int>(
                      0,
                      (max, entry) =>
                          entry.amountPaise > max ? entry.amountPaise : max,
                    );
                    return _BarRow(
                      label: _monthLabel(item.month),
                      value: _formatMoney(item.amountPaise),
                      amount: item.amountPaise,
                      maximum: maxAmount,
                      color: _navy,
                    );
                  }).toList(),
                ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Payment methods',
          subtitle: 'Total recorded payments by method (all dates).',
          child: data.paymentMethods.isEmpty
              ? const _EmptyMessage('No payments recorded.')
              : Column(
                  children: _sortedEntries(data.paymentMethods)
                      .map(
                        (entry) => _BarRow(
                          label: entry.key,
                          value: _formatMoney(entry.value),
                          amount: entry.value,
                          maximum: _maxValue(data.paymentMethods.values),
                          color: const Color(0xFFB88A38),
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }

  Widget _caseSection(PracticeAnalyticsSnapshot data) {
    final caseCards = [
      _SummaryCard(
        label: 'Total cases',
        value: '${data.totalCases}',
        detail: 'All local records',
        icon: Icons.folder_open,
        accent: _navy,
      ),
      _SummaryCard(
        label: 'Active',
        value: '${data.activeCases}',
        detail: 'Not archived or disposed',
        icon: Icons.work_outline,
        accent: const Color(0xFF24805D),
      ),
      _SummaryCard(
        label: 'Archived',
        value: '${data.archivedCases}',
        detail: 'Archived records',
        icon: Icons.archive_outlined,
        accent: const Color(0xFF667085),
      ),
      _SummaryCard(
        label: 'Disposed',
        value: '${data.disposedCases}',
        detail: 'Disposed status; may include archived cases',
        icon: Icons.task_alt,
        accent: const Color(0xFF9A6B17),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle(title: 'Case portfolio', icon: Icons.folder_copy),
        const SizedBox(height: 10),
        _responsiveCards(caseCards),
        const SizedBox(height: 12),
        _responsivePanels(
          _Panel(
            title: 'Status distribution',
            child: data.caseStatuses.isEmpty
                ? const _EmptyMessage('No cases recorded.')
                : Column(
                    children: _sortedEntries(data.caseStatuses)
                        .map(
                          (entry) => _BarRow(
                            label: entry.key,
                            value: '${entry.value}',
                            amount: entry.value,
                            maximum: _maxValue(data.caseStatuses.values),
                            color: _navy,
                          ),
                        )
                        .toList(),
                  ),
          ),
          _Panel(
            title: 'Court distribution',
            child: data.courtDistribution.isEmpty
                ? const _EmptyMessage('No court data recorded.')
                : Column(
                    children: _sortedEntries(data.courtDistribution)
                        .take(6)
                        .map(
                          (entry) => _BarRow(
                            label: entry.key,
                            value: '${entry.value}',
                            amount: entry.value,
                            maximum: _maxValue(data.courtDistribution.values),
                            color: const Color(0xFFB88A38),
                          ),
                        )
                        .toList(),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Case registration trend',
          child: Text(
            data.caseRegistrationTrendAvailable
                ? 'Registration history is available.'
                : 'Unavailable: case records have no registration timestamp. '
                      'No historical trend is inferred.',
            style: const TextStyle(color: _muted, height: 1.4),
          ),
        ),
      ],
    );
  }

  Widget _workloadSection(PracticeAnalyticsSnapshot data) {
    final taskCount = data.pendingTasks + data.completedTasks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle(
          title: 'Workload & productivity',
          icon: Icons.checklist,
        ),
        const SizedBox(height: 10),
        _responsiveCards([
          _SummaryCard(
            label: 'Upcoming hearings',
            value: '${data.upcomingHearings}',
            detail: 'Active cases from today, including diary dates',
            icon: Icons.event_available,
            accent: _navy,
          ),
          _SummaryCard(
            label: 'Pending tasks',
            value: '${data.pendingTasks}',
            detail: 'Current task snapshot',
            icon: Icons.pending_actions,
            accent: const Color(0xFF9A6B17),
          ),
          _SummaryCard(
            label: 'Overdue',
            value: '${data.overdueTasks}',
            detail: 'Pending tasks with a past valid due date',
            icon: Icons.warning_amber,
            accent: const Color(0xFFB54735),
          ),
          _SummaryCard(
            label: 'High priority',
            value: '${data.highPriorityTasks}',
            detail: 'Pending high-priority tasks',
            icon: Icons.priority_high,
            accent: const Color(0xFFB54735),
          ),
          _SummaryCard(
            label: 'Due in 7 days',
            value: '${data.upcomingTasks}',
            detail: 'Pending tasks due today through 7 days',
            icon: Icons.upcoming,
            accent: const Color(0xFF24805D),
          ),
          _SummaryCard(
            label: 'Task completion',
            value: _formatPercent(data.taskCompletionRate),
            detail: '${data.completedTasks} of $taskCount valid-status tasks',
            icon: Icons.query_stats,
            accent: const Color(0xFF24805D),
          ),
        ]),
        const SizedBox(height: 12),
        _Panel(
          title: 'Task status',
          subtitle: 'Current snapshot; tasks with unknown status are excluded.',
          child: taskCount == 0
              ? const _EmptyMessage('No tasks recorded.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: data.taskCompletionRate.clamp(0.0, 1.0),
                        minHeight: 12,
                        backgroundColor: const Color(0xFFE8EDF3),
                        color: const Color(0xFF24805D),
                        semanticsLabel: 'Task completion rate',
                        semanticsValue: _formatPercent(data.taskCompletionRate),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${data.completedTasks} completed • '
                      '${data.pendingTasks} pending',
                      style: const TextStyle(color: _ink),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _clientSection(PracticeAnalyticsSnapshot data) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle(title: 'Client overview', icon: Icons.people_alt),
        const SizedBox(height: 10),
        _responsiveCards([
          _SummaryCard(
            label: 'Total clients',
            value: '${data.totalClients}',
            detail: 'Current client records',
            icon: Icons.groups,
            accent: _navy,
          ),
          _SummaryCard(
            label: 'Active clients',
            value: '${data.activeClients}',
            detail: 'At least one active, non-disposed case',
            icon: Icons.person_pin_circle,
            accent: const Color(0xFF24805D),
          ),
        ]),
        const SizedBox(height: 12),
        _Panel(
          title: 'Client financial summaries',
          subtitle:
              'Current balances from fee and payment records; clients without '
              'a linked clientId are not attributed.',
          child: data.clientSummaries.isEmpty
              ? const _EmptyMessage('No client records available.')
              : Column(
                  children: data.clientSummaries.take(8).map((client) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.person_outline, color: _navy),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  client.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: _ink,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${client.caseCount} '
                                  '${client.caseCount == 1 ? 'case' : 'cases'}'
                                  ' • Billed '
                                  '${_formatMoney(client.billedPaise)} • '
                                  'Received '
                                  '${_formatMoney(client.receivedPaise)}',
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  'Overpayments ${_formatMoney(client.overpaymentsPaise)} • Net balance ${_formatMoney(client.netBalancePaise)}',
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Outstanding\n${_formatMoney(client.outstandingPaise)}',
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              color: _navy,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _responsiveCards(List<Widget> cards) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 900
            ? 3
            : constraints.maxWidth >= 590
            ? 2
            : 1;
        final spacing = 10.0;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards
              .map((card) => SizedBox(width: width, child: card))
              .toList(),
        );
      },
    );
  }

  Widget _responsivePanels(Widget first, Widget second) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 650) {
          return Column(children: [first, const SizedBox(height: 12), second]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 12),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 21, color: _navy),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: _navy,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    required this.detail,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final String detail;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label: $value. $detail',
      child: Card(
        color: _panel,
        elevation: 1,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: accent, size: 21),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: _muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: accent,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                detail,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: _panel,
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: _navy,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 5),
              Text(
                subtitle!,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.label,
    required this.value,
    required this.amount,
    required this.maximum,
    required this.color,
  });

  final String label;
  final String value;
  final int amount;
  final int maximum;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final progress = maximum <= 0 ? 0.0 : (amount / maximum).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Semantics(
        label: '$label: $value',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _ink),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  value,
                  style: const TextStyle(
                    color: _ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: const Color(0xFFE8EDF3),
                color: color,
                semanticsLabel: label,
                semanticsValue: value,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyMessage extends StatelessWidget {
  const _EmptyMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(message, style: const TextStyle(color: _muted, fontSize: 13)),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, color: _navy, size: 42),
            const SizedBox(height: 12),
            const Text(
              'Unable to load practice analytics.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _navy, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

List<MapEntry<String, int>> _sortedEntries(Map<String, int> values) {
  final entries = values.entries.toList()
    ..sort((a, b) {
      final countOrder = b.value.compareTo(a.value);
      return countOrder != 0 ? countOrder : a.key.compareTo(b.key);
    });
  return entries;
}

int _maxValue(Iterable<int> values) =>
    values.fold<int>(0, (max, value) => value > max ? value : max);

String _formatMoney(int paise) {
  if (paise < 0) return '-${_formatMoney(-paise)}';
  final rupees = paise ~/ 100;
  final remainder = paise % 100;
  final digits = rupees.toString();
  var grouped = digits;
  if (digits.length > 3) {
    final lastThree = digits.substring(digits.length - 3);
    var leading = digits.substring(0, digits.length - 3);
    final groups = <String>[];
    while (leading.length > 2) {
      groups.insert(0, leading.substring(leading.length - 2));
      leading = leading.substring(0, leading.length - 2);
    }
    if (leading.isNotEmpty) groups.insert(0, leading);
    grouped = '${groups.join(',')},$lastThree';
  }
  return '₹$grouped.${remainder.toString().padLeft(2, '0')}';
}

String _formatPercent(double value) => '${(value * 100).toStringAsFixed(1)}%';

String _formatDate(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/'
    '${value.month.toString().padLeft(2, '0')}/${value.year}';

String _monthLabel(DateTime value) {
  const months = [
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
  ];
  return '${months[value.month - 1]} ${value.year}';
}
