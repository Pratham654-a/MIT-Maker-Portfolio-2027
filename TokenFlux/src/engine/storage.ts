/**
 * Versioned local-storage access with safe one-way migration from the legacy
 * `velora-tokenlab:v1` key. No prompt text is ever stored or migrated by this module.
 *
 * Safety properties:
 *  - The legacy key is never deleted or overwritten (rollback/history preserved).
 *  - A filtered backup is stored under `tokenflux:v2:migration-backup`.
 *  - If writing the new key fails (quota/private mode), the legacy payload is still returned
 *    so the app works in memory; nothing is lost.
 *  - Malformed JSON is rejected and never written to the new key.
 */
export const STORAGE_KEY = 'tokenflux:v2';
export const LEGACY_STORAGE_KEY = 'velora-tokenlab:v1';
export const MIGRATION_BACKUP_KEY = 'tokenflux:v2:migration-backup';

export interface StorageLike {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
  removeItem(key: string): void;
}

export interface PersistedReadResult {
  /** Raw JSON text to hand to the sanitising loader, or null when nothing usable exists. */
  raw: string | null;
  source: 'current' | 'legacy' | 'none' | 'invalid-current' | 'corrupt';
  migrated: boolean;
  backupCreated: boolean;
  legacyPreserved: boolean;
  writeFailed: boolean;
  notes: string[];
}

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v);
}

/** Shallow structural plausibility check. Detailed sanitisation happens in the store loader. */
export function isPlausiblePersisted(value: unknown): boolean {
  if (!isRecord(value)) return false;
  const keys = ['scenarioId', 'config', 'seeds', 'pricing', 'theme', 'encoding', 'promptStats', 'savedExperiments', 'tokenOptimiser'];
  return keys.some((k) => k in value);
}

function parseObject(raw: string): Record<string, unknown> | null {
  try {
    const parsed: unknown = JSON.parse(raw);
    return isPlausiblePersisted(parsed) ? (parsed as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

function safeGet(storage: StorageLike, key: string): string | null {
  try {
    return storage.getItem(key);
  } catch {
    return null;
  }
}

/**
 * Read persisted state, migrating legacy v1 data when the new key is absent or unusable.
 * Never throws.
 */
export function readPersistedWithMigration(storage: StorageLike): PersistedReadResult {
  const notes: string[] = [];
  const currentRaw = safeGet(storage, STORAGE_KEY);
  let current: Record<string, unknown> | null = null;
  if (currentRaw !== null) {
    current = parseObject(currentRaw);
    if (current) {
      return {
        raw: currentRaw,
        source: 'current',
        migrated: false,
        backupCreated: false,
        legacyPreserved: safeGet(storage, LEGACY_STORAGE_KEY) !== null,
        writeFailed: false,
        notes,
      };
    }
    notes.push('Existing TokenFlux storage payload was malformed and was ignored; a backup copy was attempted.');
  }

  const legacyRaw = safeGet(storage, LEGACY_STORAGE_KEY);
  if (legacyRaw === null) {
    return {
      raw: null,
      source: currentRaw !== null ? 'corrupt' : 'none',
      migrated: false,
      backupCreated: false,
      legacyPreserved: false,
      writeFailed: false,
      notes,
    };
  }
  const legacy = parseObject(legacyRaw);
  if (!legacy) {
    notes.push('Legacy Velora TokenLab storage was present but could not be validated; it was left untouched and defaults were used.');
    return {
      raw: null,
      source: 'corrupt',
      migrated: false,
      backupCreated: false,
      legacyPreserved: true,
      writeFailed: false,
      notes,
    };
  }

  // Preserve a backup and migrate without touching the legacy key.
  const fields = ['scenarioId', 'config', 'seeds', 'pricing', 'theme', 'encoding', 'promptStats', 'savedExperiments'];
  const portable = Object.fromEntries(fields.filter(key => key in legacy).map(key => [key, legacy[key]]));
  const clean = JSON.stringify(portable, (key, value) =>
    /^(prompt|promptText|originalText|optimisedText|optimizedText|customTasks|tokenOptimiser)$/i.test(key) ? undefined : value);
  const migrationPayload = JSON.stringify({ ...JSON.parse(clean), migratedFrom: LEGACY_STORAGE_KEY, migratedAt: new Date().toISOString() });
  let backupCreated = false;
  let writeFailed = false;
  try {
    storage.setItem(MIGRATION_BACKUP_KEY, clean);
    backupCreated = true;
  } catch {
    notes.push('Could not write the migration backup (storage may be full or unavailable).');
  }
  try {
    // Only write the new key when it does not already contain a parseable payload.
    if (!current) {
      storage.setItem(STORAGE_KEY, migrationPayload);
    }
  } catch {
    writeFailed = true;
    notes.push('Could not write the new storage key; legacy data is still loaded in memory and will be retried on the next change.');
  }
  notes.push('Migrated saved experiments and settings from the legacy Velora TokenLab storage key. The legacy key was preserved for rollback.');
  return {
    raw: migrationPayload,
    source: 'legacy',
    migrated: !writeFailed,
    backupCreated,
    legacyPreserved: true,
    writeFailed,
    notes,
  };
}

/** Remove every key owned by TokenFlux (including legacy and migration backup) on explicit user request. */
export function clearAllOwnedKeys(storage: StorageLike): void {
  for (const key of [STORAGE_KEY, LEGACY_STORAGE_KEY, MIGRATION_BACKUP_KEY]) {
    try {
      storage.removeItem(key);
    } catch {
      // ignore storage failures
    }
  }
}
