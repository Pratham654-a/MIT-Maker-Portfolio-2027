import type { BenchmarkOutput } from '../engine/benchmark';
import type { AlgorithmId, AlgorithmResult, FailureEvent, ObjectiveWeights, Scenario } from '../engine/scheduler/model';
import type { Task, WorkloadConfig } from '../engine/workload';

export interface BenchmarkJobPayload {
  config: WorkloadConfig;
  customTasks: Task[] | null;
  events: FailureEvent[];
  weights: ObjectiveWeights;
  seeds: number[];
}

export interface SingleJobPayload {
  algorithm: AlgorithmId;
  config: WorkloadConfig;
  customTasks: Task[] | null;
  events: FailureEvent[];
  weights: ObjectiveWeights;
}

export type WorkerRequest =
  | { type: 'benchmark'; jobId: string; payload: BenchmarkJobPayload }
  | { type: 'single'; jobId: string; payload: SingleJobPayload }
  | { type: 'cancel'; jobId: string };

export type WorkerResponse =
  | { type: 'progress'; jobId: string; completed: number; total: number; message: string }
  | { type: 'benchmark-done'; jobId: string; benchmark: BenchmarkOutput }
  | { type: 'single-done'; jobId: string; scenario: Scenario; result: AlgorithmResult }
  | { type: 'error'; jobId: string; message: string };
