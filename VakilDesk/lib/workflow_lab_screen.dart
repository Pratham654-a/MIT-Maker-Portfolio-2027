import 'master_c/labels.dart';

import 'package:material_ui/material_ui.dart';

import 'ecourts/policies/workflow_lab.dart';
import 'master_c/theme/vd_theme.dart';
import 'master_c/widgets/vd_widgets.dart';

class LabButton extends StatelessWidget {
  const LabButton({super.key, this.enabled = true});
  final bool enabled;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: enabled
        ? () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const WorkflowLabScreen()),
          )
        : null,
    icon: const Icon(Icons.science_outlined),
    label: Text(PracticeLabels.of(context, 'Workflow simulation lab')),
  );
}

class WorkflowLabScreen extends StatefulWidget {
  const WorkflowLabScreen({super.key});
  @override
  State<WorkflowLabScreen> createState() => _LabState();
}

enum LabScenario {
  routine('Routine workload', Workload(), 4),
  intensive(
    'Hearing-intensive',
    Workload(count: 50, frequency: 3, credits: 12),
    8,
  ),
  restricted('Restricted budget', Workload(credits: 4), 0),
  unreliable('High source failure', Workload(failurePercent: 50), 4);

  const LabScenario(this.label, this.workload, this.otherCredits);
  final String label;
  final Workload workload;
  final int otherCredits;
}

class _LabState extends State<WorkflowLabScreen> {
  int count = 25,
      days = 21,
      interval = 7,
      postpone = 30,
      failure = 20,
      credits = 8,
      seed = 141,
      alternative = 4;
  bool outage = true, conflicts = true;
  List<LabResult>? first, second;

  LabScenario? scenario = LabScenario.routine;
  void preset(LabScenario next) => change(() {
    scenario = next;
    final w = next.workload;
    count = w.count;
    days = w.days;
    interval = w.frequency;
    postpone = w.postponePercent;
    failure = w.failurePercent;
    credits = w.credits;
    seed = w.seed;
    alternative = next.otherCredits;
    outage = w.outageDay == 5;
    conflicts = w.conflictPercent == 5;
  });

  void change(VoidCallback edit) => setState(() {
    scenario = null;
    edit();
    first = null;
    second = null;
  });

  Widget option(
    String label,
    int selected,
    List<int> options,
    ValueChanged<int> apply,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            PracticeLabels.of(context, label),
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: VdColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        DropdownButton<int>(
          key: ValueKey(label),
          value: selected,
          borderRadius: BorderRadius.circular(14),
          items: [
            for (final v in options)
              DropdownMenuItem(value: v, child: Text('$v')),
          ],
          onChanged: (v) {
            if (v != null) change(() => apply(v));
          },
        ),
      ],
    ),
  );

  void simulate() {
    List<LabResult> trial(int budget) => Workload(
      count: count,
      days: days,
      frequency: interval,
      postponePercent: postpone,
      failurePercent: failure,
      credits: budget,
      seed: seed,
      outageDay: outage ? 5 : 0,
      conflictPercent: conflicts ? 5 : 0,
    ).compare();
    setState(() {
      first = trial(credits);
      second = trial(alternative);
    });
  }

  Widget comparison(BuildContext context, LabResult a, LabResult b) {
    final x = a.metrics, y = b.metrics;
    String l(String label) => PracticeLabels.of(context, label);
    Widget metric(String label, String key) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(l(label), style: Theme.of(context).textTheme.bodySmall),
          ),
          for (final values in [x, y])
            Expanded(
              child: Text(
                '${values[key]}',
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
        ],
      ),
    );
    Widget summary(LabResult result, int budget, String title, Color color) {
      final m = result.metrics,
          attempts = m['requests']!,
          failures = m['failures']!;
      final total = days * budget;
      final fresh = 1 - m['staleCaseDays']! / (days * count);
      final used = total == 0 ? null : attempts / total;
      String percent(double fraction) =>
          '${(fraction * 100).toStringAsFixed(1)}%';
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '$title · $budget ${l('credits/day')}  ·  ${percent(fresh)} ${l('fresh case-days')}',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: fresh,
              color: color,
              backgroundColor: VdColors.lavender,
              minHeight: 7,
              borderRadius: BorderRadius.circular(6),
              semanticsLabel: l('fresh case-days'),
              semanticsValue: percent(fresh),
            ),
            const SizedBox(height: 4),
            Text(
              '${attempts - failures} ${l('successful')} · $failures ${l('failed')} · $attempts/$total ${l('credits')}${used == null ? '' : ' (${percent(used)})'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    return VdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                l(a.strategy.label),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              VdStatusBadge(
                label: l('Fictional schedule'),
                tone: VdTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: 10),
          summary(a, credits, 'A', VdColors.primary),
          summary(b, alternative, 'B', VdColors.success),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(l('Metric details · A / B')),
            children: [
              metric('Requests', 'requests'),
              metric('Unused credits', 'unusedCredits'),
              metric('Days at budget', 'budgetDays'),
              metric('Failed requests', 'failures'),
              metric('Conflicting responses', 'conflictingResponses'),
              metric('Recoveries', 'recoveries'),
              metric('Backoff skips', 'backoffs'),
              metric('Stale case-days', 'staleCaseDays'),
              metric('Changes detected', 'detected'),
              metric('Delayed detections', 'delayed'),
              metric('Total delay in days', 'delayDays'),
              metric('Undetected at end', 'unseen'),
              metric('Reviews opened', 'reviews'),
              metric('Reviews pending', 'pending'),
            ],
          ),
          const SizedBox(height: 4),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 4),
            title: Text(
              'Day $days decisions • $credits credits',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: VdColors.textPrimary,
              ),
            ),
            children: [
              for (final d in a.lastDay)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Case ${d.id + 1} • ${d.request ? 'Request' : 'Skip'}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    d.reason,
                    style: const TextStyle(
                      fontSize: 12,
                      color: VdColors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String l(String key) => PracticeLabels.of(context, key);
    final search = first == null ? null : retrievalTrial();
    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(l('Workflow simulation lab')),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  VdStatusBadge(
                    label: l('SIMULATED RESEARCH ENVIRONMENT'),
                    tone: VdTone.primary,
                    icon: Icons.science_outlined,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l('How often should a case be checked?'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: VdColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l(
                      'Compare four policies on the same fictional schedule. No case records or live credits are used.',
                    ),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            VdSectionHeader(
              title: l('Scenario'),
              subtitle: l('Any change clears previous results.'),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final p in LabScenario.values)
                  ChoiceChip(
                    label: Text(l(p.label)),
                    selected: scenario == p,
                    onSelected: (_) => preset(p),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            VdCard(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(l('Advanced parameters')),
                subtitle: Text(
                  "${scenario == null ? '${l('Custom')} · ' : ''}$count ${l('cases')} · $days ${l('days')} · ${l('Seed')} $seed\nA / B · $credits / $alternative ${l('credits/day')}",
                ),
                children: [
                  Text(
                    l(
                      'The seed fixes the schedule and source events. Each request uses one credit.',
                    ),
                  ),

                  option('Cases', count, [10, 25, 50, 100], (n) => count = n),
                  const Divider(height: 8),
                  option('Simulated days', days, [
                    7,
                    14,
                    21,
                    30,
                  ], (n) => days = n),
                  const Divider(height: 8),
                  option('Hearing interval in days', interval, [
                    3,
                    7,
                    14,
                  ], (n) => interval = n),
                  const Divider(height: 8),
                  option('Postponement assumption (%)', postpone, [
                    0,
                    15,
                    30,
                    60,
                  ], (n) => postpone = n),
                  const Divider(height: 8),
                  option('Request failure assumption (%)', failure, [
                    0,
                    10,
                    20,
                    50,
                    100,
                  ], (n) => failure = n),
                  const Divider(height: 8),
                  option('Daily credits A', credits, [
                    0,
                    4,
                    8,
                    12,
                    20,
                  ], (n) => credits = n),
                  const Divider(height: 8),
                  option('Daily credits B', alternative, [
                    0,
                    4,
                    8,
                    12,
                    20,
                  ], (n) => alternative = n),
                  const Divider(height: 8),
                  option('Seed', seed, [7, 42, 141, 2026], (n) => seed = n),
                  SwitchListTile(
                    value: outage,
                    onChanged: (v) => change(() => outage = v),
                    title: Text(
                      l('Provider outage on day 5'),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    value: conflicts,
                    onChanged: (v) => change(() => conflicts = v),
                    title: Text(
                      l(
                        'Conflicting replies on 5% of otherwise successful draws',
                      ),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: credits == alternative ? null : simulate,
              icon: const Icon(Icons.compare_arrows_rounded, size: 19),
              label: Text(l('Compare policies')),
            ),
            if (credits == alternative)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Choose two different budgets.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: VdColors.warning,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (first != null && search != null) ...[
              const SizedBox(height: 20),
              VdSectionHeader(
                title: l('Results'),
                subtitle:
                    '${l('SIMULATED RESEARCH ENVIRONMENT')}\n${l('Seed')} $seed · $count ${l('cases')} · $days ${l('days')}\n${l('Fresh means fewer than five days since the last observation.')} ',
              ),
              Text(
                '${first!.first.metrics['postponements']} ${l('postponements')} • ${first!.first.metrics['scheduleClashes']} ${l('potential schedule clashes')}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: VdColors.deep,
                ),
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(l('Calendar and model assumptions')),
                children: [
                  VdCard(
                    color: VdColors.lavenderSoft,
                    borderColor: const Color(0xFFDCD3FF),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.summarize_outlined,
                              color: VdColors.primary,
                              size: 19,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Calendar outcome',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const SizedBox(height: 8),
                        const Text(
                          'One advocate with one daily slot. Extra same-day hearings count as clashes. One cycle per day, at most 12 requests. Each attempt costs one credit. Unused daily credits expire.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: VdColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Stale means five days since the last successful observation. Multiple unseen changes to one case count as one episode. Delay starts with the earliest unseen change. Reviews are grouped by case and two can close each morning.',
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
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < first!.length; i++) ...[
                comparison(context, first![i], second![i]),
                const SizedBox(height: 10),
              ],
              VdCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.manage_search_rounded,
                          color: VdColors.primary,
                          size: 19,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Synthetic case retrieval',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      "${search['queries']} number searches • ${search['initialAmbiguities']} ambiguous • ${search['extraSteps']} extra year or court filters • ${search['resolvedCandidates']} resolved. Blocked ${search['blockedPairs']} of ${search['negativePairs']} mismatched pairs. Small fixed fixture set, no automatic linkage.",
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
            const SizedBox(height: 16),
            const Text(
              'Laboratory fixture only. Results describe the simulated model, not court behaviour, filing outcomes or any live system.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: VdColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
