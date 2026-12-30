import 'package:vakildesk/master_c/data/workspace_snapshot.dart';
import 'package:vakildesk/settings_service.dart';

/// Shared synthetic fixture for Master C widget tests. Every value is
/// fictional and mirrors the evaluation demo matters.
WorkspaceSnapshot buildSampleSnapshot({DateTime? now}) {
  final asOf = now ?? DateTime(2026, 12, 24, 10);
  final case1 = <String, dynamic>{
    'id': 1,
    'caseNumber': '104/2026',
    'clientId': 1,
    'clientName': 'Aarav Test',
    'courtName': 'Dhule District Court (Test)',
    'status': 'Pending',
    'hearingDate': '28/12/2026',
    'archivedAt': null,
  };
  final case2 = <String, dynamic>{
    'id': 2,
    'caseNumber': '205/2026',
    'clientId': 2,
    'clientName': 'Meera Demo',
    'courtName': 'Synthetic Civil Court',
    'status': 'Active',
    'hearingDate': '28/12/2026',
    'archivedAt': null,
  };
  final case3 = <String, dynamic>{
    'id': 3,
    'caseNumber': '301/2025',
    'clientId': 2,
    'clientName': 'Meera Demo',
    'courtName': 'Synthetic Civil Court',
    'status': 'Disposed',
    'hearingDate': '20/12/2026',
    'archivedAt': null,
  };
  final case4 = <String, dynamic>{
    'id': 4,
    'caseNumber': '401/2024',
    'clientId': 2,
    'clientName': 'Meera Demo',
    'courtName': 'Archived Court',
    'status': 'Pending',
    'hearingDate': '15/01/2026',
    'archivedAt': '01/02/2026',
  };
  final case5 = <String, dynamic>{
    'id': 5,
    'caseNumber': '501/2026',
    'clientId': 2,
    'clientName': 'Meera Demo',
    'courtName': 'No Hearing Court',
    'status': 'Pending',
    'hearingDate': null,
    'archivedAt': null,
  };
  final client1 = <String, dynamic>{
    'id': 1,
    'name': 'Aarav Test',
    'phone': '0000000001',
    'email': 'aarav@example.com',
    'address': 'Test Colony, Dhule',
    'notes': 'Synthetic evaluation client',
  };
  final client2 = <String, dynamic>{
    'id': 2,
    'name': 'Meera Demo',
    'phone': '0000000002',
    'email': 'meera@example.com',
    'address': 'Evaluation Street, Dhule',
    'notes': 'Secondary synthetic client',
  };
  final contracts = <String, dynamic>{
    'id': 1,
    'caseId': 1,
    'caseNumber': '104/2026',
    'description': 'Consultation fee',
    'amount': 100000,
    'paidAmount': 40000,
    'createdAt': '2026-12-01T09:00:00.000',
  };
  final draftingFee = <String, dynamic>{
    'id': 2,
    'caseId': 2,
    'caseNumber': '205/2026',
    'description': 'Drafting fee',
    'amount': 50000,
    'paidAmount': 50000,
    'createdAt': '2026-12-02T09:00:00.000',
  };
  final tasks = <Map<String, dynamic>>[
    {
      'id': 1,
      'caseId': 1,
      'caseNumber': '104/2026',
      'title': 'Prepare draft',
      'description': 'Synthetic task',
      'dueDate': '22/12/2026',
      'priority': 'High',
      'status': 'Pending',
      'createdAt': '2026-12-01T10:00:00.000',
    },
    {
      'id': 2,
      'caseId': 1,
      'caseNumber': '104/2026',
      'title': 'File affidavit',
      'description': 'Synthetic task',
      'dueDate': '30/12/2026',
      'priority': 'Medium',
      'status': 'Pending',
      'createdAt': '2026-12-02T10:00:00.000',
    },
    {
      'id': 3,
      'caseId': 2,
      'caseNumber': '205/2026',
      'title': 'Collect documents',
      'description': 'Synthetic task',
      'dueDate': '23/12/2026',
      'priority': 'Low',
      'status': 'Completed',
      'createdAt': '2026-12-03T10:00:00.000',
    },
  ];
  final documents = <Map<String, dynamic>>[
    {
      'id': 1,
      'caseId': 1,
      'caseNumber': '104/2026',
      'name': 'Plaint.pdf',
      'filePath': '/vault/plaint.pdf',
      'category': 'Pleading',
      'addedAt': '2026-12-20T09:00:00.000',
    },
  ];
  final hearings = <HearingItem>[
    HearingItem(
      caseId: 1,
      caseNumber: '104/2026',
      clientName: 'Aarav Test',
      courtName: 'Dhule District Court (Test)',
      date: DateTime(2026, 12, 28),
      rawDate: '28/12/2026',
      isDiaryEntry: false,
      status: 'Pending',
    ),
    HearingItem(
      caseId: 2,
      caseNumber: '205/2026',
      clientName: 'Meera Demo',
      courtName: 'Synthetic Civil Court',
      date: DateTime(2026, 12, 28),
      rawDate: '28/12/2026',
      isDiaryEntry: false,
      status: 'Active',
    ),
    HearingItem(
      caseId: null,
      caseNumber: 'Diary entry 7',
      clientName: '',
      courtName: '',
      date: DateTime(2026, 12, 24),
      rawDate: '24/12/2026',
      isDiaryEntry: true,
      status: 'Pending',
    ),
    HearingItem(
      caseId: 1,
      caseNumber: '104/2026',
      clientName: 'Aarav Test',
      courtName: 'Dhule District Court (Test)',
      date: DateTime(2026, 12, 29),
      rawDate: '29/12/2026',
      isDiaryEntry: true,
      status: 'Pending',
    ),
  ];
  return WorkspaceSnapshot(
    asOf: asOf,
    cases: [case1, case2, case3, case4, case5],
    clients: [client1, client2],
    tasks: tasks,
    fees: [contracts, draftingFee],
    payments: [
      {
        'id': 1,
        'feeId': 1,
        'amount': 40000,
        'paymentDate': '2026-12-05',
        'paymentMethod': 'UPI',
      },
      {
        'id': 2,
        'feeId': 2,
        'amount': 50000,
        'paymentDate': '2026-11-20',
        'paymentMethod': 'Bank Transfer',
      },
    ],
    documents: documents,
    twins: [
      {
        'id': 1,
        'caseId': 1,
        'externalCaseId': 'EXT-1',
        'syncStatus': 'PendingSync',
        'lastSyncedAt': '2026-12-23T10:00:00.000',
      },
    ],
    reconciliations: [
      {
        'id': 1,
        'twinId': 1,
        'fieldName': 'nextHearingDate',
        'decisionStatus': 'Pending',
        'createdAt': '2026-12-23T10:05:00.000',
      },
    ],
    hearings: hearings,
  );
}

AppSettings sampleProfile() => const AppSettings(
  advocateName: 'Adv. Aarav Test',
  practiceLocation: 'Dhule, Maharashtra',
);

WorkspaceSnapshot emptyReadySnapshot({DateTime? now}) => WorkspaceSnapshot.empty(
  now: now ?? DateTime(2026, 12, 24, 10),
  databaseReady: true,
);
