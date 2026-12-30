import '../labels.dart';

import 'package:material_ui/material_ui.dart';

import '../../settings_service.dart';
import '../data/workspace_snapshot.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';

/// Premium Today dashboard (module C2). Every figure is derived from the
/// supplied local workspace snapshot; nothing here is a live or predictive
/// court signal.
class TodayDashboard extends StatelessWidget {
  const TodayDashboard({
    super.key,
    required this.snapshot,
    required this.profile,
    required this.loading,
    required this.onRefresh,
    required this.onOpenCases,
    required this.onOpenCalendar,
    required this.onOpenAssistant,
    required this.onOpenInsights,
    required this.onOpenClients,
    required this.onOpenGuidedDemo,
    required this.onOpenCase,
    this.onOpenTasks,
    this.onOpenVoice,
    this.onOpenAccounting,
    this.onOpenDocuments,
    this.loadNotice,
    this.evaluation = false,
    this.now,
  });

  final WorkspaceSnapshot snapshot;
  final AppSettings profile;
  final bool loading;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenCases;
  final VoidCallback onOpenCalendar;
  final VoidCallback onOpenAssistant;
  final VoidCallback onOpenInsights;
  final VoidCallback onOpenClients;
  final VoidCallback onOpenGuidedDemo;
  final ValueChanged<int> onOpenCase;
  final VoidCallback? onOpenTasks, onOpenVoice;
  final VoidCallback? onOpenAccounting;
  final VoidCallback? onOpenDocuments;
  final String? loadNotice;
  final bool evaluation;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final current = now ?? snapshot.asOf;
    String l(String key) => PracticeLabels.of(context, key);
    final dateLine = PracticeLabels.date(context, current, long: true);
    final textTheme = Theme.of(context).textTheme;
    final name = profile.advocateName.trim().isEmpty
        ? PracticeLabels.of(context, 'Advocate')
        : profile.advocateName.trim();
    final monthlyHearings = snapshot.monthlyHearingCounts;
    final months = snapshot.lastSixMonths();
    final hearingEntries = [
      for (var i = 0; i < months.length; i++)
        VdChartEntry(
          '${_monthShort(months[i])} ${months[i].year % 100}',
          monthlyHearings[i],
        ),
    ];
    final payments = snapshot.monthlyPaymentPaise;
    final paymentEntries = [
      for (var i = 0; i < months.length; i++)
        VdChartEntry(
          '${_monthShort(months[i])} ${months[i].year % 100}',
          payments[i],
        ),
    ];
    final courtCounts = snapshot.courtWorkload.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topCourts = courtCounts.take(4).toList();
    final otherCourtCount = courtCounts
        .skip(4)
        .fold<int>(0, (sum, entry) => sum + entry.value);
    final courtEntries = [
      for (final entry in topCourts) VdChartEntry(entry.key, entry.value),
      if (otherCourtCount > 0) VdChartEntry('Other courts', otherCourtCount),
    ];
    final todayHearings = snapshot.todayHearings;
    final activity = snapshot.recentActivity.take(5).toList();
    final conflicts = snapshot.potentialConflicts;
    final balance = snapshot.balance;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _hero(context, name, textTheme),
            if (loading) ...[
              const SizedBox(height: 12),
              const VdCard(
                child: VdLoadingState(message: 'Reading local records…'),
              ),
            ],
            if (loadNotice != null) ...[
              const SizedBox(height: 12),
              VdInfoBanner(
                title: 'Workspace notice',
                message: loadNotice!,
                tone: VdTone.warning,
                icon: Icons.info_outline_rounded,
              ),
            ],
            if (!loading && !snapshot.databaseReady) ...[
              const SizedBox(height: 12),
              const VdInfoBanner(
                title: 'Local workspace',
                message: 'No workspace database is open in this context. Figures start at zero until local records are available.',
              ),
            ],
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final scaled = MediaQuery.textScalerOf(context).scale(14);
                final single =
                    constraints.maxWidth < 8 + 2 * (54 + scaled * 6.1);
                final columns = single
                    ? 1
                    : constraints.maxWidth >= 4 * (62 + scaled * 8) + 24
                    ? 4
                    : 2;
                final compact =
                    (constraints.maxWidth - 8 * (columns - 1)) / columns <
                    64 + scaled * 7.4;
                final cards = [
                  VdStatCard(
                    compact: compact,
                    label: PracticeLabels.of(context, 'Active Cases'),
                    value: '${snapshot.activeCaseCount}',
                    icon: Icons.folder_copy_rounded,
                    caption: '${snapshot.cases.length} ${l('total records')}',
                    tone: VdTone.primary,
                    onTap: onOpenCases,
                  ),
                  VdStatCard(
                    compact: compact,
                    label: PracticeLabels.of(context, 'Hearings Today'),
                    value: '${todayHearings.length}',
                    icon: Icons.event_available_rounded,
                    caption:
                        '${snapshot.tomorrowHearings.length} ${l('tomorrow')}',
                    tone: VdTone.primary,
                    onTap: onOpenCalendar,
                  ),
                  VdStatCard(
                    compact: compact,
                    label: PracticeLabels.of(context, 'Pending Tasks'),
                    onTap: onOpenTasks,
                    value: '${snapshot.pendingTaskCount}',
                    icon: Icons.task_alt_rounded,
                    caption: snapshot.overdueTaskCount == 0
                        ? l('No overdue tasks')
                        : '${snapshot.overdueTaskCount} ${l('overdue')}',
                    tone: snapshot.overdueTaskCount > 0
                        ? VdTone.warning
                        : VdTone.success,
                  ),
                  VdStatCard(
                    compact: compact,
                    label: PracticeLabels.of(context, 'Outstanding Fees'),
                    value: formatIndianCurrency(balance.outstanding),
                    icon: Icons.currency_rupee_rounded,
                    caption: balance.billed == 0
                        ? l('No fees recorded')
                        : '${(snapshot.collectionRate * 100).round()}% ${l('collected')}',
                    tone: balance.outstanding > 0
                        ? VdTone.warning
                        : VdTone.success,
                    onTap: onOpenAccounting ?? onOpenClients,
                  ),
                ];

                return Column(
                  children: [
                    for (var i = 0; i < cards.length; i += columns) ...[
                      if (i > 0) const SizedBox(height: 8),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var j = 0; j < columns; j++) ...[
                              if (j > 0) const SizedBox(width: 8),
                              Expanded(child: cards[i + j]),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            _askCard(context),
            const SizedBox(height: 10),
            _quickActions(context),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l("Today's Hearings"),
                    style: textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: onOpenCalendar,
                  child: Text(l('View All')),
                ),
              ],
            ),
            if (todayHearings.isEmpty)
              VdCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: VdColors.lavender,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.event_busy_rounded,
                        color: VdColors.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        snapshot.upcomingHearings.isNotEmpty
                            ? l('No hearings recorded today.')
                            : l(
                                'No upcoming hearing dates are recorded in the local workspace.',
                              ),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              )
            else
              for (final hearing in todayHearings.take(4)) ...[
                _HearingTile(
                  hearing: hearing,
                  onTap: hearing.caseId == null
                      ? onOpenCalendar
                      : () => onOpenCase(hearing.caseId!),
                ),
                const SizedBox(height: 10),
              ],
            const SizedBox(height: 10),
            VdSectionHeader(
              title: l('Practice at a glance'),
              padding: EdgeInsets.zero,
              subtitle: dateLine,
              actionLabel: l('Refresh'),
              onAction: () => onRefresh(),
            ),

            const SizedBox(height: 14),
            if (conflicts.isNotEmpty) ...[
              const SizedBox(height: 12),
              VdInfoBanner(
                title: 'Hearing clash review',
                message:
                    '${_conflictSummary(conflicts)} · potential same-day conflict. Check the cause list.',
                tone: VdTone.warning,
                icon: Icons.warning_amber_rounded,
              ),
            ],
            if (evaluation) ...[
              const SizedBox(height: 16),
              _guidedDemoCard(context),
            ],
            const SizedBox(height: 12),
            VdSectionHeader(
              title: 'Case intelligence',
              subtitle:
                  '${snapshot.linkedTwins.length} linked · ${snapshot.pendingReviewCount} pending reviews',
              actionLabel: 'More insights',
              onAction: onOpenInsights,
            ),
            for (final row in snapshot.casesAwaitingReview.take(3))
              VdActionTile(
                icon: Icons.balance_rounded,
                title: row['caseNumber'].toString(),
                subtitle: 'Check local record and source',
                onTap: () => onOpenCase(row['id'] as int),
              ),
            const VdSectionHeader(title: 'Practice Insights'),
            VdCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.bar_chart_rounded,
                        color: VdColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Hearing dates · last 6 months',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  VdBarChart(
                    entries: hearingEntries,
                    color: VdColors.primary,
                    semanticsLabel:
                        'Hearing dates per month for the last six months: '
                        '${_entrySummary(hearingEntries)}',
                  ),
                  const Divider(height: 28),
                  Row(
                    children: [
                      const Icon(
                        Icons.payments_rounded,
                        color: VdColors.success,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Payments received · last 6 months',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  VdBarChart(
                    entries: paymentEntries,
                    color: VdColors.success,
                    valueFormatter: (value) => formatIndianCurrency(
                      value is int ? value : value.round(),
                    ),
                    semanticsLabel:
                        'Payments received per month for the last six months: '
                        '${_entrySummary(paymentEntries)}',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            VdCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.balance_rounded,
                        color: VdColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Active cases by court',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  VdDonutChart(
                    entries: courtEntries,
                    centerValue: '${snapshot.activeCaseCount}',
                    centerLabel: 'active',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            VdSectionHeader(
              title: 'Recent activity',
              subtitle: 'From local documents, tasks and payment entries',
            ),
            VdCard(
              padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
              child: activity.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'No recent local activity to show yet.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    )
                  : Column(
                      children: [
                        for (final item in activity) _ActivityRow(item: item),
                      ],
                    ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onOpenAssistant,
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: const Text('Open assistant'),
                ),
                OutlinedButton.icon(
                  onPressed: onOpenInsights,
                  icon: const Icon(Icons.insights_rounded, size: 18),
                  label: const Text('Practice insights'),
                ),
                OutlinedButton.icon(
                  onPressed: onOpenClients,
                  icon: const Icon(Icons.people_alt_rounded, size: 18),
                  label: const Text('Open Client 360'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _hero(BuildContext context, String name, TextTheme textTheme) {
    final hour = (now ?? snapshot.asOf).hour;
    final greeting = PracticeLabels.of(context, greetingForHour(hour));
    final scaled = MediaQuery.textScalerOf(context).scale(14);
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth - 24 - scaled * 10.8;
        final artWidth = available < 100
            ? 0.0
            : (constraints.maxWidth * .46).clamp(
                100.0,
                available.clamp(100.0, 204.0),
              );
        final showArt = artWidth > 0;
        return Container(
          constraints: BoxConstraints(minHeight: artWidth * .73 + 8),
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFEDE6FF), Color(0xFFF3ECFF), Color(0xFFE1D5FF)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(VdRadii.cardLarge),
            border: Border.all(color: const Color(0xFFE2DAFF)),
            boxShadow: VdShadows.soft,
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              if (showArt)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: ExcludeSemantics(
                    child: VdCourtIllustration(
                      width: artWidth,
                      height: artWidth * .73,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth - 24 - artWidth,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$greeting,\n$name',
                        style: const TextStyle(
                          fontSize: 22,
                          color: VdColors.textPrimary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          height: 1.14,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        PracticeLabels.of(
                          context,
                          'Here is your practice overview for today.',
                        ),
                        style: textTheme.bodyMedium?.copyWith(
                          color: VdColors.inkMuted,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _askCard(BuildContext context) {
    return Semantics(
      button: true,
      label: PracticeLabels.of(context, 'Ask VakilDesk'),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpenAssistant,
          borderRadius: BorderRadius.circular(VdRadii.cardLarge),
          child: Ink(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFE6DBFF), Color(0xFFDACBFF)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: BorderRadius.circular(VdRadii.cardLarge),
              border: Border.all(color: const Color(0xFFDCD2FF)),
            ),
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: VdColors.surface,
                    borderRadius: BorderRadius.circular(13),
                    boxShadow: VdShadows.soft,
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    color: VdColors.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PracticeLabels.of(context, 'Ask VakilDesk'),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        PracticeLabels.of(
                          context,
                          'Find cases, check hearings, create tasks and more.',
                        ),
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(fontSize: 12.5, height: 1.3),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Voice input',
                  onPressed: onOpenVoice ?? onOpenAssistant,
                  icon: const Icon(Icons.mic_none_rounded, color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickActions(BuildContext context) {
    final actions = [
      (label: 'Cases', icon: Icons.folder_copy_rounded, onTap: onOpenCases),
      (
        label: 'Client 360',
        icon: Icons.people_alt_rounded,
        onTap: onOpenClients,
      ),
      (
        label: 'Accounting',
        icon: Icons.account_balance_wallet_rounded,
        onTap: onOpenAccounting ?? onOpenClients,
      ),
      (
        label: 'Documents',
        icon: Icons.description_rounded,
        onTap: onOpenDocuments ?? onOpenCases,
      ),
    ];
    if (MediaQuery.textScalerOf(context).scale(12) > 16) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final action in actions)
            OutlinedButton.icon(
              onPressed: action.onTap,
              icon: Icon(action.icon),
              label: Text(PracticeLabels.of(context, action.label)),
            ),
        ],
      );
    }
    return Row(
      children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _QuickAction(
              label: PracticeLabels.of(context, actions[i].label),
              icon: actions[i].icon,
              onTap: actions[i].onTap,
            ),
          ),
        ],
      ],
    );
  }

  Widget _guidedDemoCard(BuildContext context) {
    return VdCard(
      color: VdColors.lavenderSoft,
      borderColor: const Color(0xFFDCD3FF),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scaled = MediaQuery.textScalerOf(context).scale(14);
          final showArt = constraints.maxWidth >= 330 && scaled <= 17.5;
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const VdStatusBadge(
                label: 'Evaluation guide',
                tone: VdTone.primary,
                icon: Icons.science_outlined,
              ),
              const SizedBox(height: 10),
              Text(
                'Try the fictional guided demo',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                'Walk through Aarav Test (104/2026) and Meera Demo (205/2026) using synthetic records only.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onOpenGuidedDemo,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.play_arrow_rounded, size: 18),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Open demo guide',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
          if (!showArt) return content;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: content),
              const SizedBox(width: 8),
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: VdCourtIllustration(width: 92, height: 82),
              ),
            ],
          );
        },
      ),
    );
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

  static String _entrySummary(List<VdChartEntry> entries) =>
      entries.map((entry) => '${entry.label}: ${entry.value}').join(', ');

  static String _conflictSummary(List<HearingConflict> conflicts) {
    final first = conflicts.first;
    final others = conflicts.length > 1
        ? ' (+${conflicts.length - 1} more dates)'
        : '';
    return '${formatShortDate(first.date)}: ${first.items.map((item) => item.caseNumber).join(', ')}$others';
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Open $label',
      child: Material(
        color: VdColors.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            decoration: BoxDecoration(
              color: VdColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: VdColors.border),
              boxShadow: VdShadows.soft,
            ),
            padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: VdColors.lavender,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: VdColors.primary, size: 19),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 16,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: VdColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HearingTile extends StatelessWidget {
  const _HearingTile({required this.hearing, required this.onTap});

  final HearingItem hearing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final date = hearing.date;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(VdRadii.card),
        child: Ink(
          decoration: BoxDecoration(
            color: VdColors.surface,
            borderRadius: BorderRadius.circular(VdRadii.card),
            border: Border.all(color: VdColors.border),
            boxShadow: VdShadows.card,
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 5,
                  decoration: const BoxDecoration(
                    color: VdColors.primary,
                    borderRadius: BorderRadius.horizontal(
                      left: Radius.circular(VdRadii.card),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: VdColors.lavender,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                date == null
                                    ? 'Date n/a'
                                    : PracticeLabels.date(context, date),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: VdColors.deep,
                                ),
                              ),
                            ),
                            Text(
                              PracticeLabels.of(context, 'Time not specified'),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (hearing.isDiaryEntry)
                              VdStatusBadge(
                                label: PracticeLabels.of(context, 'Diary'),
                                tone: VdTone.warning,
                              )
                            else
                              VdStatusBadge(
                                label: hearing.status.isEmpty
                                    ? 'Recorded'
                                    : hearing.status,
                                tone: VdTone.success,
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          hearing.caseNumber.isEmpty
                              ? 'Diary hearing'
                              : hearing.caseNumber,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hearing.clientName.trim().isEmpty
                              ? 'Client not linked'
                              : hearing.clientName,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: VdColors.textPrimary,
                          ),
                        ),
                        if (hearing.courtName.trim().isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            hearing.courtName,
                            style: const TextStyle(
                              fontSize: 12,
                              color: VdColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: VdColors.textSecondary,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.item});

  final ActivityItem item;

  @override
  Widget build(BuildContext context) {
    final icon = switch (item.kind) {
      'document' => Icons.description_rounded,
      'task' => Icons.task_alt_rounded,
      'payment' => Icons.payments_rounded,
      _ => Icons.circle,
    };
    final tone = item.kind == 'payment' ? VdTone.success : VdTone.primary;
    final colors = switch (tone) {
      VdTone.success => (VdColors.success, VdColors.successSoft),
      _ => (VdColors.deep, VdColors.lavender),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: colors.$2,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 17, color: colors.$1),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: VdColors.textPrimary,
                  ),
                ),
                Text(
                  item.subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: VdColors.textSecondary,
                  ),
                ),
                if (item.date != null)
                  Text(
                    formatShortDate(dateOnly(item.date!)),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: VdColors.inkMuted,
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
