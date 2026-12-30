import 'package:sqflite/sqflite.dart';

import '../../app_config.dart';
import '../../database_helper.dart';
import '../../fee_balance.dart';
import '../../hearing_preparation_service.dart';

DateTime dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime? parseWorkspaceDate(Object? value) {
  if (value == null) return null;
  if (value is DateTime) return dateOnly(value.toLocal());
  final text = value.toString().trim();
  if (text.isEmpty) return null;
  final parsed = HearingPreparationService.instance.parseDate(text);
  if (parsed != null) return dateOnly(parsed);
  final iso = DateTime.tryParse(text);
  return iso == null ? null : dateOnly(iso.toLocal());
}

DateTime? parseWorkspaceMoment(Object? value) {
  if (value == null) return null;
  if (value is DateTime) return value.toLocal();
  final text = value.toString().trim();
  if (text.isEmpty) return null;
  final date = HearingPreparationService.instance.parseDate(text);
  if (date != null) return date;
  return DateTime.tryParse(text)?.toLocal();
}

const _monthsShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _monthsLong = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const _weekdaysLong = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String formatShortDate(DateTime date) =>
    '${date.day} ${_monthsShort[date.month - 1]} ${date.year}';

String formatLongDate(DateTime date) =>
    '${_weekdaysLong[date.weekday - 1]}, ${date.day} ${_monthsLong[date.month - 1]} ${date.year}';

String formatMonthLabel(DateTime date) =>
    '${_monthsShort[date.month - 1]} ${date.year % 100}'.padLeft(0);

String formatIndianCurrency(int paise) {
  final parts = FeeBalance.decimal(paise.abs()).split('.');
  final whole = parts.first;
  final groups = <String>[];
  var end = whole.length;
  while (end > 0) {
    final start = (end - (groups.isEmpty ? 3 : 2)).clamp(0, end);
    groups.add(whole.substring(start, end));
    end = start;
  }
  return "₹${paise < 0 ? '-' : ''}${groups.reversed.join(',')}.${parts.last}";
}

String greetingForHour(int hour) {
  if (hour < 12) return 'Good morning';
  if (hour < 17) return 'Good afternoon';
  return 'Good evening';
}

class HearingItem {
  const HearingItem({
    required this.caseId,
    required this.caseNumber,
    required this.clientName,
    required this.courtName,
    required this.date,
    required this.rawDate,
    required this.isDiaryEntry,
    required this.status,
  });

  final int? caseId;
  final String caseNumber;
  final String clientName;
  final String courtName;
  final DateTime? date;
  final String rawDate;
  final bool isDiaryEntry;
  final String status;

  String get displayTitle =>
      isDiaryEntry ? 'Diary entry · $caseNumber' : caseNumber;
}

class HearingConflict {
  const HearingConflict(this.date, this.items);
  final DateTime date;
  final List<HearingItem> items;
}

class ActivityItem {
  const ActivityItem({
    required this.date,
    required this.title,
    required this.subtitle,
    required this.kind,
  });
  final DateTime? date;
  final String title;
  final String subtitle;
  final String kind;
}

class WorkspaceSnapshot {
  WorkspaceSnapshot({
    required this.asOf,
    this.databaseReady = true,
    this.partialError = false,
    required this.cases,
    required this.clients,
    required this.tasks,
    required this.fees,
    required this.payments,
    required this.documents,
    required this.twins,
    required this.reconciliations,
    required this.hearings,
  });

  factory WorkspaceSnapshot.empty({
    DateTime? now,
    bool databaseReady = false,
  }) => WorkspaceSnapshot(
    asOf: now ?? DateTime.now(),
    databaseReady: databaseReady,
    cases: const [],
    clients: const [],
    tasks: const [],
    fees: const [],
    payments: const [],
    documents: const [],
    twins: const [],
    reconciliations: const [],
    hearings: const [],
  );

  final DateTime asOf;
  final bool databaseReady;
  final bool partialError;
  final List<Map<String, dynamic>> cases;
  final List<Map<String, dynamic>> clients;
  final List<Map<String, dynamic>> tasks;
  final List<Map<String, dynamic>> fees;
  final List<Map<String, dynamic>> payments;
  final List<Map<String, dynamic>> documents;
  final List<Map<String, dynamic>> twins;
  final List<Map<String, dynamic>> reconciliations;
  final List<HearingItem> hearings;

  DateTime get today => dateOnly(asOf);

  bool _isArchived(Map<String, dynamic> row) =>
      row['archivedAt'] != null &&
      row['archivedAt'].toString().trim().isNotEmpty;

  bool _isDisposed(Map<String, dynamic> row) =>
      (row['status']?.toString() ?? '').trim().toLowerCase() == 'disposed';

  List<Map<String, dynamic>> get activeCases => cases
      .where((row) => !_isArchived(row) && !_isDisposed(row))
      .toList(growable: false);

  int get activeCaseCount => activeCases.length;

  List<Map<String, dynamic>> get archivedCases =>
      cases.where(_isArchived).toList(growable: false);

  List<HearingItem> get todayHearings {
    final day = today;
    return hearings
        .where((item) => item.date != null && item.date == day)
        .toList(growable: false);
  }

  List<HearingItem> get upcomingHearings {
    final day = today;
    final rows = hearings
        .where((item) => item.date != null && !item.date!.isBefore(day))
        .toList();
    rows.sort((a, b) => a.date!.compareTo(b.date!));
    return rows;
  }

  List<HearingItem> get tomorrowHearings {
    final tomorrow = today.add(const Duration(days: 1));
    return hearings
        .where((item) => item.date == tomorrow)
        .toList(growable: false);
  }

  List<Map<String, dynamic>> get pendingTaskRows => tasks
      .where((task) => (task['status']?.toString() ?? 'Pending') != 'Completed')
      .toList(growable: false);

  int get pendingTaskCount => pendingTaskRows.length;

  List<Map<String, dynamic>> get overdueTaskRows {
    final day = today;
    return pendingTaskRows
        .where((task) {
          final due = parseWorkspaceDate(task['dueDate']);
          return due != null && due.isBefore(day);
        })
        .toList(growable: false);
  }

  int get overdueTaskCount => overdueTaskRows.length;

  FeeBalance get balance {
    var billed = 0, received = 0, outstanding = 0, overpayments = 0;
    for (final fee in fees) {
      final amount = fee['amount'] is int ? fee['amount'] as int : 0;
      final paid = fee['paidAmount'] is int ? fee['paidAmount'] as int : 0;
      final item = FeeBalance.forFee(amount, paid);
      billed += item.billed;
      received += item.received;
      outstanding += item.outstanding;
      overpayments += item.overpayments;
    }
    return FeeBalance(billed, received, outstanding, overpayments);
  }

  double get collectionRate {
    final b = balance;
    if (b.billed == 0) return 0;
    return b.received / b.billed;
  }

  List<Map<String, dynamic>> get unpaidFees => fees
      .where((fee) {
        final amount = fee['amount'] is int ? fee['amount'] as int : 0;
        final paid = fee['paidAmount'] is int ? fee['paidAmount'] as int : 0;
        return amount > paid;
      })
      .toList(growable: false);

  List<Map<String, dynamic>> get recentCases {
    final rows = [...cases]
      ..sort(
        (a, b) => ((b['id'] as int?) ?? 0).compareTo((a['id'] as int?) ?? 0),
      );
    return rows.take(5).toList(growable: false);
  }

  Map<String, int> get statusCounts {
    final counts = <String, int>{};
    for (final row in cases) {
      if (_isArchived(row)) continue;
      final status = (row['status']?.toString().trim().isNotEmpty ?? false)
          ? row['status'].toString().trim()
          : 'Unspecified';
      counts.update(status, (value) => value + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  Map<String, int> get courtWorkload {
    final counts = <String, int>{};
    for (final row in activeCases) {
      final court = (row['courtName']?.toString().trim().isNotEmpty ?? false)
          ? row['courtName'].toString().trim()
          : 'Unspecified court';
      counts.update(court, (value) => value + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  /// Confirmed local hearings that fall on the same date. Time-of-day is not
  /// recorded by the local schema, so this is flagged as a potential clash.
  List<HearingConflict> get potentialConflicts {
    final grouped = <DateTime, List<HearingItem>>{};
    final day = today;
    for (final item in hearings) {
      if (item.date == null || item.date!.isBefore(day)) continue;
      if (item.isDiaryEntry) continue;
      grouped.putIfAbsent(item.date!, () => []).add(item);
    }
    final conflicts = <HearingConflict>[];
    for (final entry in grouped.entries) {
      final uniqueCases = <String>{};
      final items = <HearingItem>[];
      for (final item in entry.value) {
        final key = '${item.caseId ?? item.caseNumber}';
        if (uniqueCases.add(key)) items.add(item);
      }
      if (items.length > 1) conflicts.add(HearingConflict(entry.key, items));
    }
    conflicts.sort((a, b) => a.date.compareTo(b.date));
    return conflicts;
  }

  List<DateTime> lastSixMonths() {
    final base = DateTime(today.year, today.month);
    return [for (var i = 5; i >= 0; i--) DateTime(base.year, base.month - i)];
  }

  /// Monthly count of scheduled hearing dates in active case/diary records.
  List<int> get monthlyHearingCounts {
    final months = lastSixMonths();
    final counts = List<int>.filled(months.length, 0);
    for (final item in hearings) {
      final date = item.date;
      if (date == null) continue;
      for (var i = 0; i < months.length; i++) {
        if (date.year == months[i].year && date.month == months[i].month) {
          counts[i]++;
          break;
        }
      }
    }
    return counts;
  }

  List<int> get monthlyPaymentPaise {
    final months = lastSixMonths();
    final totals = List<int>.filled(months.length, 0);
    for (final payment in payments) {
      final date = parseWorkspaceMoment(payment['paymentDate']);
      if (date == null) continue;
      final amount = payment['amount'] is int ? payment['amount'] as int : 0;
      for (var i = 0; i < months.length; i++) {
        if (date.year == months[i].year && date.month == months[i].month) {
          totals[i] += amount;
          break;
        }
      }
    }
    return totals;
  }

  List<Map<String, dynamic>> get pendingReconciliations => reconciliations
      .where(
        (row) => (row['decisionStatus']?.toString() ?? 'Pending') == 'Pending',
      )
      .toList(growable: false);

  int get pendingReviewCount => pendingReconciliations.length;

  Map<int, Map<String, dynamic>> get _twinByCaseId => {
    for (final twin in twins)
      if (twin['caseId'] is int) twin['caseId'] as int: twin,
  };

  List<Map<String, dynamic>> get linkedTwins => twins
      .where(
        (twin) =>
            twin['externalCaseId'] != null &&
            twin['externalCaseId'].toString().trim().isNotEmpty,
      )
      .toList(growable: false);

  List<Map<String, dynamic>> get staleLinkedTwins {
    final threshold = asOf.subtract(const Duration(days: 7));
    return linkedTwins
        .where((twin) {
          final last = parseWorkspaceMoment(twin['lastSyncedAt']);
          return last == null || last.isBefore(threshold);
        })
        .toList(growable: false);
  }

  /// Cases with a twin that needs attention (pending review, conflict or error).
  List<Map<String, dynamic>> get casesAwaitingReview {
    final twinMap = _twinByCaseId;
    final pendingTwinIds = pendingReconciliations
        .map((row) => row['twinId'])
        .whereType<int>()
        .toSet();
    final result = <Map<String, dynamic>>[];
    for (final row in cases) {
      final caseId = row['id'];
      if (caseId is! int) continue;
      final twin = twinMap[caseId];
      if (twin == null) continue;
      final twinId = twin['id'];
      final status = twin['syncStatus']?.toString() ?? '';
      if ((twinId is int && pendingTwinIds.contains(twinId)) ||
          status == 'PendingSync' ||
          status == 'Conflict' ||
          status == 'Error') {
        result.add(row);
      }
    }
    return result;
  }

  List<ActivityItem> get recentActivity {
    final items = <ActivityItem>[];
    for (final doc in documents.take(20)) {
      items.add(
        ActivityItem(
          date: parseWorkspaceMoment(doc['addedAt']),
          title: 'Document added: ${doc['name'] ?? 'Document'}',
          subtitle: doc['caseNumber'] == null
              ? 'Unlinked vault document'
              : 'Case ${doc['caseNumber']}',
          kind: 'document',
        ),
      );
    }
    for (final task in tasks.take(20)) {
      items.add(
        ActivityItem(
          date: parseWorkspaceMoment(task['createdAt']),
          title: 'Task: ${task['title'] ?? 'Task'}',
          subtitle:
              '${task['status'] ?? 'Pending'}${task['caseNumber'] == null ? '' : ' · Case ${task['caseNumber']}'}',
          kind: 'task',
        ),
      );
    }
    for (final payment in payments.take(20)) {
      final amount = payment['amount'] is int ? payment['amount'] as int : 0;
      items.add(
        ActivityItem(
          date: parseWorkspaceMoment(payment['paymentDate']),
          title: 'Payment received ${formatIndianCurrency(amount)}',
          subtitle: payment['paymentMethod']?.toString() ?? 'Payment',
          kind: 'payment',
        ),
      );
    }
    items.sort((a, b) {
      final ad = a.date, bd = b.date;
      if (ad == null && bd == null) return 0;
      if (ad == null) return 1;
      if (bd == null) return -1;
      return bd.compareTo(ad);
    });
    return items.take(8).toList(growable: false);
  }

  /// Client-level balances keyed by client id.
  Map<int, FeeBalance> get clientBalances {
    final feeByCase = <int, List<Map<String, dynamic>>>{};
    for (final fee in fees) {
      final caseId = fee['caseId'];
      if (caseId is int) feeByCase.putIfAbsent(caseId, () => []).add(fee);
    }
    final balances = <int, FeeBalance>{};
    for (final row in cases) {
      final clientId = row['clientId'];
      final caseId = row['id'];
      if (clientId is! int || caseId is! int) continue;
      final caseFees = feeByCase[caseId] ?? const [];
      final current = balances[clientId] ?? const FeeBalance(0, 0, 0, 0);
      final add = FeeBalance.fromFees(caseFees);
      balances[clientId] = FeeBalance(
        current.billed + add.billed,
        current.received + add.received,
        current.outstanding + add.outstanding,
        current.overpayments + add.overpayments,
      );
    }
    return balances;
  }
}

class WorkspaceDataService {
  const WorkspaceDataService({this.databaseProvider});

  final Future<Database> Function()? databaseProvider;

  Future<Database> _database() =>
      databaseProvider?.call() ?? DatabaseHelper.instance.database;

  Future<List<Map<String, dynamic>>> _query(
    Database db,
    String table, {
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
  }) async {
    try {
      return await db.query(
        table,
        where: where,
        whereArgs: whereArgs,
        orderBy: orderBy,
      );
    } catch (_) {
      return const [];
    }
  }

  Future<WorkspaceSnapshot> load({DateTime? now}) async {
    final effectiveNow = (now ?? DateTime.now()).toLocal();
    if (databaseProvider == null && !AppConfig.initialized) {
      return WorkspaceSnapshot.empty(now: effectiveNow);
    }
    try {
      final db = await _database();
      final cases = await _query(db, 'cases', orderBy: 'id DESC');
      final clients = await _query(db, 'clients', orderBy: 'id DESC');
      final tasks = await _query(db, 'tasks', orderBy: 'id DESC');
      final rawFees = await _query(db, 'fees', orderBy: 'id DESC');
      final payments = await _query(db, 'payments', orderBy: 'id DESC');
      final documents = await _query(db, 'documents', orderBy: 'id DESC');
      final twins = await _query(db, 'judicial_twins');
      final reconciliations = await _query(db, 'judicial_reconciliations');
      final diary = await _query(
        db,
        'diary_entries',
        where: 'hearingDate IS NOT NULL',
      );

      final paidByFee = <int, int>{};
      for (final payment in payments) {
        final feeId = payment['feeId'];
        final amount = payment['amount'];
        if (feeId is int && amount is int) {
          paidByFee.update(
            feeId,
            (value) => value + amount,
            ifAbsent: () => amount,
          );
        }
      }
      final fees = [
        for (final fee in rawFees)
          if (fee['amount'] is int)
            {...fee, 'paidAmount': paidByFee[fee['id']] ?? 0},
      ];

      final caseById = <int, Map<String, dynamic>>{
        for (final row in cases)
          if (row['id'] is int) row['id'] as int: row,
      };

      bool includeCase(Map<String, dynamic> row) {
        final archived =
            row['archivedAt'] != null &&
            row['archivedAt'].toString().trim().isNotEmpty;
        final disposed =
            (row['status']?.toString() ?? '').trim().toLowerCase() ==
            'disposed';
        return !archived && !disposed;
      }

      final hearings = <HearingItem>[];
      final seen = <String>{};
      for (final row in cases) {
        if (!includeCase(row)) continue;
        final date = parseWorkspaceDate(row['hearingDate']);
        if (date == null) continue;
        final caseId = row['id'] is int ? row['id'] as int : null;
        final item = HearingItem(
          caseId: caseId,
          caseNumber: row['caseNumber']?.toString() ?? 'Unnumbered case',
          clientName: row['clientName']?.toString() ?? '',
          courtName: row['courtName']?.toString() ?? '',
          date: date,
          rawDate: row['hearingDate'].toString(),
          isDiaryEntry: false,
          status: row['status']?.toString() ?? 'Pending',
        );
        hearings.add(item);
        seen.add('${caseId ?? item.caseNumber}|${date.toIso8601String()}');
      }
      for (final entry in diary) {
        final date = parseWorkspaceDate(entry['hearingDate']);
        if (date == null) continue;
        final caseId = entry['caseId'] is int ? entry['caseId'] as int : null;
        final key = '${caseId ?? 'd${entry['id']}'}|${date.toIso8601String()}';
        if (caseId != null && seen.contains(key)) continue;
        final linkedCase = caseId == null ? null : caseById[caseId];
        if (linkedCase != null && !includeCase(linkedCase)) continue;
        final item = HearingItem(
          caseId: caseId,
          caseNumber:
              linkedCase?['caseNumber']?.toString() ??
              'Diary entry ${entry['id']}',
          clientName: linkedCase?['clientName']?.toString() ?? '',
          courtName: linkedCase?['courtName']?.toString() ?? '',
          date: date,
          rawDate: entry['hearingDate'].toString(),
          isDiaryEntry: true,
          status: linkedCase?['status']?.toString() ?? 'Pending',
        );
        hearings.add(item);
        if (caseId != null) seen.add(key);
      }
      hearings.sort((a, b) {
        final ad = a.date, bd = b.date;
        if (ad == null && bd == null) return 0;
        if (ad == null) return 1;
        if (bd == null) return -1;
        return ad.compareTo(bd);
      });

      return WorkspaceSnapshot(
        asOf: effectiveNow,
        cases: cases,
        clients: clients,
        tasks: tasks,
        fees: fees,
        payments: payments,
        documents: documents,
        twins: twins,
        reconciliations: reconciliations,
        hearings: hearings,
      );
    } catch (_) {
      return WorkspaceSnapshot.empty(now: effectiveNow);
    }
  }
}

class Client360Data {
  const Client360Data({
    required this.client,
    required this.cases,
    required this.fees,
    required this.documents,
    required this.tasks,
    required this.upcomingHearings,
    required this.paymentsByFee,
  });

  final Map<String, dynamic> client;
  final List<Map<String, dynamic>> cases;
  final List<Map<String, dynamic>> fees;
  final List<Map<String, dynamic>> documents;
  final List<Map<String, dynamic>> tasks;
  final List<HearingItem> upcomingHearings;
  final Map<int, List<Map<String, dynamic>>> paymentsByFee;

  FeeBalance get balance => FeeBalance.fromFees(fees);

  List<Map<String, dynamic>> get pendingTasks => tasks
      .where((task) => (task['status']?.toString() ?? 'Pending') != 'Completed')
      .toList(growable: false);
}

class CaseDetailData {
  const CaseDetailData({
    required this.caseRow,
    required this.fees,
    required this.documents,
    required this.tasks,
    required this.notes,
    required this.diary,
    required this.twin,
    required this.reconciliations,
    required this.hearings,
  });

  final Map<String, dynamic> caseRow;
  final List<Map<String, dynamic>> fees;
  final List<Map<String, dynamic>> documents;
  final List<Map<String, dynamic>> tasks;
  final List<Map<String, dynamic>> notes;
  final List<Map<String, dynamic>> diary;
  final Map<String, dynamic>? twin;
  final List<Map<String, dynamic>> reconciliations;
  final List<HearingItem> hearings;

  FeeBalance get balance => FeeBalance.fromFees(fees);
  int get pendingTaskCount => tasks
      .where((task) => (task['status']?.toString() ?? 'Pending') != 'Completed')
      .length;
}

class MasterCDataService {
  const MasterCDataService({this.databaseProvider});
  final Future<Database> Function()? databaseProvider;

  Future<Database> _database() =>
      databaseProvider?.call() ?? DatabaseHelper.instance.database;

  Future<Client360Data?> loadClient360(int clientId) async {
    if (databaseProvider == null && !AppConfig.initialized) return null;
    try {
      final db = await _database();
      final clientRows = await db.query(
        'clients',
        where: 'id = ?',
        whereArgs: [clientId],
        limit: 1,
      );
      if (clientRows.isEmpty) return null;
      final cases = await db.query(
        'cases',
        where: 'clientId = ?',
        whereArgs: [clientId],
        orderBy: 'id DESC',
      );
      // Keep the number of reads independent of the client's matter count.
      Future<List<Map<String, dynamic>>> linked(String table) => db.rawQuery(
        'SELECT t.* FROM $table t JOIN cases c ON c.id=t.caseId WHERE c.clientId=? ORDER BY c.id DESC,t.id DESC',
        [clientId],
      );
      final documents = await linked('documents');
      final tasks = await linked('tasks');
      final paymentsByFee = <int, List<Map<String, dynamic>>>{};
      final payments = await db.rawQuery(
        'SELECT p.* FROM payments p JOIN fees f ON f.id=p.feeId JOIN cases c ON c.id=f.caseId WHERE c.clientId=? ORDER BY p.paymentDate DESC,p.id DESC',
        [clientId],
      );
      for (final payment in payments) {
        (paymentsByFee[payment['feeId'] as int] ??= []).add(payment);
      }
      final fees = <Map<String, dynamic>>[];
      for (final fee in await linked('fees')) {
        if (fee['amount'] is! int) continue;
        final rows = paymentsByFee[fee['id'] as int] ??= [];
        fees.add({
          ...fee,
          'paidAmount': rows.fold<int>(
            0,
            (sum, p) => sum + (p['amount'] as int),
          ),
        });
      }
      final today = dateOnly(DateTime.now());
      final upcoming = <HearingItem>[];
      for (final row in cases) {
        if (row['archivedAt'] != null) continue;
        final status = (row['status']?.toString() ?? '').trim().toLowerCase();
        if (status == 'disposed') continue;
        final date = parseWorkspaceDate(row['hearingDate']);
        if (date == null || date.isBefore(today)) continue;
        upcoming.add(
          HearingItem(
            caseId: row['id'] is int ? row['id'] as int : null,
            caseNumber: row['caseNumber']?.toString() ?? 'Unnumbered case',
            clientName: row['clientName']?.toString() ?? '',
            courtName: row['courtName']?.toString() ?? '',
            date: date,
            rawDate: row['hearingDate'].toString(),
            isDiaryEntry: false,
            status: row['status']?.toString() ?? 'Pending',
          ),
        );
      }
      upcoming.sort((a, b) => a.date!.compareTo(b.date!));
      return Client360Data(
        client: clientRows.single,
        cases: cases,
        fees: fees,
        documents: documents,
        tasks: tasks,
        upcomingHearings: upcoming,
        paymentsByFee: paymentsByFee,
      );
    } catch (_) {
      return null;
    }
  }

  Future<CaseDetailData?> loadCaseDetail(int caseId) async {
    if (databaseProvider == null && !AppConfig.initialized) return null;
    try {
      final db = await _database();
      final caseRows = await db.query(
        'cases',
        where: 'id = ?',
        whereArgs: [caseId],
        limit: 1,
      );
      if (caseRows.isEmpty) return null;
      final caseRow = caseRows.single;
      final rawFees = await db.query(
        'fees',
        where: 'caseId = ?',
        whereArgs: [caseId],
        orderBy: 'id DESC',
      );
      final fees = <Map<String, dynamic>>[];
      for (final fee in rawFees) {
        if (fee['amount'] is! int) continue;
        final feeId = fee['id'];
        var paid = 0;
        if (feeId is int) {
          final payments = await db.query(
            'payments',
            where: 'feeId = ?',
            whereArgs: [feeId],
          );
          paid = payments.fold<int>(
            0,
            (sum, payment) =>
                sum + (payment['amount'] is int ? payment['amount'] as int : 0),
          );
        }
        fees.add({...fee, 'paidAmount': paid});
      }
      final documents = await db.query(
        'documents',
        where: 'caseId = ?',
        whereArgs: [caseId],
        orderBy: 'id DESC',
      );
      final tasks = await db.query(
        'tasks',
        where: 'caseId = ?',
        whereArgs: [caseId],
        orderBy: 'id DESC',
      );
      final notes = await db.query(
        'notes',
        where: 'caseId = ?',
        whereArgs: [caseId],
        orderBy: 'updatedAt DESC',
      );
      final diary = await db.query(
        'diary_entries',
        where: 'caseId = ?',
        whereArgs: [caseId],
        orderBy: 'id DESC',
      );
      final twins = await db.query(
        'judicial_twins',
        where: 'caseId = ?',
        whereArgs: [caseId],
        limit: 1,
      );
      final twin = twins.isEmpty ? null : twins.single;
      final reconciliations = <Map<String, dynamic>>[];
      if (twin != null && twin['id'] is int) {
        reconciliations.addAll(
          await db.query(
            'judicial_reconciliations',
            where: 'twinId = ?',
            whereArgs: [twin['id']],
            orderBy: 'id DESC',
          ),
        );
      }
      final hearings = <HearingItem>[];
      final date = parseWorkspaceDate(caseRow['hearingDate']);
      if (date != null) {
        hearings.add(
          HearingItem(
            caseId: caseId,
            caseNumber: caseRow['caseNumber']?.toString() ?? '',
            clientName: caseRow['clientName']?.toString() ?? '',
            courtName: caseRow['courtName']?.toString() ?? '',
            date: date,
            rawDate: caseRow['hearingDate'].toString(),
            isDiaryEntry: false,
            status: caseRow['status']?.toString() ?? 'Pending',
          ),
        );
      }
      for (final entry in diary) {
        final entryDate = parseWorkspaceDate(entry['hearingDate']);
        if (entryDate == null) continue;
        if (hearings.any((item) => item.date == entryDate)) continue;
        hearings.add(
          HearingItem(
            caseId: caseId,
            caseNumber: caseRow['caseNumber']?.toString() ?? '',
            clientName: caseRow['clientName']?.toString() ?? '',
            courtName: caseRow['courtName']?.toString() ?? '',
            date: entryDate,
            rawDate: entry['hearingDate'].toString(),
            isDiaryEntry: true,
            status: caseRow['status']?.toString() ?? 'Pending',
          ),
        );
      }
      hearings.sort((a, b) => a.date!.compareTo(b.date!));
      return CaseDetailData(
        caseRow: caseRow,
        fees: fees,
        documents: documents,
        tasks: tasks,
        notes: notes,
        diary: diary,
        twin: twin,
        reconciliations: reconciliations,
        hearings: hearings,
      );
    } catch (_) {
      return null;
    }
  }
}
