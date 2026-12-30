import type { ReactNode } from 'react';
import {
  Area,
  Bar,
  BarChart,
  CartesianGrid,
  Cell,
  ComposedChart,
  Legend,
  Line,
  ReferenceLine,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';

export const CHART_COLORS = [
  'var(--accent)',
  'var(--cyan)',
  'var(--good)',
  'var(--warn)',
  'var(--bad)',
  '#a78bfa',
  '#f472b6',
] as const;

export const CHART = {
  accent: 'var(--accent)',
  cyan: 'var(--cyan)',
  good: 'var(--good)',
  warn: 'var(--warn)',
  bad: 'var(--bad)',
  muted: 'var(--faint)',
  grid: 'var(--grid)',
  border: 'var(--border)',
};

export const AXIS_TICK = { fill: 'var(--faint)', fontSize: 11 } as const;
export const AXIS_LINE = { stroke: 'var(--border)' } as const;

export function smartFormat(v: number): string {
  if (!Number.isFinite(v)) return 'N/A';
  const abs = Math.abs(v);
  if (abs >= 1_000_000) return `${(v / 1_000_000).toFixed(2)}M`;
  if (abs >= 10_000) return `${(v / 1_000).toFixed(1)}K`;
  if (Number.isInteger(v)) return v.toLocaleString('en-US');
  return v.toFixed(abs < 1 ? 4 : 2);
}

interface TooltipEntry {
  name?: unknown;
  value?: unknown;
  color?: string;
  dataKey?: unknown;
}

function TooltipBody({
  active,
  payload,
  label,
  valueFormatter,
  labelFormatter,
}: {
  active?: boolean;
  payload?: readonly TooltipEntry[];
  label?: unknown;
  valueFormatter?: (v: number) => string;
  labelFormatter?: (l: unknown) => string;
}) {
  if (!active || !payload || payload.length === 0) return null;
  return (
    <div data-chart-tooltip className="max-w-[min(75vw,320px)] rounded-lg border border-borderstrong bg-panel px-3 py-2 text-xs shadow-lg">
      <div className="mb-1 font-semibold text-text">{labelFormatter ? labelFormatter(label) : String(label ?? '')}</div>
      <div className="flex flex-col gap-0.5">
        {payload.map((entry, i) => {
          const value = entry.value == null ? NaN : typeof entry.value === 'number' ? entry.value : Number(entry.value);
          const text = Number.isFinite(value) ? (valueFormatter ? valueFormatter(value) : smartFormat(value)) : String(entry.value ?? 'N/A');
          return (
            <div key={i} className="flex items-center justify-between gap-4">
              <span className="flex items-center gap-1.5 text-muted">
                <span className="inline-block h-2 w-2 rounded-sm" style={{ background: entry.color ?? 'var(--accent)' }} />
                {String(entry.name ?? entry.dataKey ?? '')}
              </span>
              <span className="tabular font-medium text-text">{text}</span>
            </div>
          );
        })}
      </div>
    </div>
  );
}

export interface SeriesDef {
  key: string;
  label: string;
  color?: string;
  kind?: 'line' | 'area' | 'bar';
  stackId?: string;
  strokeDasharray?: string;
  strokeWidth?: number;
  hideDot?: boolean;
}

/** General-purpose mixed line/area/bar chart used across every page. */
export function SeriesChart({
  data,
  xKey,
  series,
  height = 260,
  yFormatter = smartFormat,
  valueFormatter,
  labelFormatter,
  yWidth = 68,
  legend = true,
  xInterval,
  curve = 'monotone',
}: {
  data: Record<string, unknown>[];
  xKey: string;
  series: SeriesDef[];
  height?: number;
  yFormatter?: (v: number) => string;
  valueFormatter?: (v: number) => string;
  labelFormatter?: (l: unknown) => string;
  yWidth?: number;
  legend?: boolean;
  xInterval?: number | 'preserveStartEnd';
  curve?: 'monotone' | 'linear' | 'step';
}) {
  return (
    <div style={{ width: '100%', height }}>
      <ResponsiveContainer width="100%" height="100%">
        <ComposedChart data={data} margin={{ top: 8, right: 14, bottom: 2, left: 0 }}>
          <CartesianGrid stroke={CHART.grid} strokeDasharray="3 3" vertical={false} />
          <XAxis
            dataKey={xKey}
            tick={AXIS_TICK}
            tickLine={false}
            axisLine={AXIS_LINE}
            interval={xInterval ?? 'preserveStartEnd'}
            minTickGap={8}
          />
          <YAxis width={yWidth} tick={AXIS_TICK} tickLine={false} axisLine={false} tickFormatter={(v: number) => yFormatter(v)} />
          <Tooltip content={<TooltipBody valueFormatter={valueFormatter ?? yFormatter} labelFormatter={labelFormatter} />} />
          {legend ? (
            <Legend
              verticalAlign="bottom"
              iconType="circle"
              iconSize={7}
              wrapperStyle={{ fontSize: 11, color: 'var(--muted)', paddingTop: 6 }}
            />
          ) : null}
          {series.map((s, i) => {
            const color = s.color ?? CHART_COLORS[i % CHART_COLORS.length]!;
            if (s.kind === 'bar') {
              return (
                <Bar
                  isAnimationActive={false}
                  key={s.key}
                  dataKey={s.key}
                  name={s.label}
                  stackId={s.stackId}
                  fill={color}
                  radius={s.stackId ? undefined : [3, 3, 0, 0]}
                  maxBarSize={22}
                />
              );
            }
            if (s.kind === 'area') {
              return (
                <Area
                  isAnimationActive={false}
                  key={s.key}
                  type={curve}
                  dataKey={s.key}
                  name={s.label}
                  stroke={color}
                  fill={color}
                  fillOpacity={0.14}
                  strokeWidth={2}
                  dot={false}
                  activeDot={{ r: 3 }}
                  connectNulls={false}
                />
              );
            }
            return (
              <Line
                isAnimationActive={false}
                key={s.key}
                type={curve}
                dataKey={s.key}
                name={s.label}
                stroke={color}
                strokeWidth={s.strokeWidth ?? 2}
                strokeDasharray={s.strokeDasharray}
                dot={s.hideDot ? false : { r: 1.6, strokeWidth: 0, fill: color }}
                activeDot={{ r: 3.5 }}
                connectNulls={false}
              />
            );
          })}
        </ComposedChart>
      </ResponsiveContainer>
    </div>
  );
}

/** Signed vertical bar chart: positive values use the "good" colour, negative values the "bad" colour. */
export function SignedBarChart({
  data,
  xKey,
  valueKey,
  name,
  height = 240,
  valueFormatter = smartFormat,
  labelFormatter,
  zeroLabel = 'Zero (no difference)',
}: {
  data: Record<string, unknown>[];
  xKey: string;
  valueKey: string;
  name: string;
  height?: number;
  valueFormatter?: (v: number) => string;
  labelFormatter?: (l: unknown) => string;
  zeroLabel?: string;
}) {
  return (
    <div style={{ width: '100%', height }}>
      <ResponsiveContainer width="100%" height="100%">
        <BarChart data={data} margin={{ top: 8, right: 14, bottom: 2, left: 0 }}>
          <CartesianGrid stroke={CHART.grid} strokeDasharray="3 3" vertical={false} />
          <XAxis dataKey={xKey} tick={AXIS_TICK} tickLine={false} axisLine={AXIS_LINE} interval={0} height={58} angle={-35} textAnchor="end" />
          <YAxis
            width={56}
            tick={AXIS_TICK}
            tickLine={false}
            axisLine={false}
            tickFormatter={(v: number) => (Math.abs(v) >= 1000 ? `${(v / 1000).toFixed(1)}K` : String(v))}
          />
          <Tooltip cursor={{ fill: 'var(--accent-soft)' }} content={<TooltipBody valueFormatter={valueFormatter} labelFormatter={labelFormatter} />} wrapperStyle={{ outline: 'none', zIndex: 20 }} />
          <ReferenceLine y={0} stroke="var(--border-strong)" label={{ value: zeroLabel, position: 'insideBottomRight', fill: 'var(--faint)', fontSize: 10 }} />
          <Bar isAnimationActive={false} dataKey={valueKey} name={name} maxBarSize={46} radius={[3, 3, 0, 0]}>
            {data.map((row, i) => {
              const v = Number(row[valueKey]);
              return <Cell key={i} fill={v < 0 ? CHART.bad : CHART.good} />;
            })}
          </Bar>
        </BarChart>
      </ResponsiveContainer>
    </div>
  );
}

export function ChartNote({ children }: { children: ReactNode }) {
  return <p className="mt-2 text-[11.5px] leading-relaxed text-faint">{children}</p>;
}
