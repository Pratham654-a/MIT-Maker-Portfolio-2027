import 'fee_balance.dart';

import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

import 'app_config.dart';
import 'judicial_twin_service.dart';
import 'ecourts/cache/judicial_api_schema.dart';
import 'diary_migration/diary_schema.dart';
import 'master_a1_schema.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();

  static const _allowedTestFileNames = {
    'vakildesk_v11_migration_test.db',
    'vakildesk_v11_fresh_test.db',
    'synthetic_v10.db',
    'synthetic_v11.db',
    'synthetic_v12.db',
    'synthetic_v13.db',
    'synthetic_v14.db',
    'synthetic_v12_upgrade.db',
    'synthetic_v13_upgrade.db',
    'synthetic_v14_rollback.db',
  };

  /// Rejects any database file that is not explicitly owned by the active
  /// build configuration or by the dedicated synthetic test allowlist.
  static void validateDatabaseName(String fileName, AppConfig config) {
    if (fileName == AppConfig.productionDatabaseName) {
      if (config.isEvaluation) {
        throw StateError(
          'Evaluation build refuses the production database file.',
        );
      }
      return;
    }
    if (fileName == AppConfig.evaluationDatabaseName) {
      if (!config.isEvaluation) {
        throw StateError(
          'Production build refuses the evaluation database file.',
        );
      }
      return;
    }
    if (_allowedTestFileNames.contains(fileName)) return;
    throw ArgumentError.value(
      fileName,
      'fileName',
      'Unsupported database filename',
    );
  }

  void validateCurrentIsolation() {
    final config = AppConfig.current;
    validateDatabaseName(config.databaseName, config);
    if (config.isEvaluation &&
        config.databaseName == AppConfig.productionDatabaseName) {
      throw StateError('Evaluation build cannot use the production database.');
    }
  }

  Future<Database> openMigrationTestDatabase(
    String fileName, {
    String? directory,
    int version = MasterA1Schema.version,
  }) async {
    if (!_allowedTestFileNames.contains(fileName)) {
      throw ArgumentError('Only dedicated test databases are allowed');
    }
    if (version < 10 || version > MasterA1Schema.version) {
      throw ArgumentError.value(version, 'version');
    }
    return _initDB(fileName, directory: directory, version: version);
  }

  static Database? _database;

  DatabaseHelper._init();

  Future<void> _synchronizeJudicialTwin(
    DatabaseExecutor txn,
    int caseId,
  ) async {
    final existingTwins = await txn.query(
      'judicial_twins',
      where: 'caseId = ?',
      whereArgs: [caseId],
      limit: 1,
    );

    if (existingTwins.isEmpty) {
      return;
    }

    final service = JudicialTwinService.instance;

    await service.refreshTwinStateInTransaction(txn, caseId);

    await service.captureLocalProvenanceInTransaction(txn, caseId);
  }

  Future<Database> get database async {
    if (!AppConfig.initialized) {
      throw StateError('Build configuration required');
    }
    final config = AppConfig.current;
    final cached = _database;
    if (cached != null && cached.isOpen) {
      if (basename(cached.path) != config.databaseName) {
        throw StateError('Database does not match build identity');
      }
      return cached;
    }
    validateCurrentIsolation();
    _database = await _initDB(config.databaseName);
    return _database!;
  }

  Future<Database> _initDB(
    String fileName, {
    String? directory,
    int version = MasterA1Schema.version,
  }) async {
    if (!_allowedTestFileNames.contains(fileName)) {
      validateDatabaseName(fileName, AppConfig.current);
    }
    final dbPath = directory ?? await getDatabasesPath();
    final path = join(dbPath, fileName);

    return await openDatabase(
      path,
      version: version,

      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },

      onCreate: _createDB,
      onUpgrade: _upgradeDB,
      onDowngrade: (_, _, _) => throw StateError('Database downgrade refused'),
    );
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
     
CREATE TABLE cases (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  caseNumber TEXT NOT NULL,
  clientName TEXT NOT NULL,
  courtName TEXT NOT NULL,
  hearingDate TEXT,
 
status TEXT NOT NULL DEFAULT 'Pending',
clientId INTEGER REFERENCES clients(id) ON DELETE RESTRICT,
archivedAt TEXT

)

    ''');
    await _createClientsTable(db);
    await _createDocumentsTable(db);
    await _createAccountingTables(db);
    await _createTasksTable(db);
    await _createJudicialTwinsTable(db);
    await _createJudicialEventsTable(db);
    await _createJudicialStateSnapshotsTable(db);
    await _createJudicialDataSourcesTable(db);
    await _createReconciliationTable(db);
    if (version >= 11) await JudicialApiSchema.createTables(db);
    if (version >= 12) await JudicialApiSchema.upgradeCreditAccounting(db);
    if (version >= 13) await DiarySchema.createTables(db);
    if (version >= 14) await MasterA1Schema.createTables(db);
  }

  Future<void> _createClientsTable(Database db) async {
    await db.execute('''
    CREATE TABLE IF NOT EXISTS clients (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      phone TEXT,
      email TEXT,
      address TEXT,
      notes TEXT
    )
  ''');
  }

  Future<void> _createAccountingTables(Database db) async {
    await db.execute('''
    CREATE TABLE IF NOT EXISTS fees (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      caseId INTEGER NOT NULL REFERENCES cases(id) ON DELETE RESTRICT,
      description TEXT NOT NULL,
      amount INTEGER NOT NULL CHECK(amount > 0),
      createdAt TEXT NOT NULL
    )
  ''');

    await db.execute('''
    CREATE TABLE IF NOT EXISTS payments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      feeId INTEGER NOT NULL REFERENCES fees(id) ON DELETE RESTRICT,
      amount INTEGER NOT NULL CHECK(amount > 0),
      paymentDate TEXT NOT NULL,
      paymentMethod TEXT NOT NULL,
      notes TEXT
    )
  ''');
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
        "ALTER TABLE cases ADD COLUMN status TEXT NOT NULL DEFAULT 'Pending'",
      );
    }
    if (oldVersion < 3) {
      await _createClientsTable(db);
    }

    if (oldVersion < 4) {
      await db.execute(
        'ALTER TABLE cases ADD COLUMN clientId INTEGER REFERENCES clients(id) ON DELETE RESTRICT',
      );
    }
    if (oldVersion < 5) {
      await _createDocumentsTable(db);
    }

    if (oldVersion < 6) {
      await _createAccountingTables(db);
    }

    if (oldVersion < 7) {
      await _createTasksTable(db);
    }
    if (oldVersion < 8) {
      await _createJudicialTwinsTable(db);
      await _createJudicialEventsTable(db);
      await _createJudicialStateSnapshotsTable(db);
      await _createJudicialDataSourcesTable(db);
    }
    if (oldVersion < 9) {
      await _createReconciliationTable(db);
    }
    if (oldVersion < 10) {
      await db.execute('ALTER TABLE cases ADD COLUMN archivedAt TEXT');
    }
    if (oldVersion < 11 && newVersion >= 11) {
      await JudicialApiSchema.createTables(db);
    }
    if (oldVersion < 12 && newVersion >= 12) {
      await JudicialApiSchema.upgradeCreditAccounting(db);
    }
    if (oldVersion < 13 && newVersion >= 13) {
      await DiarySchema.upgradeToV13(db);
    }
    if (oldVersion < 14 && newVersion >= 14) {
      await MasterA1Schema.createTables(db);
    }
  }

  Future<void> _createJudicialTwinsTable(Database db) async {
    await db.execute('''
    CREATE TABLE IF NOT EXISTS judicial_twins (
      id INTEGER PRIMARY KEY AUTOINCREMENT,

      caseId INTEGER NOT NULL UNIQUE
        REFERENCES cases(id) ON DELETE RESTRICT,

      externalCaseId TEXT,

      twinVersion INTEGER NOT NULL DEFAULT 1
        CHECK(twinVersion >= 1),

      syncStatus TEXT NOT NULL DEFAULT 'LocalOnly'
        CHECK(syncStatus IN (
          'LocalOnly',
          'PendingSync',
          'Synced',
          'Conflict',
          'Error'
        )),

      createdAt TEXT NOT NULL,
      updatedAt TEXT NOT NULL,
      lastSyncedAt TEXT
    )
  ''');
  }

  Future<void> _createJudicialEventsTable(Database db) async {
    await db.execute('''
    CREATE TABLE IF NOT EXISTS judicial_events (
      id INTEGER PRIMARY KEY AUTOINCREMENT,

      twinId INTEGER NOT NULL
        REFERENCES judicial_twins(id) ON DELETE RESTRICT,

      eventType TEXT NOT NULL,

      title TEXT NOT NULL,

      description TEXT,

      previousState TEXT,

      newState TEXT,

      sourceType TEXT NOT NULL DEFAULT 'Local',

      sourceReference TEXT,

      eventTime TEXT NOT NULL,

      recordedAt TEXT NOT NULL,

      verificationStatus TEXT NOT NULL DEFAULT 'Unverified'
        CHECK(verificationStatus IN (
          'Unverified',
          'Verified',
          'Disputed'
        ))
    )
  ''');

    await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_judicial_events_twin_time
    ON judicial_events(twinId, eventTime)
  ''');
  }

  Future<void> _createJudicialStateSnapshotsTable(Database db) async {
    await db.execute('''
    CREATE TABLE IF NOT EXISTS judicial_state_snapshots (
      id INTEGER PRIMARY KEY AUTOINCREMENT,

      twinId INTEGER NOT NULL
        REFERENCES judicial_twins(id) ON DELETE RESTRICT,

      stateVersion INTEGER NOT NULL
        CHECK(stateVersion >= 1),

      stateData TEXT NOT NULL,

      changeSummary TEXT,

      sourceType TEXT NOT NULL DEFAULT 'Local',

      triggerEventId INTEGER
        REFERENCES judicial_events(id) ON DELETE RESTRICT,

      createdAt TEXT NOT NULL,

      UNIQUE(twinId, stateVersion)
    )
  ''');

    await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_judicial_snapshots_time
    ON judicial_state_snapshots(twinId, createdAt)
  ''');
  }

  Future<void> _createJudicialDataSourcesTable(Database db) async {
    await db.execute('''
    CREATE TABLE IF NOT EXISTS judicial_data_sources (
      id INTEGER PRIMARY KEY AUTOINCREMENT,

      twinId INTEGER NOT NULL
        REFERENCES judicial_twins(id) ON DELETE RESTRICT,

      sourceType TEXT NOT NULL,

      sourceName TEXT NOT NULL,

      sourceReference TEXT,

      fieldName TEXT NOT NULL,

      fieldValue TEXT,

      verificationStatus TEXT NOT NULL DEFAULT 'Unverified'
        CHECK(verificationStatus IN (
          'Unverified',
          'Verified',
          'Disputed'
        )),

      observedAt TEXT,

      recordedAt TEXT NOT NULL,

      verifiedAt TEXT,

      verifiedBy TEXT
    )
  ''');

    await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_judicial_sources_field
    ON judicial_data_sources(twinId, fieldName)
  ''');
  }

  Future<void> _createTasksTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tasks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        caseId INTEGER NOT NULL
          REFERENCES cases(id) ON DELETE RESTRICT,
        title TEXT NOT NULL,
        description TEXT,
        dueDate TEXT,
        priority TEXT NOT NULL DEFAULT 'Medium'
          CHECK(priority IN ('High', 'Medium', 'Low')),
        status TEXT NOT NULL DEFAULT 'Pending'
          CHECK(status IN ('Pending', 'Completed')),
        createdAt TEXT NOT NULL,
        completedAt TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_tasks_caseId
      ON tasks(caseId)
    ''');
  }

  Future<void> _createDocumentsTable(Database db) async {
    await db.execute('''
    CREATE TABLE IF NOT EXISTS documents (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      caseId INTEGER REFERENCES cases(id) ON DELETE RESTRICT,
      name TEXT NOT NULL,
      filePath TEXT NOT NULL,
      category TEXT NOT NULL,
      addedAt TEXT NOT NULL
    )
  ''');
  }

  Future<int> insertTask(
    Map<String, dynamic> taskData, {
    Database? database,
    Future<void> Function(Transaction)? beforeInsert,
  }) async {
    final db = database ?? await instance.database;

    return await db.transaction((txn) async {
      await beforeInsert?.call(txn);
      final caseId = taskData['caseId'] as int;

      await _synchronizeJudicialTwin(txn, caseId);

      final taskId = await txn.insert('tasks', taskData);

      await _synchronizeJudicialTwin(txn, caseId);

      return taskId;
    });
  }

  Future<List<Map<String, dynamic>>> getTasks({
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await instance.database;

    return await db.rawQuery('''
      SELECT tasks.*, cases.caseNumber, cases.clientName, cases.courtName, cases.caseType, cases.caseYear
      FROM tasks
      INNER JOIN cases ON tasks.caseId = cases.id
      ORDER BY tasks.id DESC
    ''');
  }

  Future<List<Map<String, dynamic>>> getTasksByCase(int caseId) async {
    final db = await instance.database;

    return await db.query(
      'tasks',
      where: 'caseId = ?',
      whereArgs: [caseId],
      orderBy: 'id DESC',
    );
  }

  Future<int> updateTask(int id, Map<String, dynamic> taskData) async {
    final db = await instance.database;

    return await db.transaction((txn) async {
      final existingTasks = await txn.query(
        'tasks',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );

      if (existingTasks.isEmpty) {
        return 0;
      }

      final oldCaseId = existingTasks.first['caseId'] as int;

      final newCaseId = taskData.containsKey('caseId')
          ? taskData['caseId'] as int
          : oldCaseId;

      final affectedCases = <int>{oldCaseId, newCaseId};

      for (final caseId in affectedCases) {
        await _synchronizeJudicialTwin(txn, caseId);
      }

      final updated = await txn.update(
        'tasks',
        taskData,
        where: 'id = ?',
        whereArgs: [id],
      );

      if (updated != 1) {
        throw StateError('Task update failed');
      }

      for (final caseId in affectedCases) {
        await _synchronizeJudicialTwin(txn, caseId);
      }

      return updated;
    });
  }

  Future<int> deleteTask(int id) async {
    final db = await instance.database;

    return await db.transaction((txn) async {
      final existingTasks = await txn.query(
        'tasks',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );

      if (existingTasks.isEmpty) {
        return 0;
      }

      final caseId = existingTasks.first['caseId'] as int;

      await _synchronizeJudicialTwin(txn, caseId);

      final deleted = await txn.delete(
        'tasks',
        where: 'id = ?',
        whereArgs: [id],
      );

      if (deleted != 1) {
        throw StateError('Task deletion failed');
      }

      await _synchronizeJudicialTwin(txn, caseId);

      return deleted;
    });
  }

  Future<int> insertCase(Map<String, String> caseData) async {
    final db = await instance.database;

    return await db.transaction((txn) async {
      final caseId = await txn.insert('cases', caseData);

      final service = JudicialTwinService.instance;

      await service.initializeTwinInTransaction(txn, caseId);

      await service.captureLocalProvenanceInTransaction(txn, caseId);

      return caseId;
    });
  }

  Future<List<Map<String, dynamic>>> getCases({
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await instance.database;
    return await db.query('cases', orderBy: 'id DESC');
  }

  Future<int> archiveCase(int id) async {
    final db = await instance.database;

    return await db.transaction((txn) async {
      final cases = await txn.query(
        'cases',
        where: 'id = ? AND archivedAt IS NULL',
        whereArgs: [id],
        limit: 1,
      );

      if (cases.isEmpty) return 0;

      final service = JudicialTwinService.instance;

      await service.initializeTwinInTransaction(txn, id);

      await _synchronizeJudicialTwin(txn, id);

      final updated = await txn.update(
        'cases',
        {'archivedAt': DateTime.now().toUtc().toIso8601String()},
        where: 'id = ? AND archivedAt IS NULL',
        whereArgs: [id],
      );

      if (updated != 1) {
        throw StateError('Case archive failed');
      }

      await _synchronizeJudicialTwin(txn, id);

      return updated;
    });
  }

  Future<int> restoreCase(int id) async {
    final db = await instance.database;

    return await db.transaction((txn) async {
      final cases = await txn.query(
        'cases',
        where: 'id = ? AND archivedAt IS NOT NULL',
        whereArgs: [id],
        limit: 1,
      );

      if (cases.isEmpty) return 0;

      final service = JudicialTwinService.instance;

      await service.initializeTwinInTransaction(txn, id);

      await _synchronizeJudicialTwin(txn, id);

      final updated = await txn.update(
        'cases',
        {'archivedAt': null},
        where: 'id = ? AND archivedAt IS NOT NULL',
        whereArgs: [id],
      );

      if (updated != 1) {
        throw StateError('Case restoration failed');
      }

      await _synchronizeJudicialTwin(txn, id);

      return updated;
    });
  }

  Future<List<Map<String, dynamic>>> getArchivedCases() async {
    final db = await instance.database;

    return await db.query(
      'cases',
      where: 'archivedAt IS NOT NULL',
      orderBy: 'archivedAt DESC',
    );
  }

  Future<List<Map<String, dynamic>>> getActiveCases() async {
    final db = await instance.database;

    return await db.query(
      'cases',
      where: 'archivedAt IS NULL',
      orderBy: 'id DESC',
    );
  }

  Future<int> deleteCase(int id) async {
    throw StateError(
      'Permanent case deletion is disabled. '
      'Please archive the case instead.',
    );
  }

  Future<int> updateCase(int id, Map<String, dynamic> caseData) async {
    final db = await instance.database;

    return await db.transaction((txn) async {
      final existingCases = await txn.query(
        'cases',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );

      if (existingCases.isEmpty) {
        return 0;
      }

      await _synchronizeJudicialTwin(txn, id);

      final updated = await txn.update(
        'cases',
        caseData,
        where: 'id = ?',
        whereArgs: [id],
      );

      if (updated != 1) {
        throw StateError('Case update failed');
      }

      await _synchronizeJudicialTwin(txn, id);

      return updated;
    });
  }

  Future<int> insertClient(Map<String, String> clientData) async {
    final db = await instance.database;
    return await db.insert('clients', clientData);
  }

  Future<List<Map<String, dynamic>>> getClients() async {
    final db = await instance.database;
    return await db.query('clients', orderBy: 'id DESC');
  }

  Future<int> updateClient(int id, Map<String, String> clientData) async {
    final db = await instance.database;

    return await db.transaction((txn) async {
      final existingClients = await txn.query(
        'clients',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );

      if (existingClients.isEmpty) {
        return 0;
      }

      final linkedCases = await txn.query(
        'cases',
        columns: ['id'],
        where: 'clientId = ?',
        whereArgs: [id],
      );

      final caseIds = linkedCases.map((item) => item['id'] as int).toList();

      for (final caseId in caseIds) {
        await _synchronizeJudicialTwin(txn, caseId);
      }

      final updated = await txn.update(
        'clients',
        clientData,
        where: 'id = ?',
        whereArgs: [id],
      );

      if (updated != 1) {
        throw StateError('Client update failed');
      }

      if (clientData.containsKey('name')) {
        await txn.update(
          'cases',
          {'clientName': clientData['name']},
          where: 'clientId = ?',
          whereArgs: [id],
        );
      }

      for (final caseId in caseIds) {
        await _synchronizeJudicialTwin(txn, caseId);
      }

      return updated;
    });
  }

  Future<int> deleteClient(int id) async {
    final db = await instance.database;

    return await db.delete('clients', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> getCasesByClient(int clientId) async {
    final db = await instance.database;

    return await db.query(
      'cases',
      where: 'clientId = ?',
      whereArgs: [clientId],
      orderBy: 'id DESC',
    );
  }

  Future<int> insertFee(Map<String, dynamic> input) async {
    final feeData = Map<String, dynamic>.unmodifiable(input);
    FeeBalance.validatePaise(feeData['amount']);
    final db = await instance.database;

    return await db.transaction((txn) async {
      final caseId = feeData['caseId'] as int;

      await _synchronizeJudicialTwin(txn, caseId);

      final feeId = await txn.insert('fees', feeData);

      await _synchronizeJudicialTwin(txn, caseId);

      return feeId;
    });
  }

  Future<List<Map<String, dynamic>>> getFeesByClient(int clientId) async {
    final db = await instance.database;

    return await db.rawQuery(
      '''
      SELECT fees.*, cases.caseNumber, cases.clientName,
      COALESCE(paid.paidAmount, 0) AS paidAmount
    FROM fees
    INNER JOIN cases ON fees.caseId = cases.id
    LEFT JOIN (SELECT feeId, SUM(amount) AS paidAmount FROM payments GROUP BY feeId) paid ON paid.feeId = fees.id
      WHERE cases.clientId = ?
      ORDER BY fees.id DESC
    ''',
      [clientId],
    );
  }

  Future<List<Map<String, dynamic>>> getFees({
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await instance.database;

    return await db.rawQuery('''
    SELECT fees.*, cases.caseNumber, cases.clientName,
    COALESCE(paid.paidAmount, 0) AS paidAmount
    FROM fees
    INNER JOIN cases ON fees.caseId = cases.id
    LEFT JOIN (SELECT feeId, SUM(amount) AS paidAmount FROM payments GROUP BY feeId) paid ON paid.feeId = fees.id
    ORDER BY fees.id DESC
  ''');
  }

  Future<int> insertPayment(
    Map<String, dynamic> input, {
    Database? database,
    int? expectedOutstanding,
  }) async {
    final paymentData = Map<String, dynamic>.unmodifiable(input);
    FeeBalance.validatePaise(paymentData['amount']);
    final db = database ?? await instance.database;

    return await db.transaction((txn) async {
      final feeId = paymentData['feeId'] as int;

      final fees = await txn.query(
        'fees',
        where: 'id = ?',
        whereArgs: [feeId],
        limit: 1,
      );

      if (fees.isEmpty) {
        throw StateError('Fee record not found');
      }

      final caseId = fees.first['caseId'] as int;
      final paid = Sqflite.firstIntValue(
        await txn.rawQuery(
          'SELECT COALESCE(SUM(amount),0) FROM payments WHERE feeId = ?',
          [feeId],
        ),
      )!;
      final remaining = (fees.single['amount'] as int) - paid;
      // Compare the reviewed balance under the same lock as the write.
      if ((expectedOutstanding != null && remaining != expectedOutstanding) ||
          (paymentData['amount'] as int) > remaining) {
        throw StateError('The fee balance has changed or is insufficient.');
      }
      final repeated = await txn.query(
        'payments',
        columns: ['id'],
        where:
            'feeId = ? AND amount = ? AND substr(paymentDate,1,10) = substr(?,1,10) '
            'AND paymentMethod = ? AND COALESCE(notes, ?) = ?',
        whereArgs: [
          feeId,
          paymentData['amount'],
          paymentData['paymentDate'],
          paymentData['paymentMethod'],
          '',
          paymentData['notes'] ?? '',
        ],
        limit: 1,
      );
      if (repeated.isNotEmpty) {
        throw StateError('Duplicate payment. Check the payment history.');
      }

      await _synchronizeJudicialTwin(txn, caseId);

      final paymentId = await txn.insert('payments', paymentData);

      await _synchronizeJudicialTwin(txn, caseId);

      return paymentId;
    });
  }

  Future<List<Map<String, dynamic>>> getPayments(int feeId) async {
    final db = await instance.database;

    return await db.query(
      'payments',
      where: 'feeId = ?',
      whereArgs: [feeId],
      orderBy: 'paymentDate DESC, id DESC',
    );
  }

  Future<int> insertDocument(Map<String, dynamic> documentData) async {
    final db = await instance.database;

    return await db.transaction((txn) async {
      final caseId = documentData['caseId'] as int?;

      if (caseId != null) {
        await _synchronizeJudicialTwin(txn, caseId);
      }

      final documentId = await txn.insert('documents', documentData);

      if (caseId != null) {
        await _synchronizeJudicialTwin(txn, caseId);
      }

      return documentId;
    });
  }

  Future<List<Map<String, dynamic>>> getDocumentsByClient(int clientId) async {
    final db = await instance.database;

    return await db.rawQuery(
      '''
      SELECT documents.*, cases.caseNumber
      FROM documents
      INNER JOIN cases ON documents.caseId = cases.id
      WHERE cases.clientId = ?
      ORDER BY documents.id DESC
    ''',
      [clientId],
    );
  }

  Future<List<Map<String, dynamic>>> getDocuments() async {
    final db = await instance.database;

    return await db.rawQuery('''
    SELECT documents.*, cases.caseNumber, cases.clientName, cases.clientId
    FROM documents
    LEFT JOIN cases ON documents.caseId = cases.id
    ORDER BY documents.id DESC
  ''');
  }

  Future<int> renameDocument(int id, String newName) async {
    final db = await instance.database;

    return await db.transaction((txn) async {
      final existingDocuments = await txn.query(
        'documents',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );

      if (existingDocuments.isEmpty) {
        return 0;
      }

      final caseId = existingDocuments.first['caseId'] as int?;

      if (caseId != null) {
        await _synchronizeJudicialTwin(txn, caseId);
      }

      final updated = await txn.update(
        'documents',
        {'name': newName.trim()},
        where: 'id = ?',
        whereArgs: [id],
      );

      if (updated != 1) {
        throw StateError('Document rename failed');
      }

      if (caseId != null) {
        await _synchronizeJudicialTwin(txn, caseId);
      }

      return updated;
    });
  }

  Future<int> deleteDocument(int id) async {
    final db = await instance.database;

    return await db.transaction((txn) async {
      final existingDocuments = await txn.query(
        'documents',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );

      if (existingDocuments.isEmpty) {
        return 0;
      }

      final caseId = existingDocuments.first['caseId'] as int?;

      if (caseId != null) {
        await _synchronizeJudicialTwin(txn, caseId);
      }

      final deleted = await txn.delete(
        'documents',
        where: 'id = ?',
        whereArgs: [id],
      );

      if (deleted != 1) {
        throw StateError('Document deletion failed');
      }

      if (caseId != null) {
        await _synchronizeJudicialTwin(txn, caseId);
      }

      return deleted;
    });
  }

  Future<List<Map<String, dynamic>>> getClientFinancialReports() async {
    final db = await instance.database;

    return await db.rawQuery('''
    SELECT
      clients.id AS clientId,
      clients.name AS clientName,
      COUNT(DISTINCT cases.id) AS caseCount,
      COUNT(fees.id) AS feeCount,
      ${FeeBalance.sqlTotals}
    FROM clients
    LEFT JOIN cases ON cases.clientId = clients.id
    LEFT JOIN fees ON fees.caseId = cases.id
    LEFT JOIN (
      SELECT feeId, SUM(amount) AS paidAmount
      FROM payments
      GROUP BY feeId
    ) AS paymentTotals ON paymentTotals.feeId = fees.id
    GROUP BY clients.id, clients.name
    ORDER BY totalOutstanding DESC, clients.name ASC
  ''');
  }

  Future<Map<String, dynamic>> getUnlinkedFinancialReport() async {
    final db = await instance.database;

    final result = await db.rawQuery('''
    SELECT
      COUNT(DISTINCT cases.id) AS caseCount,
      COUNT(fees.id) AS feeCount,
      ${FeeBalance.sqlTotals}
    FROM cases
    LEFT JOIN fees ON fees.caseId = cases.id
    LEFT JOIN (
      SELECT feeId, SUM(amount) AS paidAmount
      FROM payments
      GROUP BY feeId
    ) AS paymentTotals ON paymentTotals.feeId = fees.id
    WHERE cases.clientId IS NULL
  ''');

    return result.first;
  }

  Future<void> _createReconciliationTable(Database db) async {
    await db.execute('''
    CREATE TABLE IF NOT EXISTS judicial_reconciliations (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      twinId INTEGER NOT NULL,
      fieldName TEXT NOT NULL,
      previousValue TEXT,
      proposedValue TEXT,
      selectedSourceId INTEGER,
      decisionStatus TEXT NOT NULL DEFAULT 'Pending'
        CHECK (
          decisionStatus IN (
            'Pending',
            'Approved',
            'Rejected',
            'Deferred'
          )
        ),
      decisionReason TEXT,
      reviewedBy TEXT,
      createdAt TEXT NOT NULL,
      reviewedAt TEXT,
      appliedAt TEXT,
      FOREIGN KEY (twinId)
        REFERENCES judicial_twins(id)
        ON DELETE RESTRICT,
      FOREIGN KEY (selectedSourceId)
        REFERENCES judicial_data_sources(id)
        ON DELETE RESTRICT
    )
  ''');

    await db.execute('''
    CREATE INDEX IF NOT EXISTS
      idx_reconciliations_twin_status
    ON judicial_reconciliations(
      twinId,
      decisionStatus
    )
  ''');
  }
}
