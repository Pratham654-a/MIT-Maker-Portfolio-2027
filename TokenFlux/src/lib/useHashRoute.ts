import { useCallback, useEffect, useState } from 'react';

export type RouteId =
  | 'overview'
  | 'optimiser'
  | 'capacity'
  | 'scheduler'
  | 'simulation'
  | 'benchmarks'
  | 'comparison'
  | 'rescue'
  | 'validation'
  | 'finance'
  | 'recommendation'
  | 'reports'
  | 'settings'
  | 'methodology';

export const ROUTES: RouteId[] = [
  'overview',
  'optimiser',
  'capacity',
  'scheduler',
  'simulation',
  'benchmarks',
  'comparison',
  'rescue',
  'validation',
  'finance',
  'recommendation',
  'reports',
  'settings',
  'methodology',
];

function parseHash(): RouteId {
  const raw = window.location.hash.replace(/^#\/?/, '').split('?')[0] ?? '';
  return (ROUTES as string[]).includes(raw) ? (raw as RouteId) : 'overview';
}

/** Minimal hash-based router (works with static hosting and page refreshes). */
export function useHashRoute(): [RouteId, (route: RouteId) => void] {
  const [route, setRoute] = useState<RouteId>(() => (typeof window === 'undefined' ? 'overview' : parseHash()));

  useEffect(() => {
    const onChange = () => setRoute(parseHash());
    window.addEventListener('hashchange', onChange);
    return () => window.removeEventListener('hashchange', onChange);
  }, []);

  const navigate = useCallback((next: RouteId) => {
    if (window.location.hash !== `#/${next}`) {
      window.location.hash = `#/${next}`;
    } else {
      setRoute(next);
    }
    window.scrollTo({ top: 0, behavior: 'auto' });
  }, []);

  return [route, navigate];
}
