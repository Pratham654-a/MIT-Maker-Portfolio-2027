import { useMemo, useState } from 'react';
import { Database, Download, Moon, ShieldCheck, Sun, Trash2 } from 'lucide-react';
import { DEFAULT_PRICING, PRICING_DISCLAIMER, formatMoney } from '../engine/finance';
import { SUPPORTED_ENCODINGS, type TokenEncoding } from '../engine/tokenizer';
import { useExperiment } from '../store/ExperimentContext';
import { formatBytes } from '../lib/download';
import { Alert, Badge, NumberInput, PageHeader, Panel, Segmented, SelectField, StatRow, TextField } from '../components/ui';

const STORAGE_KEY = 'tokenflux:v2';

function localDataSize(): number {
  try {
    return new Blob([window.localStorage.getItem(STORAGE_KEY) ?? '']).size;
  } catch {
    return 0;
  }
}

export default function Settings() {
  const {
    config,
    pricing,
    theme,
    encoding,
    promptStats,
    savedExperiments,
    toasts,
    setPricing,
    setTheme,
    setEncoding,
    clearSavedExperiments,
    clearAllLocalData,
    toast,
  } = useExperiment();
  const [size, setSize] = useState<number>(() => localDataSize());
  const currency = config.workload.currency;
  const persisted = useMemo(
    () => ({
      scenarioId: true,
      config: 'Configuration (name, workload parameters, events, objective weights)',
      seeds: 'Seed list for multi-seed benchmarks',
      pricing: 'Illustrative pricing assumptions',
      theme: 'Theme and tokenizer encoding preference',
      promptStats: promptStats ? 'Prompt token statistics only (no prompt text)' : 'No prompt statistics stored',
      savedExperiments: `${savedExperiments.length} saved experiment snapshot${savedExperiments.length === 1 ? '' : 's'}`,
    }),
    [promptStats, savedExperiments.length],
  );

  const refreshSize = () => setSize(localDataSize());

  const updatePrice = (key: 'inputPricePerMillion' | 'outputPricePerMillion' | 'overflowPricePerMillion' | 'prepaidFixedCost', value: number) => {
    const safe = Math.max(0, Number.isFinite(value) ? value : 0);
    // setPricing also syncs overflow price / fixed cost onto the workload and clears stale benchmark results.
    setPricing({ [key]: safe });
    refreshSize();
  };

  const handleClearAll = () => {
    clearAllLocalData();
    setSize(0);
    toast('All locally stored TokenFlux data was cleared and defaults restored.', 'success');
  };

  return (
    <div className="fade-in">
      <PageHeader
        title="Settings"
        description="Illustrative pricing assumptions, tokenizer encoding, appearance and local data controls. Nothing here is fetched from the network and no setting is shared with a server."
        badge={<Badge tone="cyan">Local only</Badge>}
      />

      <div className="grid gap-4 xl:grid-cols-2">
        <div className="flex flex-col gap-4">
          <Panel title="Pricing assumptions" subtitle="Illustrative, editable values used to turn token counts and overflow tokens into cost estimates. They are not verified provider rates and no pricing data is fetched.">
            <div className="grid gap-3 sm:grid-cols-2">
              <TextField
                label="Currency label"
                value={currency}
                onChange={(v) => {
                  const next = v.replace(/[^A-Za-z0-9₹$€£¥.\- ]/g, '').slice(0, 8);
                  setPricing({ currency: next });
                  refreshSize();
                }}
                hint="Display label only (e.g. USD, EUR, INR)"
                maxLength={8}
              />
              <div className="flex items-end">
                <div className="w-full rounded-lg border border-border bg-panel2 px-3 py-2 text-[12px] leading-snug text-muted">
                  Cost estimates = fixed prepaid cost + overflow tokens × overflow price. Prompt estimates use input price only.
                </div>
              </div>
              <NumberInput
                label="Prompt input price"
                value={pricing.inputPricePerMillion}
                onChange={(v) => updatePrice('inputPricePerMillion', v)}
                min={0}
                step={0.1}
                suffix={`${currency}/M`}
                hint={`${currency} ${pricing.inputPricePerMillion} per million input tokens`}
              />
              <NumberInput
                label="Prompt output price"
                value={pricing.outputPricePerMillion}
                onChange={(v) => updatePrice('outputPricePerMillion', v)}
                min={0}
                step={0.1}
                suffix={`${currency}/M`}
                hint="Stored for reference; prompt-level savings count input tokens only."
              />
              <NumberInput
                label="Overflow price"
                value={pricing.overflowPricePerMillion}
                onChange={(v) => updatePrice('overflowPricePerMillion', v)}
                min={0}
                step={0.5}
                suffix={`${currency}/M`}
                hint="Charged for tokens scheduled beyond a bucket's available prepaid capacity."
              />
              <NumberInput
                label="Prepaid fixed cost per run"
                value={pricing.prepaidFixedCost}
                onChange={(v) => updatePrice('prepaidFixedCost', v)}
                min={0}
                step={1}
                suffix={currency}
                hint="Identical for every algorithm; does not affect savings differences."
              />
            </div>
            <p className="mt-3 rounded-lg border border-border bg-panel2 px-3 py-2 text-[11.5px] leading-relaxed text-muted">{PRICING_DISCLAIMER}</p>
            <div className="mt-3 flex flex-wrap items-center gap-2 text-[11.5px] text-faint">
              <span>
                Example: 1,000,000 overflow tokens costs {formatMoney(pricing.overflowPricePerMillion, currency, 2)}; prepaid fixed cost {formatMoney(pricing.prepaidFixedCost, currency, 2)}.
              </span>
              <button
                type="button"
                className="btn btn-ghost btn-sm"
                onClick={() => {
                  setPricing({
                    inputPricePerMillion: DEFAULT_PRICING.inputPricePerMillion,
                    outputPricePerMillion: DEFAULT_PRICING.outputPricePerMillion,
                    overflowPricePerMillion: DEFAULT_PRICING.overflowPricePerMillion,
                    prepaidFixedCost: DEFAULT_PRICING.prepaidFixedCost,
                  });
                  refreshSize();
                  toast('Pricing restored to the illustrative defaults.', 'info');
                }}
              >
                Restore default prices
              </button>
            </div>
            <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
              Changing prices or capacity-related parameters clears the in-memory benchmark so stale results are never shown with new assumptions. Saved experiment snapshots keep the prices that were active when they were saved.
            </p>
          </Panel>

          <Panel title="Tokenizer encoding" subtitle="Default encoding used by the Token Optimiser (the Token Optimiser page also has its own selector).">
            <SelectField
              label="Default encoding"
              value={encoding}
              onChange={(v) => {
                setEncoding(v as TokenEncoding);
                refreshSize();
              }}
              options={SUPPORTED_ENCODINGS.map((e) => ({ value: e, label: e }))}
              hint="Vocabularies are bundled in the app and loaded lazily on first count. Token counts depend on the encoding chosen."
            />
            <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
              Supported encodings: {SUPPORTED_ENCODINGS.join(', ')}. Counts are exact for these bundled rank tables; other model families may tokenize differently.
            </p>
          </Panel>
        </div>

        <div className="flex flex-col gap-4">
          <Panel title="Appearance" subtitle="Theme preference is stored locally.">
            <div className="flex flex-wrap items-center gap-3">
              <Segmented<typeof theme>
                ariaLabel="Theme"
                value={theme}
                onChange={setTheme}
                options={[
                  { value: 'dark', label: 'Dark graphite' },
                  { value: 'light', label: 'Light' },
                ]}
              />
              <span className="flex items-center gap-1.5 text-[12px] text-muted">
                {theme === 'dark' ? <Moon size={13} /> : <Sun size={13} />} Current: {theme}
              </span>
            </div>
            <p className="mt-2 text-[11.5px] leading-relaxed text-faint">The theme switch in the top bar toggles the same preference. Charts use CSS variables so both themes remain readable.</p>
          </Panel>

          <Panel title="Privacy and local storage" subtitle="Everything in TokenFlux runs in this browser tab. There is no backend, no account, no analytics and no network transmission of prompt or workload content." actions={<Badge tone="cyan"><ShieldCheck size={11} /> Browser only</Badge>}>
            <Alert tone="info" title="What is stored in localStorage">
              Key <span className="mono">{STORAGE_KEY}</span>. Prompt text and imported task contents are <span className="font-medium text-text">never</span> written to storage, exported, or sent over the network. Benchmark results live in memory for the session; saving an experiment snapshot stores configuration and aggregate/per-seed metrics (not task-level imported rows).
            </Alert>
            <div className="mt-3">
              {Object.entries(persisted).map(([k, v]) => (
                <StatRow key={k} label={k} value={v} />
              ))}
              <StatRow label="Approx. stored size" value={formatBytes(size)} />
            </div>
            <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
              Saved snapshots are capped at 20; the local storage write is wrapped in try/catch so private-browsing quota errors do not break the app (data then simply remains in memory). Clearing site data in your browser removes this key.
            </p>
          </Panel>

          <Panel title="Local data controls" subtitle="Remove saved experiments or reset everything stored by the app.">
            <div className="flex flex-wrap gap-2">
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={() => {
                  clearSavedExperiments();
                  refreshSize();
                  toast('Saved experiment snapshots removed. Current experiment kept.', 'info');
                }}
                disabled={savedExperiments.length === 0}
              >
                <Database size={13} /> Delete saved experiments ({savedExperiments.length})
              </button>
              <button
                type="button"
                className="btn btn-danger btn-sm"
                onClick={() => {
                  const json = window.localStorage.getItem(STORAGE_KEY);
                  if (!json) {
                    toast('No locally stored data found.', 'info');
                    return;
                  }
                  const blob = new Blob([json], { type: 'application/json;charset=utf-8' });
                  const url = URL.createObjectURL(blob);
                  const a = document.createElement('a');
                  a.href = url;
                  a.download = 'tokenflux-local-data-backup.json';
                  document.body.appendChild(a);
                  a.click();
                  a.remove();
                  window.setTimeout(() => URL.revokeObjectURL(url), 1000);
                  toast('Exported locally stored data as JSON.', 'success');
                }}
              >
                <Download size={13} /> Export local data
              </button>
              <button
                type="button"
                className="btn btn-danger btn-sm"
                onClick={() => {
                  if (window.confirm('Clear all locally stored TokenFlux data and restore defaults? This cannot be undone.')) handleClearAll();
                }}
              >
                <Trash2 size={13} /> Clear all local data
              </button>
            </div>
            <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
              “Clear all local data” removes the storage key, resets the experiment, pricing, saved experiments, prompt statistics and encoding preference, and clears in-memory benchmark results. A confirmation dialog is shown first. Active toasts: {toasts.length}.
            </p>
          </Panel>

          <Panel title="Session details">
            <StatRow label="Current experiment" value={config.name} />
            <StatRow label="Evidence labels" value="Measured · Simulated · Estimated" />
            <StatRow label="Network calls by the app" value="None (static assets are served by the host)" />
            <StatRow label="Backend / database / auth" value="None" />
            <StatRow label="Analytics / tracking" value="None" />
          </Panel>
        </div>
      </div>
    </div>
  );
}
