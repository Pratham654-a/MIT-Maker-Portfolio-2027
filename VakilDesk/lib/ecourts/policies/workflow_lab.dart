import 'dart:math';

import '../services/case_directory.dart';

enum Strategy {
  fixed('Fixed interval'),
  proximity('Hearing proximity'),
  adaptive('Adaptive'),
  resilient('Failure-aware adaptive');

  final String label;
  const Strategy(this.label);
}

class RefreshInput {
  final int id, daysUntil, age, failures, daysSinceAttempt;
  final bool review, priority, active;
  (int, int, int, int, bool, bool, bool) get facts =>
      (daysUntil, age, failures, daysSinceAttempt, review, priority, active);
  const RefreshInput({
    required this.id,
    required this.daysUntil,
    required this.age,
    this.failures = 0,
    this.daysSinceAttempt = 0,
    this.review = false,
    this.priority = false,
    this.active = true,
  });
}

typedef RefreshDecision = ({
  int id,
  int rank,
  bool request,
  bool backoff,
  String reason,
});

class RefreshPlanner {
  final Strategy strategy;
  final int fixedDays, urgentDays, staleDays;
  const RefreshPlanner(
    this.strategy, {
    this.fixedDays = 3,
    this.urgentDays = 2,
    this.staleDays = 5,
  });

  List<RefreshDecision> plan(
    Iterable<RefreshInput> inputs, {
    required int credits,
    required int cycleLimit,
    bool available = true,
  }) {
    if (credits < 0 ||
        cycleLimit < 0 ||
        fixedDays < 1 ||
        urgentDays < 0 ||
        staleDays < 1) {
      throw ArgumentError('Invalid refresh constraints');
    }
    final seen = <int, RefreshInput>{};
    final conflicts = <int>{};
    for (final s in inputs) {
      final prior = seen[s.id];
      if (prior != null && prior.facts != s.facts) conflicts.add(s.id);
      seen[s.id] = s;
    }
    RefreshDecision score(RefreshInput s) {
      final near = s.daysUntil <= urgentDays;
      final stale = s.age >= staleDays;
      final prefix = stale ? 'Stale. ' : '';
      RefreshDecision skip(String why, {bool backoff = false}) => (
        id: s.id,
        rank: 0,
        request: false,
        backoff: backoff,
        reason: '$prefix$why',
      );
      if (conflicts.contains(s.id)) return skip('Conflicting duplicate input');
      if (!s.active) return skip('Inactive case');
      if (!available) return skip('Provider unavailable');
      if (strategy == Strategy.resilient && s.failures > 0) {
        final wait = 1 << min(s.failures, 3);
        if (s.daysSinceAttempt < wait) {
          return skip(
            'Backoff after ${s.failures} failures. Wait ${wait - s.daysSinceAttempt} day(s).',
            backoff: true,
          );
        }
      }
      final adaptive =
          strategy == Strategy.adaptive || strategy == Strategy.resilient;
      final interval = switch (strategy) {
        Strategy.fixed => fixedDays,
        Strategy.proximity => near ? 1 : staleDays,
        _ => s.priority || s.review || near ? 1 : fixedDays,
      };
      if (s.age < interval && !stale) {
        return skip('Within $interval day interval');
      }
      final rank =
          s.age +
          1 +
          (strategy != Strategy.fixed && near ? 8 : 0) +
          (adaptive
              ? (s.priority ? 12 : 0) + (s.review ? 6 : 0) + (stale ? 10 : 0)
              : 0);
      return (
        id: s.id,
        rank: rank,
        request: true,
        backoff: false,
        reason: [
          '${s.age}d since success',
          if (stale) 'stale',
          if (strategy != Strategy.fixed && near) 'hearing near or overdue',
          if (adaptive && s.priority) 'user priority',
          if (adaptive && s.review) 'review open',
        ].join(' · '),
      );
    }

    final ranked = seen.values.map(score).toList()
      ..sort(
        (a, b) =>
            a.rank == b.rank ? a.id.compareTo(b.id) : b.rank.compareTo(a.rank),
      );
    final capacity = min(credits, cycleLimit);
    return [
      for (final (index, row) in ranked.indexed)
        if (!row.request || index < capacity)
          row
        else
          (
            id: row.id,
            rank: row.rank,
            request: false,
            backoff: false,
            reason:
                '${row.reason} · ${credits <= cycleLimit ? 'daily budget' : 'cycle cap'} reached',
          ),
    ];
  }
}

class Workload {
  final int count,
      days,
      frequency,
      postponePercent,
      failurePercent,
      credits,
      cycleLimit,
      seed,
      outageDay,
      conflictPercent;
  const Workload({
    this.count = 25,
    this.days = 21,
    this.frequency = 7,
    this.postponePercent = 30,
    this.failurePercent = 20,
    this.credits = 8,
    this.cycleLimit = 12,
    this.seed = 141,
    this.outageDay = 5,
    this.conflictPercent = 5,
  });
  Map<String, int> get parameters => {
    'cases': count,
    'days': days,
    'hearingInterval': frequency,
    'postponePercent': postponePercent,
    'failurePercent': failurePercent,
    'dailyCredits': credits,
    'cycleCap': cycleLimit,
    'seed': seed,
    'outageDay': outageDay,
    'conflictPercent': conflictPercent,
  };

  List<LabResult> compare() {
    if (count < 1 ||
        count > 100 ||
        days < 1 ||
        days > 60 ||
        frequency < 1 ||
        frequency > 30 ||
        credits < 0 ||
        credits > 100 ||
        cycleLimit < 0 ||
        cycleLimit > 100 ||
        [
          postponePercent,
          failurePercent,
          conflictPercent,
        ].any((x) => x < 0 || x > 100)) {
      throw ArgumentError('Invalid or excessive simulation');
    }
    // Generate one exogenous calendar and one provider outcome per case-day.
    // Policies cannot consume random numbers or change each other's workload.
    final rng = Random(seed);
    final first = List.generate(count, (_) => 1 + rng.nextInt(frequency));
    final actual = List.of(first);
    var postponed = 0, clashes = 0;
    final calendar = <List<({int next, bool failed, bool conflict})>>[];
    for (var d = 1; d <= days; d++) {
      for (var i = 0; i < count; i++) {
        if (actual[i] == d && rng.nextInt(100) < postponePercent) {
          actual[i] += 1 + rng.nextInt(3);
          postponed++;
        }
      }
      clashes += max(0, actual.where((day) => day == d).length - 1);
      calendar.add(
        List.generate(count, (i) {
          if (actual[i] == d) actual[i] += frequency;
          return (
            next: actual[i],
            failed: rng.nextInt(100) < failurePercent,
            conflict: rng.nextInt(100) < conflictPercent,
          );
        }),
      );
    }
    LabResult run(Strategy strategy) {
      final planner = RefreshPlanner(strategy);
      final cases = first.map((day) => _Case(day)).toList();
      final queue = <int>{};
      int requests = 0,
          failures = 0,
          recoveries = 0,
          reviews = 0,
          conflicts = 0,
          delayed = 0,
          detected = 0,
          wait = 0,
          stale = 0,
          exhausted = 0,
          backoffs = 0;
      List<RefreshDecision> last = [];
      for (var d = 1; d <= days; d++) {
        // A single fictional reviewer handles at most two pending cases per day.
        queue.removeAll(queue.take(2).toList());
        final events = calendar[d - 1];
        for (var i = 0; i < count; i++) {
          if (events[i].next != cases[i].known) cases[i].unseenSince ??= d;
        }
        last = planner.plan(
          [
            for (var i = 0; i < count; i++)
              RefreshInput(
                id: i,
                daysUntil: cases[i].known - d,
                age: d - cases[i].success,
                failures: cases[i].failures,
                daysSinceAttempt: d - cases[i].attempt,
                review: queue.contains(i),
                priority: i == 0,
              ),
          ],
          credits: credits,
          cycleLimit: cycleLimit,
          available: d != outageDay,
        );
        final start = requests;
        for (final decision in last) {
          if (!decision.request) {
            if (decision.backoff) backoffs++;
            continue;
          }
          final i = decision.id;
          final c = cases[i];
          c.attempt = d;
          requests++;
          if (events[i].failed || events[i].conflict) {
            if (events[i].conflict && !events[i].failed) conflicts++;
            failures++;
            c.failures++;
            continue;
          }
          if (c.failures > 0) recoveries++;
          c.failures = 0;
          c.success = d;
          if (c.unseenSince != null) {
            final lag = d - c.unseenSince!;
            wait += lag;
            if (lag > 0) delayed++;
            detected++;
            c.unseenSince = null;
            c.known = events[i].next;
            if (queue.add(i)) reviews++;
          }
        }
        if (requests - start == credits && d != outageDay) exhausted++;
        stale += cases.where((c) => d - c.success >= planner.staleDays).length;
      }
      return LabResult(strategy, {
        'requests': requests,
        'unusedCredits': days * credits - requests,
        'budgetDays': exhausted,
        'failures': failures,
        'recoveries': recoveries,
        'backoffs': backoffs,
        'conflictingResponses': conflicts,
        'postponements': postponed,
        'scheduleClashes': clashes,
        'staleCaseDays': stale,
        'detected': detected,
        'delayed': delayed,
        'delayDays': wait,
        'unseen': cases.where((c) => c.unseenSince != null).length,
        'reviews': reviews,
        'pending': queue.length,
      }, last);
    }

    return Strategy.values.map(run).toList();
  }
}

class _Case {
  int known, success = 0, attempt = 0, failures = 0;
  int? unseenSince;
  _Case(this.known);
}

class LabResult {
  final Strategy strategy;
  final Map<String, int> metrics;
  final List<RefreshDecision> lastDay;
  LabResult(this.strategy, this.metrics, this.lastDay);
}

Map<String, int> retrievalTrial() {
  final catalog = SyntheticDirectory();
  int ambiguous = 0, steps = 0, resolved = 0, prevented = 0;
  for (final c in syntheticRegister) {
    var result = catalog.search(c.key.number.toString());
    if (result.identity == MatchState.ambiguous) {
      ambiguous++;
      steps++;
      result = catalog.search(c.number);
      if (result.identity == MatchState.ambiguous) {
        steps++;
        result = catalog.search(c.number, court: c.court);
      }
    }
    if (result.candidates.length == 1 && result.candidates.single.id == c.id) {
      resolved++;
    }
    for (final other in syntheticRegister.where((x) => x.id != c.id)) {
      if (c.compare({
            'caseNumber': other.number,
            'clientName': other.party,
            'courtName': other.court,
          }) ==
          MatchState.conflicting) {
        prevented++;
      }
    }
  }
  final n = syntheticRegister.length;
  return {
    'queries': n,
    'initialAmbiguities': ambiguous,
    'extraSteps': steps,
    'resolvedCandidates': resolved,
    'negativePairs': n * (n - 1),
    'blockedPairs': prevented,
  };
}
