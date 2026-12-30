import 'package:sqflite/sqflite.dart';

class JudicialApiSchema {
  static const version = 13;

  /// Run once after the V11 tables exist, inside the schema upgrade transaction.
  static Future<void> upgradeCreditAccounting(DatabaseExecutor db) async {
    await db.execute('''
      ALTER TABLE judicial_api_usage ADD COLUMN dispatchState TEXT NOT NULL
        DEFAULT 'Legacy' CHECK(dispatchState IN (
          'Legacy', 'Reserved', 'Dispatched', 'Cancelled', 'Interrupted'
        ))
    ''');
    await db.execute('''
      CREATE TABLE judicial_api_budgets (
        provider TEXT NOT NULL,
        isSimulated INTEGER NOT NULL CHECK(isSimulated IN (0, 1)),
        totalUnits INTEGER NOT NULL CHECK(totalUnits >= 0),
        reserveUnits INTEGER NOT NULL CHECK(reserveUnits BETWEEN 0 AND totalUnits),
        PRIMARY KEY (provider, isSimulated)
      )
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX idx_judicial_api_usage_active_case
      ON judicial_api_usage(provider, isSimulated, externalCaseId)
      WHERE requestStatus = 'Pending' AND dispatchState <> 'Legacy'
    ''');
    await db.execute('''
      CREATE INDEX idx_judicial_api_usage_budget
      ON judicial_api_usage(provider, isSimulated)
    ''');
  }

  static Future<void> createTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS judicial_api_cache (
        provider TEXT NOT NULL,
        externalCaseId TEXT NOT NULL,
        recordJson TEXT NOT NULL,
        cachedAt TEXT NOT NULL,
        expiresAt TEXT NOT NULL,
        lastAccessedAt TEXT NOT NULL,
        PRIMARY KEY (provider, externalCaseId)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS judicial_api_failures (
        provider TEXT NOT NULL,
        externalCaseId TEXT NOT NULL,
        consecutiveFailures INTEGER NOT NULL
          CHECK(consecutiveFailures >= 1),
        failureType TEXT NOT NULL,
        statusCode INTEGER,
        lastFailedAt TEXT NOT NULL,
        retryAllowed INTEGER NOT NULL
          CHECK(retryAllowed IN (0, 1)),
        nextRetryAt TEXT,
        PRIMARY KEY (provider, externalCaseId)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS judicial_api_usage (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        provider TEXT NOT NULL,
        externalCaseId TEXT NOT NULL,
        requestType TEXT NOT NULL,
        costUnits INTEGER NOT NULL
          CHECK(costUnits >= 0),
        isSimulated INTEGER NOT NULL DEFAULT 1
          CHECK(isSimulated IN (0, 1)),
        requestStatus TEXT NOT NULL
          CHECK(requestStatus IN (
            'Pending',
            'Success',
            'Failed'
          )),
        requestedAt TEXT NOT NULL,
        completedAt TEXT,
        failureType TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS
        idx_judicial_api_cache_expiry
      ON judicial_api_cache(expiresAt)
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS
        idx_judicial_api_cache_access
      ON judicial_api_cache(lastAccessedAt)
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS
        idx_judicial_api_failure_retry
      ON judicial_api_failures(nextRetryAt)
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS
        idx_judicial_api_usage_requested
      ON judicial_api_usage(requestedAt)
    ''');
  }
}
