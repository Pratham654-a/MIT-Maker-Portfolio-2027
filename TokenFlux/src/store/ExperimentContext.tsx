import { ENGINE_VERSION } from '../engine/version';
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { MAX_SEEDS, type BenchmarkOutput } from '../engine/benchmark';
import { DEFAULT_PRICING, sanitizeCurrency, type PricingConfig } from '../engine/finance';
import type { PromptStats } from '../engine/export';
import { defaultExperimentConfig, materializeScenario } from '../engine/scenarios';
import { DEFAULT_OBJECTIVE_WEIGHTS, sanitizeEvents, sanitizeWeights, type FailureEvent, type ObjectiveWeights } from '../engine/scheduler/model';
import { isTokenEncoding, type TokenEncoding } from '../engine/tokenizer';
import { sanitizeConfig, type Task, type WorkloadConfig } from '../engine/workload';
import type { ExperimentConfig } from '../engine/scenarios';
import { STORAGE_KEY, clearAllOwnedKeys, readPersistedWithMigration } from '../engine/storage';

export type Theme = 'dark' | 'light';
export type ToastTone = 'info' | 'success' | 'warn' | 'error';
export interface ToastItem {
  id: number;
  message: string;
  tone: ToastTone;
}

export interface SavedExperiment {
  id: string;
  name: string;
  savedAt: string;
  scenarioId: string;
  config: ExperimentConfig;
  seeds: number[];
  pricing: PricingConfig;
  benchmark: BenchmarkOutput | null;
}

const MAX_SAVED = 20;
let lastStorageMigrationNotes: string[] = [];

interface PersistedState {
  scenarioId: string;
  config: ExperimentConfig;
  seeds: number[];
  pricing: PricingConfig;
  theme: Theme;
  encoding: TokenEncoding;
  promptStats: PromptStats | null;
  savedExperiments: SavedExperiment[];
}

function sanitizeSeeds(input: unknown, fallbackSeed: number): number[] {
  const arr = Array.isArray(input) ? input : [];
  const nums: number[] = [];
  for (const v of arr) {
    const n = Number(v);
    if (Number.isFinite(n)) {
      const s = Math.abs(Math.round(n)) % 2_147_483_647;
      if (s > 0 && !nums.includes(s)) nums.push(s);
    }
  }
  if (nums.length === 0) nums.push(Math.abs(Math.round(fallbackSeed)) % 2_147_483_647 || 1);
  return nums.slice(0, MAX_SEEDS);
}

function sanitizePricing(input: unknown, fallbackCurrency: string): PricingConfig {
  const p = (input && typeof input === 'object' ? input : {}) as Partial<PricingConfig>;
  const num = (v: unknown, fallback: number) => {
    const n = Number(v);
    return Number.isFinite(n) ? Math.max(0, n) : fallback;
  };
  return {
    currency: sanitizeCurrency(typeof p.currency === 'string' && p.currency.trim() ? p.currency : fallbackCurrency),
    inputPricePerMillion: num(p.inputPricePerMillion, DEFAULT_PRICING.inputPricePerMillion),
    outputPricePerMillion: num(p.outputPricePerMillion, DEFAULT_PRICING.outputPricePerMillion),
    overflowPricePerMillion: num(p.overflowPricePerMillion, DEFAULT_PRICING.overflowPricePerMillion),
    prepaidFixedCost: num(p.prepaidFixedCost, DEFAULT_PRICING.prepaidFixedCost),
  };
}

function sanitizePromptStats(input: unknown): PromptStats | null {
  if (!input || typeof input !== 'object') return null;
  const p = input as Partial<PromptStats>;
  const count = (v: unknown) => typeof v === 'number' && Number.isSafeInteger(v) && v >= 0 ? v : 0;
  const originalTokens = count(p.originalTokens);
  const optimisedTokens = count(p.optimisedTokens);
  const tokensSaved = originalTokens - optimisedTokens;
  return {
    encoding: String(p.encoding ?? 'o200k_base').slice(0, 24),
    mode: String(p.mode ?? 'balanced').slice(0, 24),
    originalTokens,
    optimisedTokens,
    tokensSaved,
    reductionFraction: originalTokens ? tokensSaved / originalTokens : null,
  };
}

function sanitizeLoaded(raw: unknown): PersistedState {
  const fallback = defaultExperimentConfig();
  if (!raw || typeof raw !== 'object') {
    return {
      scenarioId: 'standard-enterprise',
      config: fallback,
      seeds: [fallback.workload.seed],
      pricing: { ...DEFAULT_PRICING, currency: fallback.workload.currency },
      theme: 'dark',
      encoding: 'o200k_base',
      promptStats: null,
      savedExperiments: [],
    };
  }
  const r = raw as Partial<PersistedState>;
  const rawCfg = (r.config && typeof r.config === 'object' ? r.config : {}) as Partial<ExperimentConfig>;
  const workload = sanitizeConfig({ ...fallback.workload, ...(rawCfg.workload && typeof rawCfg.workload === 'object' ? rawCfg.workload : {}) });
  const events = sanitizeEvents(Array.isArray(rawCfg.events) ? (rawCfg.events as FailureEvent[]) : [], workload.periods);
  const weights: ObjectiveWeights = sanitizeWeights(rawCfg.weights && typeof rawCfg.weights === 'object' ? rawCfg.weights : DEFAULT_OBJECTIVE_WEIGHTS);
  const config: ExperimentConfig = {
    name: typeof rawCfg.name === 'string' && rawCfg.name.trim() ? rawCfg.name.slice(0, 80) : fallback.name,
    workload,
    events,
    weights,
  };
  const saved = Array.isArray(r.savedExperiments)
    ? (r.savedExperiments as SavedExperiment[]).filter((e) => e && typeof e === 'object' && typeof e.id === 'string' && e.config && e.config.workload).slice(0, MAX_SAVED)
    : [];
  // Scheduling and prompt costs are driven by workload.currency / overflowPricePerMillion /
  // prepaidFixedCost, while prompt costs also use input/output price assumptions. Keep the
  // pricing object aligned with the workload's canonical cost fields to avoid mixed assumptions.
  const alignedPricing = sanitizePricing(r.pricing, workload.currency);
  return {
    scenarioId: typeof r.scenarioId === 'string' ? r.scenarioId : 'standard-enterprise',
    config,
    seeds: sanitizeSeeds(r.seeds, workload.seed),
    pricing: {
      ...alignedPricing,
      currency: workload.currency,
      overflowPricePerMillion: workload.overflowPricePerMillion,
      prepaidFixedCost: workload.prepaidFixedCost,
    },
    theme: r.theme === 'light' ? 'light' : 'dark',
    encoding: isTokenEncoding(r.encoding) ? r.encoding : 'o200k_base',
    promptStats: sanitizePromptStats(r.promptStats),
    savedExperiments: saved,
  };
}

function loadPersisted(): PersistedState {
  try {
    const result = readPersistedWithMigration(window.localStorage as Storage);
    lastStorageMigrationNotes = result.notes;
    if (!result.raw) return sanitizeLoaded(null);
    return sanitizeLoaded(JSON.parse(result.raw));
  } catch {
    lastStorageMigrationNotes = ['Stored data could not be read; defaults were used.'];
    return sanitizeLoaded(null);
  }
}

interface ExperimentContextValue {
  scenarioId: string;
  config: ExperimentConfig;
  seeds: number[];
  customTasks: Task[] | null;
  customTasksName: string | null;
  pricing: PricingConfig;
  theme: Theme;
  encoding: TokenEncoding;
  promptStats: PromptStats | null;
  benchmark: BenchmarkOutput | null;
  savedExperiments: SavedExperiment[];
  toasts: ToastItem[];
  /** Notes from safe storage loading / legacy migration (shown once as a toast). */
  storageNotes: string[];
  applyPreset: (id: string) => void;
  updateExperiment: (patch: Partial<Pick<ExperimentConfig, 'name' | 'events' | 'weights'>>) => void;
  updateWorkload: (patch: Partial<WorkloadConfig>) => void;
  setSeeds: (seeds: number[]) => void;
  setCustomTasks: (tasks: Task[] | null, name?: string | null) => void;
  setPricing: (patch: Partial<PricingConfig>) => void;
  setTheme: (theme: Theme) => void;
  toggleTheme: () => void;
  setEncoding: (encoding: TokenEncoding) => void;
  setPromptStats: (stats: PromptStats | null) => void;
  setBenchmark: (benchmark: BenchmarkOutput | null) => void;
  importScenario: (input: { name: string; workload: WorkloadConfig; events: FailureEvent[]; weights: ObjectiveWeights; pricing?: PricingConfig | null }) => void;
  saveExperiment: (name: string) => SavedExperiment;
  loadSavedExperiment: (id: string) => boolean;
  deleteSavedExperiment: (id: string) => void;
  clearSavedExperiments: () => void;
  resetExperiment: () => void;
  clearAllLocalData: () => void;
  toast: (message: string, tone?: ToastTone) => void;
  dismissToast: (id: number) => void;
}

const ExperimentContext = createContext<ExperimentContextValue | null>(null);

let savedCounter = 0;

export function ExperimentProvider({ children }: { children: ReactNode }) {
  const initialRef = useRef<PersistedState | null>(null);
  if (initialRef.current === null) initialRef.current = loadPersisted();
  const initial = initialRef.current;

  const [scenarioId, setScenarioId] = useState<string>(initial.scenarioId);
  const [config, setConfig] = useState<ExperimentConfig>(initial.config);
  const [seeds, setSeedsState] = useState<number[]>(initial.seeds);
  const [customTasks, setCustomTasksState] = useState<Task[] | null>(null);
  const [customTasksName, setCustomTasksName] = useState<string | null>(null);
  const [pricing, setPricingState] = useState<PricingConfig>(initial.pricing);
  const [theme, setThemeState] = useState<Theme>(initial.theme);
  const [encoding, setEncodingState] = useState<TokenEncoding>(initial.encoding);
  const [promptStats, setPromptStats] = useState<PromptStats | null>(initial.promptStats);
  const [benchmark, setBenchmarkState] = useState<BenchmarkOutput | null>(null);
  const [savedExperiments, setSavedExperiments] = useState<SavedExperiment[]>(initial.savedExperiments);
  const [toasts, setToasts] = useState<ToastItem[]>([]);
  const [storageNotes] = useState<string[]>(() => [...lastStorageMigrationNotes]);
  const toastIdRef = useRef(0);

  useEffect(() => {
    document.documentElement.dataset.theme = theme;
  }, [theme]);

  const dismissToast = useCallback((id: number) => {
    setToasts((prev) => prev.filter((t) => t.id !== id));
  }, []);

  const toast = useCallback(
    (message: string, tone: ToastTone = 'info') => {
      toastIdRef.current += 1;
      const id = toastIdRef.current;
      setToasts((prev) => [...prev.slice(-3), { id, message, tone }]);
      window.setTimeout(() => {
        setToasts((prev) => prev.filter((t) => t.id !== id));
      }, 3600);
    },
    [],
  );

  // Persist only configuration, statistics and saved experiments — never prompt text.
  useEffect(() => {
    try {
      const persisted: PersistedState = {
        scenarioId,
        config,
        seeds,
        pricing,
        theme,
        encoding,
        promptStats,
        savedExperiments,
      };
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(persisted));
    } catch {
      toast('Browser storage unavailable or full. Changes are in memory only. Export benchmark CSVs before leaving.', 'warn');
    }
  }, [scenarioId, config, seeds, pricing, theme, encoding, promptStats, savedExperiments, toast]);

  const activeInputs = useRef({ config, customTasks, seeds });
  activeInputs.current = { config, customTasks, seeds };
  const setBenchmark = useCallback((next: BenchmarkOutput | null) => {
    // A worker may finish after a preset, task list or seed edit.
    const active = activeInputs.current;
    if (next && (active.config !== config || active.customTasks !== customTasks || active.seeds !== seeds)) return;
    setBenchmarkState(next);
  }, [config, customTasks, seeds]);

  const applyPreset = useCallback(
    (id: string) => {
      const next = materializeScenario(id, config);
      setConfig(next);
      setSeedsState([next.workload.seed]);
      setScenarioId(id);
      setCustomTasksState(null);
      setCustomTasksName(null);
      setBenchmarkState(null);
      // Presets define their own overflow price / fixed cost (and currency); mirror them in
      // the pricing assumptions while keeping the user's prompt input/output prices unless a
      // scenario import supplies them explicitly.
      setPricingState((prev) => ({
        ...prev,
        currency: next.workload.currency,
        overflowPricePerMillion: next.workload.overflowPricePerMillion,
        prepaidFixedCost: next.workload.prepaidFixedCost,
      }));
    },
    [config],
  );

  const updateExperiment = useCallback((patch: Partial<Pick<ExperimentConfig, 'name' | 'events' | 'weights'>>) => {
    setConfig((prev) => {
      const next: ExperimentConfig = {
        name: patch.name !== undefined ? patch.name.slice(0, 80) : prev.name,
        events: patch.events !== undefined ? patch.events : prev.events,
        weights: patch.weights !== undefined ? patch.weights : prev.weights,
        workload: prev.workload,
      };
      if (patch.events !== undefined) {
        next.events = sanitizeEvents(next.events, next.workload.periods);
      }
      return next;
    });
    setScenarioId((prev) => (prev === 'custom' ? prev : 'custom'));
    setBenchmarkState(null);
  }, []);

  const updateWorkload = useCallback((patch: Partial<WorkloadConfig>) => {
    const cleanPatch: Partial<WorkloadConfig> = { ...patch };
    if (customTasks && patch.periods !== undefined && customTasks.some(t => t.deadline >= patch.periods!)) {
      toast('Keep all imported deadlines inside the horizon or clear the import first.', 'warn');
      return;
    }
    if (patch.currency !== undefined) cleanPatch.currency = sanitizeCurrency(patch.currency);
    if (patch.overflowPricePerMillion !== undefined) {
      cleanPatch.overflowPricePerMillion = Number.isFinite(patch.overflowPricePerMillion) ? Math.max(0, patch.overflowPricePerMillion) : 0;
    }
    if (patch.prepaidFixedCost !== undefined) {
      cleanPatch.prepaidFixedCost = Number.isFinite(patch.prepaidFixedCost) ? Math.max(0, patch.prepaidFixedCost) : 0;
    }
    setConfig((prev) => {
      const merged: WorkloadConfig = sanitizeConfig({ ...prev.workload, ...cleanPatch });
      // If fewer buckets are configured, drop peak periods and clamp event windows automatically.
      const events = sanitizeEvents(prev.events, merged.periods);
      return { ...prev, workload: merged, events };
    });
    if (cleanPatch.currency !== undefined || cleanPatch.overflowPricePerMillion !== undefined || cleanPatch.prepaidFixedCost !== undefined) {
      setPricingState((prev) =>
        sanitizePricing(
          {
            ...prev,
            ...(cleanPatch.currency !== undefined ? { currency: cleanPatch.currency } : {}),
            ...(cleanPatch.overflowPricePerMillion !== undefined ? { overflowPricePerMillion: cleanPatch.overflowPricePerMillion } : {}),
            ...(cleanPatch.prepaidFixedCost !== undefined ? { prepaidFixedCost: cleanPatch.prepaidFixedCost } : {}),
          },
          cleanPatch.currency ?? prev.currency,
        ),
      );
    }
    setScenarioId((prev) => (prev === 'custom' ? prev : 'custom'));
    setBenchmarkState(null);
  }, [customTasks, toast]);

  const setSeeds = useCallback(
    (next: number[]) => {
      setSeedsState((prev) => {
        const clean = sanitizeSeeds(next, prev[0] ?? config.workload.seed).slice(0, MAX_SEEDS);
        return clean;
      });
      setBenchmarkState(null);
    },
    [config.workload.seed],
  );

  const setCustomTasks = useCallback((tasks: Task[] | null, name: string | null = null) => {
    setCustomTasksState(tasks);
    setCustomTasksName(tasks ? name ?? 'imported-tasks' : null);
    setBenchmarkState(null);
  }, []);

  const setPricing = useCallback((patch: Partial<PricingConfig>) => {
    const cleanPatch: Partial<PricingConfig> = {};
    if (patch.currency !== undefined) cleanPatch.currency = sanitizeCurrency(patch.currency);
    const numericKeys = ['inputPricePerMillion', 'outputPricePerMillion', 'overflowPricePerMillion', 'prepaidFixedCost'] as const;
    for (const key of numericKeys) {
      const raw = patch[key];
      if (raw !== undefined) {
        const n = Number(raw);
        cleanPatch[key] = Number.isFinite(n) ? Math.max(0, n) : DEFAULT_PRICING[key];
      }
    }
    setPricingState((prev) => sanitizePricing({ ...prev, ...cleanPatch }, prev.currency));
    // Keep the duplicated pricing fields on the active workload in sync so saved experiments,
    // scenario exports and research reports always show one consistent set of assumptions.
    setConfig((prev) => {
      const workloadPatch: Partial<WorkloadConfig> = {};
      if (cleanPatch.currency !== undefined) workloadPatch.currency = cleanPatch.currency;
      if (cleanPatch.overflowPricePerMillion !== undefined) workloadPatch.overflowPricePerMillion = cleanPatch.overflowPricePerMillion;
      if (cleanPatch.prepaidFixedCost !== undefined) workloadPatch.prepaidFixedCost = cleanPatch.prepaidFixedCost;
      if (Object.keys(workloadPatch).length === 0) return prev;
      return { ...prev, workload: sanitizeConfig({ ...prev.workload, ...workloadPatch }) };
    });
    // Any pricing edit invalidates the current benchmark so old cost estimates are never mixed with new prices.
    setBenchmarkState(null);
  }, []);

  const setTheme = useCallback((next: Theme) => setThemeState(next), []);
  const toggleTheme = useCallback(() => setThemeState((prev) => (prev === 'dark' ? 'light' : 'dark')), []);
  const setEncoding = useCallback((next: TokenEncoding) => {
    if (isTokenEncoding(next)) setEncodingState(next);
  }, []);

  const importScenario = useCallback<ExperimentContextValue['importScenario']>(
    (input) => {
      const workload = sanitizeConfig(input.workload);
      const next: ExperimentConfig = {
        name: (input.name || 'Imported scenario').slice(0, 80),
        workload,
        events: sanitizeEvents(input.events, workload.periods),
        weights: sanitizeWeights(input.weights),
      };
      setConfig(next);
      setPricingState((prev) => {
        const base = input.pricing ? sanitizePricing(input.pricing, workload.currency) : prev;
        return {
          ...base,
          currency: workload.currency,
          overflowPricePerMillion: workload.overflowPricePerMillion,
          prepaidFixedCost: workload.prepaidFixedCost,
        };
      });
      setScenarioId('custom');
      setSeedsState([workload.seed]);
      setCustomTasksState(null);
      setCustomTasksName(null);
      setBenchmarkState(null);
    },
    [],
  );

  const saveExperiment = useCallback(
    (name: string): SavedExperiment => {
      savedCounter += 1;
      const entry: SavedExperiment = {
        id: `exp-${Date.now()}-${savedCounter}`,
        name: (name || config.name || 'Untitled experiment').slice(0, 80),
        savedAt: new Date().toISOString(),
        scenarioId,
        config: JSON.parse(JSON.stringify(config)) as ExperimentConfig,
        seeds: [...seeds],
        pricing: { ...pricing },
        benchmark: benchmark ? structuredClone(benchmark) : null,
      };
      setSavedExperiments((prev) => [entry, ...prev].slice(0, MAX_SAVED));
      return entry;
    },
    [benchmark, config, pricing, scenarioId, seeds],
  );

  const loadSavedExperiment = useCallback(
    (id: string): boolean => {
      const entry = savedExperiments.find((e) => e.id === id);
      if (!entry) return false;
      const loaded = sanitizeLoaded({
        scenarioId: entry.scenarioId,
        config: entry.config,
        seeds: entry.seeds,
        pricing: entry.pricing,
        theme,
        encoding,
        promptStats: null,
        savedExperiments: [],
      });
      setConfig(loaded.config);
      setSeedsState(loaded.seeds);
      setPricingState(loaded.pricing);
      setScenarioId(entry.scenarioId || 'custom');
      setCustomTasksState(null);
      setCustomTasksName(null);
      // Imported rows are session-only. Never attach their outcomes to regenerated tasks.
      const imported = entry.benchmark?.taskSource === 'imported';
      const stale = entry.benchmark && entry.benchmark.engineVersion !== ENGINE_VERSION;
      setBenchmarkState(entry.benchmark && !imported && !stale ? structuredClone(entry.benchmark) : null);
      if (stale && !imported) toast('Configuration loaded. Run a new benchmark for this engine version.', 'warn');
      if (imported) toast('Configuration loaded. Reimport the original task list to reproduce its results.', 'warn');
      return true;
    },
    [encoding, savedExperiments, theme, toast],
  );

  const deleteSavedExperiment = useCallback((id: string) => {
    setSavedExperiments((prev) => prev.filter((e) => e.id !== id));
  }, []);

  const clearSavedExperiments = useCallback(() => setSavedExperiments([]), []);

  const resetExperiment = useCallback(() => {
    const base = defaultExperimentConfig();
    setConfig(base);
    setScenarioId('standard-enterprise');
    setSeedsState([base.workload.seed]);
    setPricingState({
      ...DEFAULT_PRICING,
      currency: base.workload.currency,
      overflowPricePerMillion: base.workload.overflowPricePerMillion,
      prepaidFixedCost: base.workload.prepaidFixedCost,
    });
    setCustomTasksState(null);
    setCustomTasksName(null);
    setBenchmarkState(null);
    setPromptStats(null);
  }, []);

  const clearAllLocalData = useCallback(() => {
    try {
      clearAllOwnedKeys(window.localStorage as Storage);
    } catch {
      // ignore storage failures
    }
    const base = defaultExperimentConfig();
    setConfig(base);
    setScenarioId('standard-enterprise');
    setSeedsState([base.workload.seed]);
    setPricingState({
      ...DEFAULT_PRICING,
      currency: base.workload.currency,
      overflowPricePerMillion: base.workload.overflowPricePerMillion,
      prepaidFixedCost: base.workload.prepaidFixedCost,
    });
    setCustomTasksState(null);
    setCustomTasksName(null);
    setBenchmarkState(null);
    setPromptStats(null);
    setSavedExperiments([]);
    setEncodingState('o200k_base');
    setThemeState('dark');
  }, []);

  const value = useMemo<ExperimentContextValue>(
    () => ({
      scenarioId,
      config,
      seeds,
      customTasks,
      customTasksName,
      pricing,
      theme,
      encoding,
      promptStats,
      benchmark,
      savedExperiments,
      toasts,
      storageNotes,
      applyPreset,
      updateExperiment,
      updateWorkload,
      setSeeds,
      setCustomTasks,
      setPricing,
      setTheme,
      toggleTheme,
      setEncoding,
      setPromptStats,
      setBenchmark,
      importScenario,
      saveExperiment,
      loadSavedExperiment,
      deleteSavedExperiment,
      clearSavedExperiments,
      resetExperiment,
      clearAllLocalData,
      toast,
      dismissToast,
    }),
    [
      scenarioId,
      config,
      seeds,
      customTasks,
      customTasksName,
      pricing,
      theme,
      encoding,
      promptStats,
      benchmark,
      savedExperiments,
      toasts,
      storageNotes,
      applyPreset,
      updateExperiment,
      updateWorkload,
      setSeeds,
      setCustomTasks,
      setPricing,
      setTheme,
      toggleTheme,
      setEncoding,
      setPromptStats,
      setBenchmark,
      importScenario,
      saveExperiment,
      loadSavedExperiment,
      deleteSavedExperiment,
      clearSavedExperiments,
      resetExperiment,
      clearAllLocalData,
      toast,
      dismissToast,
    ],
  );

  return <ExperimentContext.Provider value={value}>{children}</ExperimentContext.Provider>;
}

export function useExperiment(): ExperimentContextValue {
  const ctx = useContext(ExperimentContext);
  if (!ctx) throw new Error('useExperiment must be used inside <ExperimentProvider>.');
  return ctx;
}

/** Suggested starting configuration for save/compare displays. */
export function experimentSummaryLine(entry: { config: ExperimentConfig; seeds: number[]; benchmark: BenchmarkOutput | null }): string {
  const parts = [describeExperiment(entry.config), `${entry.seeds.length} seed${entry.seeds.length === 1 ? '' : 's'}`];
  if (entry.benchmark) parts.push(`${entry.benchmark.totalRuns} runs`);
  return parts.join(' · ');
}

function describeExperiment(cfg: ExperimentConfig): string {
  return `${cfg.name} — ${cfg.workload.taskCount.toLocaleString('en-US')} tasks, ${cfg.workload.periods} buckets`;
}
