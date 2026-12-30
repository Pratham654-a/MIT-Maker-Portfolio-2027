import 'package:sqflite/sqflite.dart';

import '../database_helper.dart';
import '../judicial_twin_service.dart';
import 'diary_duplicate_detector.dart';
import 'diary_models.dart';

typedef DiaryDatabaseProvider = Future<Database> Function();

class DiaryDuplicateImportException implements Exception {
  const DiaryDuplicateImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class DiaryImportService {
  DiaryImportService({DiaryDatabaseProvider? databaseProvider})
    : _databaseProvider =
          databaseProvider ?? (() => DatabaseHelper.instance.database);

  final DiaryDatabaseProvider _databaseProvider;
  final DiaryDuplicateDetector _duplicateDetector = DiaryDuplicateDetector();

  Future<DiaryImportResult> importApproved(
    List<ApprovedDiaryEntry> entries, {
    required bool approvalConfirmed,
  }) async {
    if (!approvalConfirmed) {
      throw StateError('Explicit approval is required before importing.');
    }
    if (entries.isEmpty) throw ArgumentError('Select at least one entry.');

    for (final entry in entries) {
      _validateEntry(entry);
    }

    final db = await _databaseProvider();
    return db.transaction((txn) async {
      final caseIds = <int>[];
      final clientIds = <int>[];
      final taskIds = <int>[];
      final diaryEntryIds = <int>[];
      final now = DateTime.now().toUtc().toIso8601String();

      for (final entry in entries) {
        final receipts = await txn.query(
          'diary_entries',
          columns: ['id'],
          where: 'sourceFingerprint IN (?, ?) AND entryIndex = ?',
          whereArgs: [
            entry.sourceFingerprint,
            entry.legacyFingerprint ?? entry.sourceFingerprint,
            entry.entryIndex,
          ],
          limit: 1,
        );
        if (receipts.isNotEmpty) {
          throw const DiaryDuplicateImportException(
            'This diary entry was already imported.',
          );
        }

        final draft = entry.draft;
        var caseId = entry.existingCaseId;
        var caseWasCreated = false;

        if (caseId != null) {
          final existingCase = await txn.query(
            'cases',
            where: 'id = ?',
            whereArgs: [caseId],
            limit: 1,
          );
          if (existingCase.isNotEmpty && entry.reviewedCase != null) {
            final prior = entry.reviewedCase!;
            final current = _caseRecord(existingCase.single);
            if (prior.id != current.id ||
                prior.caseNumber != current.caseNumber ||
                prior.courtName != current.courtName ||
                prior.clientName != current.clientName ||
                prior.clientId != current.clientId ||
                prior.caseType != current.caseType ||
                prior.caseYear != current.caseYear ||
                prior.cnrNumber != current.cnrNumber) {
              throw const DiaryDuplicateImportException(
                'Case details changed. Reopen diary migration and review the case again.',
              );
            }
          }
          if (existingCase.isNotEmpty &&
              draft.cnrNumber.trim().isNotEmpty &&
              (existingCase.single['cnrNumber']?.toString().trim().isNotEmpty ??
                  false) &&
              existingCase.single['cnrNumber']
                      .toString()
                      .trim()
                      .toUpperCase() !=
                  draft.cnrNumber.trim().toUpperCase()) {
            throw const DiaryDuplicateImportException(
              'The selected case has a different CNR. Check the target case.',
            );
          }
          if (existingCase.isEmpty) {
            throw StateError('The selected existing case no longer exists.');
          }
        } else {
          final clientId = await _resolveClient(txn, entry, clientIds);
          final client = (await txn.query(
            'clients',
            where: 'id = ?',
            whereArgs: [clientId],
            limit: 1,
          )).single;
          final matchingCases = await txn.query('cases');
          final duplicates = _duplicateDetector.findMatches(
            draft,
            matchingCases.map(_caseRecord),
          );
          if (duplicates.any(
            (m) =>
                m.kind == DuplicateKind.exact &&
                draft.cnrNumber.trim().isNotEmpty &&
                m.record.cnrNumber?.toUpperCase() ==
                    draft.cnrNumber.trim().toUpperCase(),
          )) {
            throw const DiaryDuplicateImportException(
              'This CNR is already in use. Review the existing case.',
            );
          }
          if (duplicates.isNotEmpty &&
              (!entry.confirmNewCaseDespiteDuplicate ||
                  (entry.reviewedDuplicateIds != null &&
                      duplicates.any(
                        (m) =>
                            !entry.reviewedDuplicateIds!.contains(m.record.id),
                      )))) {
            throw DiaryDuplicateImportException(
              'A possible duplicate case exists. Select that case or resolve '
              'the duplicate before creating a new record.',
            );
          }

          final caseData = <String, Object?>{
            'caseNumber': draft.caseNumber.trim(),
            'clientName': client['name'],
            'courtName': draft.courtName.trim(),
            'hearingDate': _formatCaseDate(draft.hearingDate),
            'status': 'Pending',
            'clientId': clientId,
            'caseType': _nullable(draft.caseType),
            'caseYear': draft.caseYear,
            'cnrNumber': _nullable(draft.cnrNumber.toUpperCase()),
          };
          caseId = await txn.insert('cases', caseData);
          caseWasCreated = true;
        }

        if (!caseWasCreated) {
          await JudicialTwinService.instance.initializeTwinInTransaction(
            txn,
            caseId,
          );
        }

        int? taskId;
        if (draft.taskTitle.trim().isNotEmpty) {
          taskId = await txn.insert('tasks', {
            'caseId': caseId,
            'title': draft.taskTitle.trim(),
            'description': _nullable(draft.notes),
            'dueDate': _isoDate(draft.taskDeadline),
            'priority': 'Medium',
            'status': 'Pending',
            'createdAt': now,
            'completedAt': null,
          });
          taskIds.add(taskId);
        }

        final diaryEntryId = await txn.insert('diary_entries', {
          'caseId': caseId,
          'hearingDate': _isoDate(draft.hearingDate),
          'notes': _nullable(draft.reviewedNotes),
          'taskId': taskId,
          'sourceFingerprint': entry.sourceFingerprint,
          'entryIndex': entry.entryIndex,
          'createdAt': now,
        });
        diaryEntryIds.add(diaryEntryId);
        caseIds.add(caseId);

        if (caseWasCreated) {
          await JudicialTwinService.instance.initializeTwinInTransaction(
            txn,
            caseId,
          );
        } else {
          await JudicialTwinService.instance.refreshTwinStateInTransaction(
            txn,
            caseId,
          );
        }
        await JudicialTwinService.instance.captureLocalProvenanceInTransaction(
          txn,
          caseId,
        );
      }

      return DiaryImportResult(
        caseIds: List.unmodifiable(caseIds),
        createdClientIds: List.unmodifiable(clientIds),
        createdTaskIds: List.unmodifiable(taskIds),
        diaryEntryIds: List.unmodifiable(diaryEntryIds),
      );
    });
  }

  Future<int> _resolveClient(
    DatabaseExecutor txn,
    ApprovedDiaryEntry entry,
    List<int> createdClientIds,
  ) async {
    if (entry.existingClientId != null && entry.createClient) {
      throw ArgumentError('Choose an existing client or create a new one.');
    }
    if (entry.existingClientId != null) {
      final clients = await txn.query(
        'clients',
        where: 'id = ?',
        whereArgs: [entry.existingClientId],
        limit: 1,
      );
      if (clients.isEmpty) {
        throw StateError('The selected existing client no longer exists.');
      }
      return entry.existingClientId!;
    }
    if (!entry.createClient || entry.draft.clientName.trim().isEmpty) {
      throw ArgumentError(
        'Choose an existing client or explicitly create one from the reviewed name.',
      );
    }
    final id = await txn.insert('clients', {
      'name': entry.draft.clientName.trim(),
      'phone': null,
      'email': null,
      'address': null,
      'notes': null,
    });
    createdClientIds.add(id);
    return id;
  }

  void _validateEntry(ApprovedDiaryEntry entry) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(entry.sourceFingerprint)) {
      throw ArgumentError('Invalid diary import fingerprint.');
    }
    if (entry.entryIndex < 0) {
      throw ArgumentError.value(entry.entryIndex, 'entryIndex');
    }
    final draft = entry.draft;
    if (draft.taskDeadline != null && draft.taskTitle.trim().isEmpty) {
      throw ArgumentError('A deadline requires a task title.');
    }
    if (entry.existingCaseId == null &&
        (draft.caseNumber.trim().isEmpty || draft.courtName.trim().isEmpty)) {
      throw ArgumentError(
        'A new case needs a reviewed case number and court name.',
      );
    }
    if (draft.caseYear != null &&
        (draft.caseYear! < 1000 || draft.caseYear! > 9999)) {
      throw ArgumentError.value(draft.caseYear, 'caseYear');
    }
    if (draft.caseYearText.trim().isNotEmpty && draft.caseYear == null) {
      throw ArgumentError('The case year must be a four-digit year.');
    }
    final cnr = draft.cnrNumber.trim();
    if (cnr.isNotEmpty &&
        !RegExp(r'^[A-Z0-9]{16}$').hasMatch(cnr.toUpperCase())) {
      throw ArgumentError('CNR numbers must contain 16 letters or digits.');
    }
  }

  DiaryCaseRecord _caseRecord(Map<String, Object?> row) => DiaryCaseRecord(
    id: row['id'] as int,
    caseNumber: row['caseNumber']?.toString() ?? '',
    clientName: row['clientName']?.toString() ?? '',
    courtName: row['courtName']?.toString() ?? '',
    caseType: row['caseType']?.toString(),
    caseYear: row['caseYear'] as int?,
    cnrNumber: row['cnrNumber']?.toString(),
    hearingDate: row['hearingDate']?.toString(),
    clientId: row['clientId'] as int?,
  );

  String? _nullable(String value) => value.trim().isEmpty ? null : value.trim();

  String? _isoDate(DateTime? date) => date == null
      ? null
      : '${date.year.toString().padLeft(4, '0')}-'
            '${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}';

  String? _formatCaseDate(DateTime? date) => date == null
      ? null
      : '${date.day.toString().padLeft(2, '0')}/'
            '${date.month.toString().padLeft(2, '0')}/${date.year}';
}
