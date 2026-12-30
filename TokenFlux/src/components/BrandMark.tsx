import { useId } from 'react';

/**
 * TokenFlux brand mark — an original vector symbol of converging computational
 * flow paths meeting at a token node. Legible from favicon size upward and
 * tuned for both dark and light surfaces via the tile gradient.
 */
export function BrandMark({
  size = 32,
  className = '',
  title = 'TokenFlux',
}: {
  size?: number | string;
  className?: string;
  title?: string;
}) {
  const uid = useId().replace(/[^a-zA-Z0-9_-]/g, '');
  const tile = `tf-tile-${uid}`;
  const flow = `tf-flow-${uid}`;
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 48 48"
      role="img"
      aria-label={title}
      className={className}
      focusable="false"
    >
      <defs>
        <linearGradient id={tile} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#5b5bf5" />
          <stop offset="0.55" stopColor="#4f46e5" />
          <stop offset="1" stopColor="#06b6d4" />
        </linearGradient>
        <linearGradient id={flow} x1="0" y1="1" x2="1" y2="0">
          <stop offset="0" stopColor="#ffffff" stopOpacity="0.72" />
          <stop offset="1" stopColor="#ffffff" stopOpacity="0.98" />
        </linearGradient>
      </defs>
      <rect width="48" height="48" rx="12" fill={`url(#${tile})`} />
      {/* Three flowing computational paths converge into the token node */}
      <path d="M8 31.5c6.2-0.2 9.4-3.4 12.6-7.4 1.9-2.4 3.6-4.6 6-6.2" fill="none" stroke={`url(#${flow})`} strokeWidth="2.6" strokeLinecap="round" />
      <path d="M9 17c4.6 0.4 7.2 2.9 9.8 6.1 1.5 1.9 3 3.8 5.2 5.4" fill="none" stroke="#ffffff" strokeOpacity="0.86" strokeWidth="2.4" strokeLinecap="round" />
      <path d="M22.5 39c0-4.4 1.9-7.4 4.6-10.1" fill="none" stroke="#ffffff" strokeOpacity="0.8" strokeWidth="2.4" strokeLinecap="round" />
      {/* Token node */}
      <path d="M35 14.6l6 3.5v6.9l-6 3.5-6-3.5v-6.9z" fill="#ffffff" fillOpacity="0.16" stroke="#ffffff" strokeWidth="2.2" strokeLinejoin="round" />
      <circle cx="35" cy="21.5" r="2.5" fill="#ffffff" />
    </svg>
  );
}
