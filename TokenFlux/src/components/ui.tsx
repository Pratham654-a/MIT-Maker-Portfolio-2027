import { useEffect, useId, useRef, useState, type ReactNode } from 'react';
import { AlertTriangle, CheckCircle2, Info, X, XCircle } from 'lucide-react';

export type Provenance = 'measured' | 'simulated' | 'estimated';

const PROVENANCE_STYLES: Record<Provenance, string> = {
  measured: 'border-cyan/35 bg-cyan/10 text-cyan',
  simulated: 'border-accent/40 bg-accentsoft text-accentstrong',
  estimated: 'border-warn/40 bg-warn/10 text-warn',
};

const PROVENANCE_LABEL: Record<Provenance, string> = {
  measured: 'Measured',
  simulated: 'Simulated',
  estimated: 'Estimated',
};

export function ProvenanceBadge({ kind }: { kind: Provenance }) {
  return (
    <span className={`badge ${PROVENANCE_STYLES[kind]}`} title={PROVENANCE_HINTS[kind]}>
      {PROVENANCE_LABEL[kind]}
    </span>
  );
}

export const PROVENANCE_HINTS: Record<Provenance, string> = {
  measured: 'Measured directly in this browser (for example real tokenizer counts or algorithm wall time).',
  simulated: 'Computed by the deterministic simulation models from user-supplied assumptions and seeds.',
  estimated: 'Estimated using user-editable illustrative prices; not a bill or provider quote.',
};

export function Badge({
  children,
  tone = 'neutral',
  title,
}: {
  children: ReactNode;
  tone?: 'neutral' | 'good' | 'warn' | 'bad' | 'accent' | 'cyan';
  title?: string;
}) {
  const styles: Record<string, string> = {
    neutral: 'border-borderstrong bg-panel2 text-muted',
    good: 'border-good/35 bg-good/10 text-good',
    warn: 'border-warn/35 bg-warn/10 text-warn',
    bad: 'border-bad/35 bg-bad/10 text-bad',
    accent: 'border-accent/40 bg-accentsoft text-accentstrong',
    cyan: 'border-cyan/35 bg-cyan/10 text-cyan',
  };
  return (
    <span className={`badge ${styles[tone]}`} title={title}>
      {children}
    </span>
  );
}

export function Panel({
  title,
  subtitle,
  actions,
  children,
  className = '',
  bodyClassName = 'card-body',
  id,
}: {
  title?: ReactNode;
  subtitle?: ReactNode;
  actions?: ReactNode;
  children: ReactNode;
  className?: string;
  bodyClassName?: string;
  id?: string;
}) {
  return (
    <section className={`card ${className}`} id={id}>
      {(title || actions) && (
        <header className="card-header">
          <div className="min-w-0">
            {title && <h2 className="card-title">{title}</h2>}
            {subtitle && <p className="card-subtitle">{subtitle}</p>}
          </div>
          {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
        </header>
      )}
      <div className={bodyClassName}>{children}</div>
    </section>
  );
}

export function Kpi({
  label,
  value,
  sub,
  provenance,
  tone = 'default',
  icon,
}: {
  label: string;
  value: ReactNode;
  sub?: ReactNode;
  provenance?: Provenance;
  tone?: 'default' | 'good' | 'warn' | 'bad';
  icon?: ReactNode;
}) {
  const valueTone =
    tone === 'good' ? 'text-good' : tone === 'warn' ? 'text-warn' : tone === 'bad' ? 'text-bad' : 'text-text';
  return (
    <div className="card flex min-w-0 flex-col gap-1.5 p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="text-[11px] font-medium tracking-wide text-muted uppercase">{label}</span>
        {provenance ? <ProvenanceBadge kind={provenance} /> : null}
      </div>
      <div className={`tabular flex items-center gap-2 text-[22px] leading-tight font-semibold break-words ${valueTone}`}>
        {icon}
        <span className="min-w-0">{value}</span>
      </div>
      {sub ? <div className="text-[12px] leading-snug text-muted">{sub}</div> : null}
    </div>
  );
}

export function PageHeader({
  title,
  description,
  actions,
  badge,
}: {
  title: string;
  description?: ReactNode;
  actions?: ReactNode;
  badge?: ReactNode;
}) {
  return (
    <div className="mb-5 flex flex-wrap items-end justify-between gap-3">
      <div className="min-w-0">
        <div className="flex flex-wrap items-center gap-2">
          <h1 className="text-[24px] sm:text-[28px] leading-tight font-semibold tracking-tight text-text">{title}</h1>
          {badge}
        </div>
        {description && <p className="mt-1 max-w-3xl text-[13px] leading-relaxed text-muted">{description}</p>}
      </div>
      {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
    </div>
  );
}

export function NumberInput({
  label,
  value,
  onChange,
  min,
  max,
  step = 1,
  suffix,
  hint,
  disabled,
  integer,
}: {
  label: string;
  value: number;
  onChange: (value: number) => void;
  min?: number;
  max?: number;
  step?: number;
  suffix?: string;
  hint?: ReactNode;
  disabled?: boolean;
  integer?: boolean;
}) {
  const id = useId();
  const [draft, setDraft] = useState(String(value));
  const focusedRef = useRef(false);
  useEffect(() => {
    if (!focusedRef.current) setDraft(String(value));
  }, [value]);
  return (
    <div className="min-w-0">
      <label htmlFor={id} className="field-label">
        {label}
      </label>
      <div className="relative">
        <input
          id={id}
          type="number"
          inputMode={integer ? 'numeric' : 'decimal'}
          className="input tabular pr-12"
          value={draft}
          min={min}
          max={max}
          step={step}
          disabled={disabled}
          onFocus={() => {
            focusedRef.current = true;
          }}
          onChange={(e) => {
            const text = e.target.value;
            setDraft(text);
            const n = Number(text);
            if (text.trim() !== '' && Number.isFinite(n)) {
              onChange(integer ? Math.round(n) : n);
            }
          }}
          onBlur={() => {
            focusedRef.current = false;
            const n = Number(draft);
            if (draft.trim() === '' || !Number.isFinite(n)) {
              setDraft(String(value));
            } else {
              let clamped = integer ? Math.round(n) : n;
              if (min !== undefined) clamped = Math.max(min, clamped);
              if (max !== undefined) clamped = Math.min(max, clamped);
              if (clamped !== value) onChange(clamped);
              setDraft(String(clamped));
            }
          }}
        />
        {suffix ? <span className="pointer-events-none absolute top-1/2 right-2.5 -translate-y-1/2 text-[11px] text-faint">{suffix}</span> : null}
      </div>
      {hint ? <p className="field-hint">{hint}</p> : null}
    </div>
  );
}

export function TextField({
  label,
  value,
  onChange,
  placeholder,
  hint,
  mono,
  maxLength,
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  placeholder?: string;
  hint?: ReactNode;
  mono?: boolean;
  maxLength?: number;
}) {
  const id = useId();
  return (
    <div className="min-w-0">
      <label htmlFor={id} className="field-label">
        {label}
      </label>
      <input
        id={id}
        type="text"
        className={`input ${mono ? 'mono' : ''}`}
        value={value}
        placeholder={placeholder}
        maxLength={maxLength}
        onChange={(e) => onChange(e.target.value)}
      />
      {hint ? <p className="field-hint">{hint}</p> : null}
    </div>
  );
}

export function SelectField<T extends string>({
  label,
  value,
  onChange,
  options,
  hint,
}: {
  label: string;
  value: T;
  onChange: (value: T) => void;
  options: { value: T; label: string }[];
  hint?: ReactNode;
}) {
  const id = useId();
  return (
    <div className="min-w-0">
      <label htmlFor={id} className="field-label">
        {label}
      </label>
      <select id={id} className="input cursor-pointer" value={value} onChange={(e) => onChange(e.target.value as T)}>
        {options.map((o) => (
          <option key={o.value} value={o.value}>
            {o.label}
          </option>
        ))}
      </select>
      {hint ? <p className="field-hint">{hint}</p> : null}
    </div>
  );
}

export function Toggle({
  label,
  checked,
  onChange,
  hint,
  disabled,
}: {
  label: string;
  checked: boolean;
  onChange: (checked: boolean) => void;
  hint?: ReactNode;
  disabled?: boolean;
}) {
  return (
    <label className={`flex items-start gap-2.5 ${disabled ? 'opacity-60' : 'cursor-pointer'}`}>
      <button
        type="button"
        role="switch"
        aria-checked={checked}
        aria-label={label}
        disabled={disabled}
        onClick={() => onChange(!checked)}
        className={`relative mt-0.5 h-[18px] w-[32px] shrink-0 cursor-pointer rounded-full border transition-colors duration-150 disabled:cursor-not-allowed ${
          checked ? 'border-accent bg-accent' : 'border-borderstrong bg-panel3'
        }`}
      >
        <span
          className={`absolute top-[2px] h-[12px] w-[12px] rounded-full bg-white transition-all duration-150 ${checked ? 'left-[16px]' : 'left-[2px]'}`}
        />
      </button>
      <span className="min-w-0">
        <span className="block text-[12.5px] leading-tight font-medium text-text">{label}</span>
        {hint ? <span className="mt-0.5 block text-[11px] leading-snug text-faint">{hint}</span> : null}
      </span>
    </label>
  );
}

export function Segmented<T extends string>({
  value,
  onChange,
  options,
  ariaLabel,
}: {
  value: T;
  onChange: (value: T) => void;
  options: { value: T; label: string; title?: string }[];
  ariaLabel?: string;
}) {
  return (
    <div role="group" aria-label={ariaLabel} className="inline-flex flex-wrap rounded-lg border border-border bg-panel2 p-0.5">
      {options.map((o) => {
        const active = o.value === value;
        return (
          <button
            key={o.value}
            type="button"
            title={o.title}
            aria-pressed={active}
            onClick={() => onChange(o.value)}
            className={`cursor-pointer rounded-md px-2.5 py-1 text-[12px] font-medium transition-colors duration-150 ${
              active ? 'bg-accent text-white shadow-sm' : 'text-muted hover:bg-panel3 hover:text-text'
            }`}
          >
            {o.label}
          </button>
        );
      })}
    </div>
  );
}

export function Alert({
  tone,
  title,
  children,
  onDismiss,
}: {
  tone: 'info' | 'warn' | 'error' | 'success';
  title?: ReactNode;
  children?: ReactNode;
  onDismiss?: () => void;
}) {
  const styles = {
    info: 'border-accent/30 bg-accentsoft text-text',
    warn: 'border-warn/35 bg-warn/8 text-text',
    error: 'border-bad/40 bg-bad/8 text-text',
    success: 'border-good/35 bg-good/8 text-text',
  } as const;
  const Icon = tone === 'error' ? XCircle : tone === 'warn' ? AlertTriangle : tone === 'success' ? CheckCircle2 : Info;
  const iconColor = tone === 'error' ? 'text-bad' : tone === 'warn' ? 'text-warn' : tone === 'success' ? 'text-good' : 'text-accentstrong';
  return (
    <div className={`flex items-start gap-2.5 rounded-lg border px-3 py-2.5 text-[12.5px] leading-relaxed ${styles[tone]}`} role={tone === 'error' ? 'alert' : 'status'}>
      <Icon size={15} className={`mt-0.5 shrink-0 ${iconColor}`} />
      <div className="min-w-0 flex-1">
        {title ? <div className="font-semibold text-text">{title}</div> : null}
        {children ? <div className="text-muted">{children}</div> : null}
      </div>
      {onDismiss ? (
        <button type="button" onClick={onDismiss} aria-label="Dismiss" className="cursor-pointer rounded p-0.5 text-faint hover:bg-panel3 hover:text-text">
          <X size={14} />
        </button>
      ) : null}
    </div>
  );
}

export function Disclosure({
  summary,
  children,
  defaultOpen = false,
  right,
}: {
  summary: ReactNode;
  children: ReactNode;
  defaultOpen?: boolean;
  right?: ReactNode;
}) {
  return (
    <details className="group rounded-lg border border-border bg-panel2" open={defaultOpen}>
      <summary className="flex cursor-pointer list-none items-center justify-between gap-3 px-3 py-2 text-[12.5px] font-medium text-text select-none">
        <span className="flex min-w-0 items-center gap-2">
          <span className="text-faint transition-transform duration-150 group-open:rotate-90">▸</span>
          <span className="min-w-0">{summary}</span>
        </span>
        {right ? <span className="shrink-0">{right}</span> : null}
      </summary>
      <div className="border-t border-border px-3 py-3 text-[12.5px] leading-relaxed text-muted">{children}</div>
    </details>
  );
}

export function ProgressBar({ value, max, label }: { value: number; max: number; label?: ReactNode }) {
  const pct = max > 0 ? Math.min(100, Math.max(0, (value / max) * 100)) : 0;
  return (
    <div>
      {label ? <div className="mb-1 text-[11.5px] text-muted">{label}</div> : null}
      <div className="h-2 w-full overflow-hidden rounded-full bg-panel3" role="progressbar" aria-valuemin={0} aria-valuemax={max} aria-valuenow={value}>
        <div className="h-full rounded-full bg-accent transition-[width] duration-200" style={{ width: `${pct}%` }} />
      </div>
    </div>
  );
}

export function StatRow({ label, value, hint }: { label: ReactNode; value: ReactNode; hint?: ReactNode }) {
  return (
    <div className="flex items-baseline justify-between gap-4 border-b border-border/60 py-1.5 last:border-b-0">
      <span className="min-w-0 text-[12.5px] text-muted">
        {label}
        {hint ? <span className="ml-1 text-[11px] text-faint">{hint}</span> : null}
      </span>
      <span className="tabular min-w-0 max-w-[65%] text-right text-[12.5px] font-medium text-text [overflow-wrap:anywhere]">{value}</span>
    </div>
  );
}

export function EmptyState({ icon, title, description, action }: { icon?: ReactNode; title: string; description?: ReactNode; action?: ReactNode }) {
  return (
    <div className="flex flex-col items-center justify-center gap-2 rounded-xl border border-dashed border-borderstrong bg-panel2/50 px-6 py-10 text-center">
      {icon ? <div className="text-faint">{icon}</div> : null}
      <h3 className="text-[14px] font-semibold text-text">{title}</h3>
      {description ? <p className="max-w-md text-[12.5px] leading-relaxed text-muted">{description}</p> : null}
      {action ? <div className="mt-2">{action}</div> : null}
    </div>
  );
}

export function TableWrap({ children, maxHeight }: { children: ReactNode; maxHeight?: number }) {
  return (
    <div tabIndex={0} role="region" aria-label="Scrollable table" className="table-scroll overflow-auto rounded-lg border border-border" style={maxHeight ? { maxHeight } : undefined}>
      {children}
    </div>
  );
}

export function StatusDot({ active, label }: { active?: boolean; label: string }) {
  return (
    <span className="inline-flex items-center gap-1.5 text-[11.5px] text-muted">
      <span className={`inline-block h-1.5 w-1.5 rounded-full ${active ? 'bg-good' : 'bg-faint'}`} />
      {label}
    </span>
  );
}
