import { lazy, Suspense, useEffect, useRef, useState, type ComponentType } from 'react';
import {
  AlertTriangle,
  BarChart3,
  BookOpen,
  CheckCircle2,
  Coins,
  Compass,
  FileText,
  FlaskConical,
  Gauge,
  GitCompareArrows,
  Info,
  LayoutDashboard,
  LifeBuoy,
  Menu,
  Moon,
  Settings as SettingsIcon,
  ShieldCheck,
  Sparkles,
  Sun,
  TrendingUp,
  X,
  XCircle,
} from 'lucide-react';
import { useExperiment } from './store/ExperimentContext';
import { useHashRoute, type RouteId } from './lib/useHashRoute';
import { APP_NAME, APP_TAGLINE, APP_VERSION, SIMULATION_LABEL } from './engine/version';
import { SCENARIO_PRESETS } from './engine/scenarios';
import { StatusDot } from './components/ui';
import { BrandMark } from './components/BrandMark';
import Overview from './pages/Overview';

const TokenOptimiser = lazy(() => import('./pages/TokenOptimiser'));
const CapacityIntelligence = lazy(() => import('./pages/CapacityIntelligence'));
const WorkloadScheduler = lazy(() => import('./pages/WorkloadScheduler'));
const SimulationLab = lazy(() => import('./pages/SimulationLab'));
const AlgorithmBenchmarks = lazy(() => import('./pages/AlgorithmBenchmarks'));
const Comparison = lazy(() => import('./pages/Comparison'));
const CapacityRescue = lazy(() => import('./pages/CapacityRescue'));
const OutputValidation = lazy(() => import('./pages/OutputValidation'));
const FinancialIntelligence = lazy(() => import('./pages/FinancialIntelligence'));
const AlgorithmRecommendation = lazy(() => import('./pages/AlgorithmRecommendation'));
const ResearchReports = lazy(() => import('./pages/ResearchReports'));
const Settings = lazy(() => import('./pages/Settings'));
const Methodology = lazy(() => import('./pages/Methodology'));

interface NavDef {
  id: RouteId;
  label: string;
  icon: ComponentType<{ size?: number | string; className?: string }>;
  hint: string;
}

const WORKSPACE_NAV: NavDef[] = [
  { id: 'overview', label: 'Overview', icon: LayoutDashboard, hint: 'Dashboard, first-launch simulation and guided demo' },
  { id: 'optimiser', label: 'Token Optimiser', icon: Sparkles, hint: 'Local prompt compression with real token counts' },
  { id: 'scheduler', label: 'Workload Scheduler', icon: Gauge, hint: 'Configure workload and run one algorithm' },
  { id: 'simulation', label: 'Simulation Lab', icon: FlaskConical, hint: 'Presets, multi-seed benchmark and saved scenarios' },
  { id: 'benchmarks', label: 'Algorithm Benchmarks', icon: BarChart3, hint: 'Aggregated comparison and exact reference' },
  { id: 'capacity', label: 'Capacity Intelligence', icon: TrendingUp, hint: 'Forecast demand and compare with planned capacity' },
  { id: 'comparison', label: 'Before/After Comparison', icon: GitCompareArrows, hint: 'Identical-input baseline vs optimised comparison' },
  { id: 'rescue', label: 'Capacity Rescue & Traces', icon: LifeBuoy, hint: 'Expiring prepaid capacity rescue and decision traces' },
  { id: 'validation', label: 'Output Validation', icon: ShieldCheck, hint: 'Local structural validation of JSON outputs' },
  { id: 'finance', label: 'Financial Intelligence', icon: Coins, hint: 'Illustrative expenditure, savings and sensitivity' },
  { id: 'recommendation', label: 'Adaptive Recommendation', icon: Compass, hint: 'Transparent algorithm recommendation and features' },
  { id: 'reports', label: 'Research Reports', icon: FileText, hint: 'Preview, export and print reports' },
];

const REFERENCE_NAV: NavDef[] = [
  { id: 'methodology', label: 'Methodology', icon: BookOpen, hint: 'Definitions, assumptions and limitations' },
  { id: 'settings', label: 'Settings', icon: SettingsIcon, hint: 'Pricing assumptions, theme and local data' },
];

const PAGE_TITLES: Record<RouteId, string> = {
  overview: 'Overview',
  optimiser: 'Token Optimiser',
  capacity: 'Capacity Intelligence',
  scheduler: 'Workload Scheduler',
  simulation: 'Simulation Lab',
  benchmarks: 'Algorithm Benchmarks',
  comparison: 'Before/After Comparison',
  rescue: 'Capacity Rescue & Decision Traces',
  validation: 'Output Validation',
  finance: 'Financial Intelligence',
  recommendation: 'Adaptive Algorithm Recommendation',
  reports: 'Research Reports',
  methodology: 'Methodology',
  settings: 'Settings',
};

export default function App() {
  const [route, navigate] = useHashRoute();
  const {
    config,
    theme,
    toggleTheme,
    resetExperiment,
    toast,
    toasts,
    dismissToast,
    benchmark,
    savedExperiments,
    storageNotes,
    scenarioId,
    applyPreset,
  } = useExperiment();
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [sidebarCollapsed, setSidebarCollapsed] = useState(false);
  const mainRef = useRef<HTMLElement | null>(null);
  const drawerRef = useRef<HTMLDivElement | null>(null);
  const previousRouteRef = useRef(route);

  useEffect(() => {
    setDrawerOpen(false);
  }, [route]);

  useEffect(() => {
    document.title = `${PAGE_TITLES[route]} · ${APP_NAME} ${APP_VERSION}`;
  }, [route]);

  // Move keyboard/reading focus to the main landmark after in-app navigation so
  // screen-reader and keyboard users are not left on a hidden or stale control.
  useEffect(() => {
    if (previousRouteRef.current !== route) {
      previousRouteRef.current = route;
      mainRef.current?.focus({ preventScroll: true });
    }
  }, [route]);

  // Mobile drawer: focus management, focus trap, Escape to close and focus restoration.
  useEffect(() => {
    if (!drawerOpen) return;
    const previouslyFocused = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const panel = drawerRef.current;
    const focusable = (): HTMLElement[] => {
      if (!panel) return [];
      return Array.from(
        panel.querySelectorAll<HTMLElement>(
          'button:not([disabled]), [href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])',
        ),
      ).filter((el) => el.offsetParent !== null);
    };
    const first = focusable()[0];
    (first ?? panel)?.focus();
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setDrawerOpen(false);
        return;
      }
      if (e.key !== 'Tab') return;
      const items = focusable();
      if (items.length === 0) {
        e.preventDefault();
        return;
      }
      const firstEl = items[0]!;
      const lastEl = items[items.length - 1]!;
      const active = document.activeElement;
      if (e.shiftKey && (active === firstEl || active === panel)) {
        e.preventDefault();
        lastEl.focus();
      } else if (!e.shiftKey && active === lastEl) {
        e.preventDefault();
        firstEl.focus();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('keydown', onKey);
      previouslyFocused?.focus?.();
    };
  }, [drawerOpen]);

  // Surface migration / storage notes once on first render.
  useEffect(() => {
    if (storageNotes.length === 0) return;
    for (const note of storageNotes.slice(0, 2)) toast(note, 'info');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const renderNav = (items: NavDef[], ariaLabel: string, onPick?: () => void) => (
    <nav className="flex flex-col gap-0.5" aria-label={ariaLabel}>
      {items.map((item) => {
        const Icon = item.icon;
        const active = route === item.id;
        return (
          <button
            key={item.id}
            type="button"
            title={item.hint}
            aria-label={item.label}
            aria-current={active ? 'page' : undefined}
            className={`nav-item ${active ? 'nav-item-active' : ''}`}
            onClick={() => {
              navigate(item.id);
              onPick?.();
            }}
          >
            <Icon size={15} className="shrink-0" />
            <span className="truncate">{item.label}</span>
            {item.id === 'simulation' && benchmark ? (
              <span className="ml-auto h-1.5 w-1.5 shrink-0 rounded-full bg-good" title="Benchmark results in memory" />
            ) : null}
            {item.id === 'reports' && savedExperiments.length > 0 ? (
              <span className="tabular ml-auto text-[10.5px] text-faint">{savedExperiments.length}</span>
            ) : null}
          </button>
        );
      })}
    </nav>
  );

  const presetValue = SCENARIO_PRESETS.some((p) => p.id === scenarioId) ? scenarioId : 'custom';

  const sidebarInner = (onPick?: () => void) => (
    <>
      <button
        type="button"
        className="flex w-full cursor-pointer items-center gap-2.5 rounded-lg px-1.5 py-1.5 text-left"
        onClick={() => {
          navigate('overview');
          onPick?.();
        }}
        aria-label={`${APP_NAME} home`}
      >
        <BrandMark size={34} className="shrink-0 rounded-lg shadow-sm" />
        <span className="min-w-0">
          <span className="block text-[14px] leading-tight font-semibold tracking-tight text-text">{APP_NAME}</span>
          <span className="block text-[10.5px] text-faint">{APP_TAGLINE}</span>
        </span>
      </button>

      <div className="mt-5">
        <div className="section-label mb-1.5 px-2.5">Workspace</div>
        {renderNav(WORKSPACE_NAV, 'Workspace navigation', onPick)}
      </div>
      <div className="mt-4">
        <div className="section-label mb-1.5 px-2.5">Reference</div>
        {renderNav(REFERENCE_NAV, 'Reference navigation', onPick)}
      </div>

      <div className="mt-auto flex flex-col gap-2 pt-5">
        <div className="rounded-lg border border-border bg-panel2 px-3 py-2.5">
          <div className="section-label mb-1">Current experiment</div>
          <div className="truncate text-[12.5px] font-medium text-text" title={config.name}>
            {config.name}
          </div>
          <div className="mt-1 text-[11px] leading-snug text-faint">
            {config.workload.taskCount.toLocaleString('en-US')} tasks · {config.workload.periods} buckets · {config.workload.currency}
          </div>
          <div className="mt-2 flex flex-wrap gap-1">
            <span className="badge border-cyan/35 bg-cyan/10 text-cyan" title="All computation stays in this browser tab">
              Local only
            </span>
            <span className="badge border-borderstrong bg-panel3 text-muted">v{APP_VERSION}</span>
          </div>
        </div>
        <p className="px-1 text-[10.5px] leading-snug text-faint">
          Browser-only research prototype. No backend, no accounts, no analytics, no paid APIs. Prices are illustrative assumptions.
        </p>
      </div>
    </>
  );

  const page = (() => {
    switch (route) {
      case 'overview':
        return <Overview onNavigate={navigate} />;
      case 'optimiser':
        return <TokenOptimiser />;
      case 'capacity':
        return <CapacityIntelligence />;
      case 'scheduler':
        return <WorkloadScheduler />;
      case 'simulation':
        return <SimulationLab onNavigate={navigate} />;
      case 'benchmarks':
        return <AlgorithmBenchmarks />;
      case 'comparison':
        return <Comparison onNavigate={navigate} />;
      case 'rescue':
        return <CapacityRescue />;
      case 'validation':
        return <OutputValidation />;
      case 'finance':
        return <FinancialIntelligence onNavigate={navigate} />;
      case 'recommendation':
        return <AlgorithmRecommendation onNavigate={navigate} />;
      case 'reports':
        return <ResearchReports onNavigate={navigate} />;
      case 'methodology':
        return <Methodology />;
      case 'settings':
        return <Settings />;
      default:
        return <Overview onNavigate={navigate} />;
    }
  })();

  return (
    <div className="app-shell min-h-screen bg-bg text-text">
      <button type="button" className="skip-link" onClick={() => mainRef.current?.focus()}>
        Skip to main content
      </button>
      {/* Desktop sidebar */}
      <aside
        data-print="hide"
        className={`fixed inset-y-0 left-0 z-30 hidden shrink-0 flex-col overflow-y-auto border-r border-border bg-panel px-3 py-4 transition-[width] duration-150 lg:flex ${
          sidebarCollapsed ? 'w-[68px] items-center' : 'w-[252px]'
        }`}
      >
        {sidebarCollapsed ? (
          <>
            <button
              type="button"
              className="grid h-9 w-9 cursor-pointer place-items-center rounded-lg"
              onClick={() => setSidebarCollapsed(false)}
              title="Expand sidebar"
              aria-label="Expand sidebar"
            >
              <BrandMark size={34} className="rounded-lg" />
            </button>
            <nav className="mt-5 flex flex-col items-center gap-1.5" aria-label="Collapsed navigation">
              {[...WORKSPACE_NAV, ...REFERENCE_NAV].map((item) => {
                const Icon = item.icon;
                const active = route === item.id;
                return (
                  <button
                    key={item.id}
                    type="button"
                    title={`${item.label} — ${item.hint}`}
                    aria-label={item.label}
                    aria-current={active ? 'page' : undefined}
                    onClick={() => navigate(item.id)}
                    className={`grid h-9 w-9 cursor-pointer place-items-center rounded-lg border transition-colors ${
                      active ? 'border-accent bg-accentsoft text-accentstrong' : 'border-transparent text-muted hover:bg-panel3 hover:text-text'
                    }`}
                  >
                    <Icon size={16} />
                  </button>
                );
              })}
            </nav>
          </>
        ) : (
          <>
            <div className="flex items-start justify-between gap-2">
              <div className="min-w-0 flex-1">
                <button
                  type="button"
                  className="flex w-full cursor-pointer items-center gap-2.5 rounded-lg px-1.5 py-1.5 text-left"
                  onClick={() => navigate('overview')}
                  aria-label={`${APP_NAME} home`}
                >
                  <BrandMark size={34} className="shrink-0 rounded-lg shadow-sm" />
                  <span className="min-w-0">
                    <span className="block text-[14px] leading-tight font-semibold tracking-tight text-text">{APP_NAME}</span>
                    <span className="block text-[10.5px] text-faint">{APP_TAGLINE}</span>
                  </span>
                </button>
              </div>
              <button
                type="button"
                className="btn btn-ghost mt-1 !p-1.5"
                onClick={() => setSidebarCollapsed(true)}
                title="Collapse sidebar"
                aria-label="Collapse sidebar"
              >
                <Menu size={15} />
              </button>
            </div>

            <div className="mt-5">
              <div className="section-label mb-1.5 px-2.5">Workspace</div>
              {renderNav(WORKSPACE_NAV, 'Workspace navigation')}
            </div>
            <div className="mt-4">
              <div className="section-label mb-1.5 px-2.5">Reference</div>
              {renderNav(REFERENCE_NAV, 'Reference navigation')}
            </div>

            <div className="mt-auto flex flex-col gap-2 pt-5">
              <div className="rounded-lg border border-border bg-panel2 px-3 py-2.5">
                <div className="section-label mb-1">Current experiment</div>
                <div className="truncate text-[12.5px] font-medium text-text" title={config.name}>
                  {config.name}
                </div>
                <div className="mt-1 text-[11px] leading-snug text-faint">
                  {config.workload.taskCount.toLocaleString('en-US')} tasks · {config.workload.periods} buckets · {config.workload.currency}
                </div>
                <div className="mt-2 flex flex-wrap gap-1">
                  <span className="badge border-cyan/35 bg-cyan/10 text-cyan" title="All computation stays in this browser tab">
                    Local only
                  </span>
                  <span className="badge border-borderstrong bg-panel3 text-muted">v{APP_VERSION}</span>
                </div>
              </div>
              <p className="px-1 text-[10.5px] leading-snug text-faint">
                Browser-only research prototype. No backend, no accounts, no analytics. Prices are illustrative assumptions.
              </p>
            </div>
          </>
        )}
      </aside>

      {/* Mobile drawer */}
      {drawerOpen ? (
        <div className="fixed inset-0 z-50 lg:hidden" role="dialog" aria-modal="true" aria-label="Navigation drawer">
          <button type="button" className="absolute inset-0 cursor-default bg-black/60 backdrop-blur-[1px]" aria-label="Close navigation" onClick={() => setDrawerOpen(false)} />
          <div ref={drawerRef} tabIndex={-1} className="absolute inset-y-0 left-0 flex w-[280px] max-w-[86vw] flex-col overflow-y-auto border-r border-border bg-panel px-3 py-4 shadow-2xl outline-none">
            <div className="mb-2 flex justify-end">
              <button type="button" className="btn btn-ghost !p-1.5" onClick={() => setDrawerOpen(false)} aria-label="Close navigation">
                <X size={16} />
              </button>
            </div>
            {sidebarInner(() => setDrawerOpen(false))}
          </div>
        </div>
      ) : null}

      <div className={`flex min-h-screen flex-col transition-[padding] duration-150 ${sidebarCollapsed ? 'lg:pl-[68px]' : 'lg:pl-[252px]'}`}>
        <header data-print="hide" className="sticky top-0 z-20 border-b border-border bg-bg/88 backdrop-blur">
          <div className="mx-auto flex w-full max-w-[1480px] items-center gap-2 px-3 py-2.5 sm:px-5 lg:px-7">
            <button type="button" className="btn btn-ghost !p-2 lg:hidden" onClick={() => setDrawerOpen(true)} aria-label="Open navigation">
              <Menu size={17} />
            </button>
            <div className="min-w-0 flex-1">
              <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5">
                <label htmlFor="header-scenario" className="sr-only">
                  Scenario selector
                </label>
                <select
                  id="header-scenario"
                  aria-label="Scenario selector"
                  title={config.name}
                  className="input w-auto max-w-full cursor-pointer py-0.5 text-[12px] font-medium sm:max-w-[280px]"
                  value={presetValue}
                  onChange={(e) => {
                    if (e.target.value === 'custom') return;
                    applyPreset(e.target.value);
                    toast(`Scenario applied: ${SCENARIO_PRESETS.find((p) => p.id === e.target.value)?.name ?? e.target.value}. Benchmark cleared.`, 'info');
                  }}
                >
                  {SCENARIO_PRESETS.map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.name}
                    </option>
                  ))}
                  {presetValue === 'custom' ? <option value="custom">Custom configuration</option> : null}
                </select>
                <span className="hidden text-faint sm:inline">/</span>
                <span className="truncate text-[12.5px] text-muted">{PAGE_TITLES[route]}</span>
              </div>
              <div className="mt-0.5 hidden flex-wrap items-center gap-x-3 gap-y-0.5 sm:flex">
                <StatusDot active label={SIMULATION_LABEL} />
                <span className="hidden items-center gap-1 text-[11px] text-faint md:inline-flex">
                  {benchmark
                    ? `Benchmark in memory · ${benchmark.totalRuns} run${benchmark.totalRuns === 1 ? '' : 's'}${benchmark.cancelled ? ' (partial)' : ''}`
                    : 'No benchmark in memory yet'}
                </span>
              </div>
            </div>
            <div className="flex shrink-0 items-center gap-1 sm:gap-1.5">
              <button type="button" className="btn btn-primary btn-sm" aria-label="Open token optimiser" title="Open token optimiser" onClick={() => navigate('optimiser')}>
                <Sparkles size={13} /> <span className="hidden sm:inline">Optimise prompt</span>
              </button>
              <button
                type="button"
                className="btn btn-ghost !p-2"
                onClick={toggleTheme}
                aria-label={theme === 'dark' ? 'Switch to light theme' : 'Switch to dark theme'}
                title={theme === 'dark' ? 'Switch to light theme' : 'Switch to dark theme'}
              >
                {theme === 'dark' ? <Sun size={16} /> : <Moon size={16} />}
              </button>
              <button
                type="button"
                className="btn btn-ghost !p-2"
                onClick={() => navigate('settings')}
                aria-label="Open settings"
                title="Settings"
              >
                <SettingsIcon size={16} />
              </button>
              <button
                type="button"
                className="btn btn-ghost btn-sm hidden xl:inline-flex"
                onClick={() => {
                  resetExperiment();
                  toast('Experiment reset to the standard enterprise preset.', 'info');
                }}
                title="Reset the current experiment, pricing and benchmark to defaults (saved experiments are kept)"
              >
                Reset experiment
              </button>
            </div>
          </div>
        </header>

        <main ref={mainRef} id="main-content" tabIndex={-1} className="app-main mx-auto w-full max-w-[1480px] flex-1 px-3 py-5 outline-none sm:px-5 lg:px-7">
          <Suspense
            fallback={
              <div className="flex items-center gap-2 rounded-xl border border-border bg-panel px-4 py-6 text-[12.5px] text-muted" role="status">
                <span className="h-3.5 w-3.5 animate-spin rounded-full border-2 border-borderstrong border-t-accent" aria-hidden="true" />
                Loading {PAGE_TITLES[route]}…
              </div>
            }
          >
            {page}
          </Suspense>
        </main>

        <footer data-print="hide" className="border-t border-border px-4 py-4 text-center text-[11.5px] leading-relaxed text-faint sm:px-6">
          <div>
            <span className="font-medium text-muted">TokenFlux</span> · Developed by{' '}
            <span className="font-medium text-muted">Pratham Patil</span> · AI-assisted prototype ·{' '}
            <span>AI-assisted implementation</span>
          </div>
          <div className="mt-1">
            TokenFlux v{APP_VERSION} — runs entirely in your browser. Measured tokenizer counts and compute times, deterministic simulations, and illustrative cost estimates are labelled separately.
          </div>
        </footer>
      </div>

      {/* Toasts */}
      <div data-print="hide" className="pointer-events-none fixed right-3 bottom-3 z-[60] flex w-[min(360px,calc(100vw-24px))] flex-col gap-2" aria-live="polite" aria-atomic="false">
        {toasts.map((t) => {
          const Icon = t.tone === 'success' ? CheckCircle2 : t.tone === 'warn' ? AlertTriangle : t.tone === 'error' ? XCircle : Info;
          const toneClass = t.tone === 'success' ? 'text-good' : t.tone === 'warn' ? 'text-warn' : t.tone === 'error' ? 'text-bad' : 'text-accentstrong';
          return (
            <div key={t.id} className="pointer-events-auto flex items-start gap-2.5 rounded-xl border border-borderstrong bg-panel px-3.5 py-2.5 text-[12.5px] shadow-xl" role={t.tone === 'error' ? 'alert' : 'status'}>
              <Icon size={15} className={`mt-0.5 shrink-0 ${toneClass}`} />
              <span className="min-w-0 flex-1 leading-snug text-text">{t.message}</span>
              <button type="button" onClick={() => dismissToast(t.id)} className="shrink-0 cursor-pointer rounded p-0.5 text-faint hover:bg-panel3 hover:text-text" aria-label="Dismiss notification">
                <X size={13} />
              </button>
            </div>
          );
        })}
      </div>
    </div>
  );
}
