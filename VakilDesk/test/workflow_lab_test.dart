import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/ecourts/policies/workflow_lab.dart';

void main() {
  test('four strategies observe one reproducible independent calendar', () {
    const workload = Workload();
    final a = workload.compare(), b = workload.compare();
    expect(a.length, 4);
    expect(a.map((v) => v.metrics), b.map((v) => v.metrics));
    for (final key in ['postponements', 'scheduleClashes']) {
      expect(a.map((r) => r.metrics[key]).toSet(), hasLength(1));
    }
    for (final r in a) {
      final m = r.metrics;
      expect(m['requests']! + m['unusedCredits']!, 168);
      expect(m['delayed'], lessThanOrEqualTo(m['detected']!));
      expect(m['recoveries'], lessThanOrEqualTo(m['failures']!));
      expect(r.lastDay.where((d) => d.request).length, lessThanOrEqualTo(8));
    }
    expect(a.last.metrics['backoffs'], greaterThan(0));
    expect(
      const Workload(seed: 42).compare().first.metrics,
      isNot(a.first.metrics),
    );
    expect(() => const Workload(count: 10000).compare(), throwsArgumentError);
  });
  test('priority, duplicates, backoff and cycle cap', () {
    const engine = RefreshPlanner(Strategy.resilient);
    const urgent = RefreshInput(id: 2, daysUntil: 1, age: 1, priority: true);
    const old = RefreshInput(id: 1, daysUntil: 15, age: 5);
    const failed = RefreshInput(
      id: 3,
      daysUntil: 0,
      age: 8,
      failures: 2,
      daysSinceAttempt: 3,
    );
    final plan = engine.plan(
      [old, failed, urgent, urgent],
      credits: 9,
      cycleLimit: 1,
    );
    expect(plan, hasLength(3));
    expect(plan.singleWhere((r) => r.request).id, 2);
    expect(plan.singleWhere((r) => r.id == 3).backoff, isTrue);
    expect(plan.singleWhere((r) => r.id == 1).reason, contains('cycle cap'));
    expect(
      engine
          .plan([old, urgent], credits: 0, cycleLimit: 5)
          .any((r) => r.request),
      isFalse,
    );
    expect(
      engine
          .plan([urgent], credits: 1, cycleLimit: 1, available: false)
          .single
          .reason,
      contains('unavailable'),
    );
    expect(
      engine
          .plan(
            [old, const RefreshInput(id: 1, daysUntil: 1, age: 5)],
            credits: 9,
            cycleLimit: 1,
          )
          .single
          .request,
      isFalse,
    );
  });
  test('outage, conflicting data, zero budget and persistent failures cannot fabricate observations', () {
    for (final run in const Workload(days: 1, outageDay: 1).compare()) {
      expect(run.metrics['requests'], 0);
    }
    for (final run in const Workload(credits: 0).compare()) {
      expect(run.metrics['requests'], 0);
      expect(run.metrics['unseen'], greaterThan(0));
    }
    for (final scenario in [
      const Workload(failurePercent: 100),
      const Workload(failurePercent: 0, conflictPercent: 100),
    ]) {
      for (final run in scenario.compare()) {
        expect(run.metrics['requests'], run.metrics['failures']);
        expect(run.metrics['detected'], 0);
        expect(run.metrics['recoveries'], 0);
      }
    }
  });
  test('search benchmark counts disambiguation and negative controls', () {
    expect(retrievalTrial(), {
      'queries': 4,
      'initialAmbiguities': 3,
      'extraSteps': 5,
      'resolvedCandidates': 4,
      'negativePairs': 12,
      'blockedPairs': 12,
    });
  });
}
