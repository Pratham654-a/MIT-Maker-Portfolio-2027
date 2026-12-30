import { useCallback, useEffect, useRef, useState } from 'react';
import type { BenchmarkOutput } from '../engine/benchmark';
import { ALGORITHMS, type AlgorithmResult, type Scenario } from '../engine/scheduler/model';
import type { BenchmarkJobPayload, SingleJobPayload, WorkerRequest, WorkerResponse } from '../workers/protocol';

export interface WorkerProgress {
  running: boolean;
  completed: number;
  total: number;
  message: string;
}

const IDLE: WorkerProgress = { running: false, completed: 0, total: 0, message: '' };

export interface SingleRunOutput {
  scenario: Scenario;
  result: AlgorithmResult;
}

type Pending =
  | { kind: 'benchmark'; resolve: (value: BenchmarkOutput) => void; reject: (err: Error) => void }
  | { kind: 'single'; resolve: (value: SingleRunOutput) => void; reject: (err: Error) => void };

let jobCounter = 0;

/**
 * Runs benchmarks and single-algorithm simulations in a dedicated Web Worker so the
 * interface stays responsive. Supports progress reporting and cooperative cancellation.
 */
export function useSimulationWorker() {
  const workerRef = useRef<Worker | null>(null);
  const pendingRef = useRef<Map<string, Pending>>(new Map());
  const progressRef = useRef<Record<string, { completed: number; total: number; message: string }>>({});
  const [progress, setProgress] = useState<WorkerProgress>(IDLE);
  const [error, setError] = useState<string | null>(null);

  const ensureWorker = useCallback((): Worker => {
    if (workerRef.current) return workerRef.current;
    const worker = new Worker(new URL('../workers/simulation.worker.ts', import.meta.url), { type: 'module' });
    worker.onmessage = (event: MessageEvent<WorkerResponse>) => {
      const msg = event.data;
      if (msg.type === 'progress') {
        progressRef.current[msg.jobId] = { completed: msg.completed, total: msg.total, message: msg.message };
        setProgress({ running: true, completed: msg.completed, total: msg.total, message: msg.message });
        return;
      }
      const pending = pendingRef.current.get(msg.jobId);
      if (!pending) return;
      pendingRef.current.delete(msg.jobId);
      delete progressRef.current[msg.jobId];
      setProgress(IDLE);
      if (msg.type === 'error') {
        setError(msg.message);
        pending.reject(new Error(msg.message));
      } else if (msg.type === 'benchmark-done' && pending.kind === 'benchmark') {
        pending.resolve(msg.benchmark);
      } else if (msg.type === 'single-done' && pending.kind === 'single') {
        pending.resolve({ scenario: msg.scenario, result: msg.result });
      }
    };
    worker.onerror = (event: ErrorEvent) => {
      const message = event.message || 'Simulation worker crashed.';
      setError(message);
      setProgress(IDLE);
      for (const pending of pendingRef.current.values()) pending.reject(new Error(message));
      pendingRef.current.clear();
      worker.terminate();
      workerRef.current = null;
      progressRef.current = {};
    };
    workerRef.current = worker;
    return worker;
  }, []);

  useEffect(() => {
    const pending = pendingRef.current;
    return () => {
      workerRef.current?.terminate();
      workerRef.current = null;
      for (const job of pending.values()) job.reject(new Error('Worker terminated.'));
      pending.clear();
    };
  }, []);

  const nextJobId = () => {
    jobCounter += 1;
    return `job-${Date.now()}-${jobCounter}`;
  };

  const runBenchmarkJob = useCallback(
    (payload: BenchmarkJobPayload): Promise<BenchmarkOutput> => {
      const worker = ensureWorker();
      const jobId = nextJobId();
      setError(null);
      progressRef.current[jobId] = { completed: 0, total: payload.seeds.length * ALGORITHMS.length, message: 'Preparing scenario…' };
      setProgress({ running: true, completed: 0, total: payload.seeds.length * ALGORITHMS.length, message: 'Preparing scenario…' });
      return new Promise<BenchmarkOutput>((resolve, reject) => {
        pendingRef.current.set(jobId, { kind: 'benchmark', resolve, reject });
        const message: WorkerRequest = { type: 'benchmark', jobId, payload };
        worker.postMessage(message);
      });
    },
    [ensureWorker],
  );

  const runSingleJob = useCallback(
    (payload: SingleJobPayload): Promise<SingleRunOutput> => {
      const worker = ensureWorker();
      const jobId = nextJobId();
      setError(null);
      setProgress({ running: true, completed: 0, total: 1, message: 'Running simulation…' });
      return new Promise<SingleRunOutput>((resolve, reject) => {
        pendingRef.current.set(jobId, { kind: 'single', resolve, reject });
        const message: WorkerRequest = { type: 'single', jobId, payload };
        worker.postMessage(message);
      });
    },
    [ensureWorker],
  );

  const cancel = useCallback(() => {
    const worker = workerRef.current;
    if (!worker) return;
    for (const [jobId, pending] of pendingRef.current) {
      if (pending.kind === 'benchmark') {
        const message: WorkerRequest = { type: 'cancel', jobId };
        worker.postMessage(message);
        setProgress((p) => ({ ...p, message: 'Cancelling…' }));
      }
    }
  }, []);

  /** Terminate the worker entirely (used by the single-run page to hard-reset). */
  const reset = useCallback(() => {
    workerRef.current?.terminate();
    workerRef.current = null;
    for (const pending of pendingRef.current.values()) pending.reject(new Error('Run cancelled.'));
    pendingRef.current.clear();
    progressRef.current = {};
    setProgress(IDLE);
    setError(null);
  }, []);

  return { progress, error, runBenchmarkJob, runSingleJob, cancel, reset };
}
