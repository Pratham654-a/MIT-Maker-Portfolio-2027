import { DEFAULT_WORKLOAD_CONFIG, generateCapacity, generateWorkload, sanitizeConfig, type Task, type WorkloadConfig } from './workload';
import { prepareScenario, sanitizeEvents, type FailureEvent, type Scenario } from './scheduler/model';

/**
 * Deterministic scenario builder shared by pages that run simulations in the main
 * thread (comparison, rescue, finance, traces). Mirrors the worker so identical
 * configuration, imported tasks and events produce the same scenario.
 */
export function buildScenario(
  workload: WorkloadConfig,
  customTasks: Task[] | null | undefined,
  events: FailureEvent[],
): Scenario {
  const cfg = sanitizeConfig(workload);
  const tasks = customTasks ?? generateWorkload(cfg);
  return prepareScenario(cfg, generateCapacity(cfg), tasks, sanitizeEvents(events, cfg.periods));
}

/** Hand-checkable example. The reduction leaves 100, 500 and 500 available. */
export function rescueExample(): Scenario {
  const task: Task = {
    id: 'Flexible', index: 0, arrivalTime: 0, deadline: 2, tokens: 150, priority: 1, flexible: true,
    category: 'Document processing', status: 'pending', retryCount: 0, failureProbability: 0,
  };
  return buildScenario({
    ...DEFAULT_WORKLOAD_CONFIG, taskCount: 2, periods: 3, fixedUtilisation: 0, failureRate: 0,
    capacityDistribution: 'uniform', totalCapacity: 1500,
  }, [task, { ...task, id: 'Urgent', index: 1, tokens: 40, priority: 5, deadline: 0, flexible: false }],
  [{ id: 'first', type: 'capacity-reduction', startPeriod: 0, endPeriod: 0, magnitude: 0.8 }]);
}
