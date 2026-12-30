/// <reference lib="webworker" />
import { createBenchmarkRunner, type BenchmarkRunner } from '../engine/benchmark';
import { runAlgorithm } from '../engine/scheduler/algorithms';
import { prepareScenario, sanitizeWeights, DEFAULT_OBJECTIVE_WEIGHTS } from '../engine/scheduler/model';
import { generateCapacity, generateWorkload, sanitizeConfig } from '../engine/workload';
import type { BenchmarkJobPayload, SingleJobPayload, WorkerRequest, WorkerResponse } from './protocol';

const ctx = self as unknown as DedicatedWorkerGlobalScope;
const runners = new Map<string, BenchmarkRunner>();
const cancelRequests = new Set<string>();
const queued = new Set<string>();
// Serialise benchmark jobs so two heavy runs cannot fight for the same thread.
let queue: Promise<void> = Promise.resolve();

function post(message: WorkerResponse): void {
  ctx.postMessage(message);
}

function errorMessage(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

const tick = () => new Promise<void>((resolve) => setTimeout(resolve, 0));

async function runBenchmarkJob(jobId: string, payload: BenchmarkJobPayload): Promise<void> {
  const runner = createBenchmarkRunner({
    config: payload.config,
    customTasks: payload.customTasks ?? undefined,
    events: payload.events,
    weights: payload.weights,
    seeds: payload.seeds,
    onProgress: (completed, total, message) => post({ type: 'progress', jobId, completed, total, message }),
    shouldCancel: () => cancelRequests.has(jobId),
  });
  runners.set(jobId, runner);
  let step = runner.step();
  while (!step.done) {
    await tick();
    if (cancelRequests.has(jobId)) runner.cancel();
    step = runner.step();
  }
  runners.delete(jobId);
  cancelRequests.delete(jobId);
  post({ type: 'benchmark-done', jobId, benchmark: runner.result() });
}

function runSingleJob(jobId: string, payload: SingleJobPayload): void {
  const config = sanitizeConfig({ ...payload.config, seed: payload.config.seed });
  const weights = sanitizeWeights(payload.weights ?? DEFAULT_OBJECTIVE_WEIGHTS);
  const tasks = payload.customTasks ?? generateWorkload(config);
  const scenario = prepareScenario(config, generateCapacity(config), tasks, payload.events);
  const result = runAlgorithm(payload.algorithm, scenario, { includeDetails: true, weights });
  post({ type: 'single-done', jobId, scenario, result });
}

ctx.onmessage = (event: MessageEvent<WorkerRequest>) => {
  const msg = event.data;
  if (!msg || typeof msg !== 'object') return;
  if (msg.type === 'cancel') {
    if (!queued.has(msg.jobId)) return;
    cancelRequests.add(msg.jobId);
    runners.get(msg.jobId)?.cancel();
    return;
  }
  if (msg.type === 'single') {
    try {
      runSingleJob(msg.jobId, msg.payload);
    } catch (err) {
      post({ type: 'error', jobId: msg.jobId, message: errorMessage(err) });
    }
    return;
  }
  if (msg.type === 'benchmark') {
    queued.add(msg.jobId);
    queue = queue
      .then(() => runBenchmarkJob(msg.jobId, msg.payload))
      .catch((err: unknown) => {
        runners.delete(msg.jobId);
        cancelRequests.delete(msg.jobId);
        post({ type: 'error', jobId: msg.jobId, message: errorMessage(err) });
      })
      .finally(() => queued.delete(msg.jobId));
  }
};
