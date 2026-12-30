import 'fee_balance.dart';
import 'database_helper.dart';
import 'hearing_preparation_service.dart';
import 'hearing_schedule_service.dart';

class MonthlyPaymentTotal {
  const MonthlyPaymentTotal({required this.month, required this.amountPaise});

  final DateTime month;
  final int amountPaise;
}

class ClientPracticeSummary {
  const ClientPracticeSummary({
    required this.clientId,
    required this.name,
    required this.caseCount,
    required this.billedPaise,
    required this.receivedPaise,
    required this.outstandingPaise,
    this.overpaymentsPaise = 0,
  });

  final int clientId;
  final String name;
  final int caseCount;
  final int billedPaise;
  final int receivedPaise;
  int get netBalancePaise => billedPaise - receivedPaise;
  final int outstandingPaise;
  final int overpaymentsPaise;
}

class PracticeAnalyticsSnapshot {
  const PracticeAnalyticsSnapshot({
    required this.totalCases,
    required this.activeCases,
    required this.archivedCases,
    required this.disposedCases,
    required this.caseStatuses,
    required this.courtDistribution,
    required this.upcomingHearings,
    required this.totalBilledPaise,
    required this.totalReceivedPaise,
    required this.outstandingPaise,
    this.overpaymentsPaise = 0,
    required this.collectionEfficiency,
    required this.monthlyPayments,
    required this.paymentMethods,
    required this.pendingTasks,
    required this.completedTasks,
    required this.overdueTasks,
    required this.highPriorityTasks,
    required this.upcomingTasks,
    required this.taskCompletionRate,
    required this.totalClients,
    required this.activeClients,
    required this.clientSummaries,
    required this.caseRegistrationTrendAvailable,
  });

  final int totalCases;
  final int activeCases;
  final int archivedCases;
  final int disposedCases;
  final Map<String, int> caseStatuses;
  final Map<String, int> courtDistribution;
  final int upcomingHearings;

  final int totalBilledPaise;
  final int totalReceivedPaise;
  int get netBalancePaise => totalBilledPaise - totalReceivedPaise;
  final int outstandingPaise;
  final int overpaymentsPaise;
  final double collectionEfficiency;
  final List<MonthlyPaymentTotal> monthlyPayments;
  final Map<String, int> paymentMethods;

  final int pendingTasks;
  final int completedTasks;
  final int overdueTasks;
  final int highPriorityTasks;
  final int upcomingTasks;
  final double taskCompletionRate;

  final int totalClients;
  final int activeClients;
  final List<ClientPracticeSummary> clientSummaries;
  final bool caseRegistrationTrendAvailable;
}

class PracticeAnalyticsService {
  const PracticeAnalyticsService();

  Future<PracticeAnalyticsSnapshot> load({
    required DateTime startDate,
    required DateTime endDate,
    DateTime? asOf,
  }) async {
    final database = DatabaseHelper.instance;
    final schedule = await HearingScheduleService.read(await database.database);
    final clientsFuture = database.getClients();
    final feesFuture = database.getFees();
    final tasksFuture = database.getTasks();

    final clients = await clientsFuture;
    final fees = await feesFuture;
    final tasks = await tasksFuture;

    final paymentLists = await Future.wait(
      fees.map((fee) {
        final feeId = _integer(fee['id']);
        return feeId == null
            ? Future.value(<Map<String, dynamic>>[])
            : database.getPayments(feeId);
      }),
    );

    return calculate(
      cases: schedule.cases,
      diaryHearings: schedule.diary,
      clients: clients,
      fees: fees,
      payments: paymentLists.expand((payments) => payments).toList(),
      tasks: tasks,
      startDate: startDate,
      endDate: endDate,
      asOf: asOf ?? DateTime.now(),
    );
  }

  static PracticeAnalyticsSnapshot calculate({
    required List<Map<String, dynamic>> cases,
    HearingRows diaryHearings = const [],
    required List<Map<String, dynamic>> clients,
    required List<Map<String, dynamic>> fees,
    required List<Map<String, dynamic>> payments,
    required List<Map<String, dynamic>> tasks,
    required DateTime startDate,
    required DateTime endDate,
    required DateTime asOf,
  }) {
    final uniqueCases = _uniqueById(cases);
    final uniqueClients = _uniqueById(clients);
    final uniqueFees = _uniqueById(fees);
    final uniquePayments = _uniqueById(payments);
    final uniqueTasks = _uniqueById(tasks);
    final today = _dateOnly(asOf);
    final rangeStart = _dateOnly(startDate);
    final rangeEnd = _dateOnly(endDate);

    final caseById = <int, Map<String, dynamic>>{
      for (final item in uniqueCases)
        if (_integer(item['id']) case final int id) id: item,
    };

    final caseStatuses = <String, int>{};
    final courtDistribution = <String, int>{};
    var archivedCases = 0;
    var disposedCases = 0;
    var activeCases = 0;
    // The schedule keeps archived reminders for safety. Workload is active only.
    final upcomingHearings =
        HearingScheduleService.build(
          cases: uniqueCases,
          diary: diaryHearings,
          referenceDate: today,
        ).where((row) {
          if (_hasValue(row['archivedAt'])) return false;
          final date = HearingPreparationService.instance.parseDate(
            row['hearingDate'],
          );
          return date != null && !date.isBefore(today);
        }).length;

    for (final item in uniqueCases) {
      final status = _label(item['status'], 'Unspecified');
      caseStatuses.update(status, (count) => count + 1, ifAbsent: () => 1);
      final court = _label(item['courtName'], 'Unspecified');
      courtDistribution.update(court, (count) => count + 1, ifAbsent: () => 1);

      final archived = _hasValue(item['archivedAt']);
      final disposed = status.toLowerCase() == 'disposed';
      if (archived) archivedCases++;
      if (disposed) disposedCases++;
      if (archived) {
        continue;
      }
      if (disposed) {
        continue;
      }
      activeCases++;
    }

    final feeById = <int, Map<String, dynamic>>{};
    final totalPaidByFee = <int, int>{};
    final feeAmountById = <int, int>{};
    final billedByClient = <int, int>{};
    final receivedByClient = <int, int>{};
    final outstandingByClient = <int, int>{};
    var totalBilledPaise = 0;
    var totalReceivedPaise = 0;
    var outstandingPaise = 0;
    var overpaymentsPaise = 0;
    final overpaymentsByClient = <int, int>{};

    for (final fee in uniqueFees) {
      final feeId = _integer(fee['id']);
      final amount = _positiveInteger(fee['amount']);
      if (feeId == null || amount == null) continue;

      feeById[feeId] = fee;
      feeAmountById[feeId] = amount;
      totalBilledPaise += amount;
      final caseId = _integer(fee['caseId']);
      final clientId = caseId == null
          ? null
          : _integer(caseById[caseId]?['clientId']);
      if (clientId != null) {
        billedByClient.update(
          clientId,
          (total) => total + amount,
          ifAbsent: () => amount,
        );
      }
    }

    final monthlyAmounts = <DateTime, int>{};
    final paymentMethods = <String, int>{};
    for (final payment in uniquePayments) {
      final feeId = _integer(payment['feeId']);
      final amount = _positiveInteger(payment['amount']);
      if (feeId == null || amount == null || !feeById.containsKey(feeId)) {
        continue;
      }

      totalPaidByFee.update(
        feeId,
        (total) => total + amount,
        ifAbsent: () => amount,
      );
      totalReceivedPaise += amount;

      final caseId = _integer(feeById[feeId]!['caseId']);
      final clientId = caseId == null
          ? null
          : _integer(caseById[caseId]?['clientId']);
      if (clientId != null) {
        receivedByClient.update(
          clientId,
          (total) => total + amount,
          ifAbsent: () => amount,
        );
      }

      final method = _label(payment['paymentMethod'], 'Unknown');
      paymentMethods.update(
        method,
        (total) => total + amount,
        ifAbsent: () => amount,
      );
      final paymentDate = _parseDate(payment['paymentDate']);
      if (paymentDate == null) continue;
      final day = _dateOnly(paymentDate);
      if (rangeEnd.isBefore(rangeStart) ||
          day.isBefore(rangeStart) ||
          day.isAfter(rangeEnd)) {
        continue;
      }
      final month = DateTime(day.year, day.month);
      monthlyAmounts.update(
        month,
        (total) => total + amount,
        ifAbsent: () => amount,
      );
    }

    for (final entry in feeAmountById.entries) {
      final balance = FeeBalance.forFee(
        entry.value,
        totalPaidByFee[entry.key] ?? 0,
      );
      final remaining = balance.outstanding;
      overpaymentsPaise += balance.overpayments;
      outstandingPaise += remaining;
      final caseId = _integer(feeById[entry.key]?['caseId']);
      final clientId = caseId == null
          ? null
          : _integer(caseById[caseId]?['clientId']);
      if (clientId != null) {
        overpaymentsByClient[clientId] =
            (overpaymentsByClient[clientId] ?? 0) + balance.overpayments;
        outstandingByClient.update(
          clientId,
          (total) => total + remaining,
          ifAbsent: () => remaining,
        );
      }
    }

    final monthlyPayments = <MonthlyPaymentTotal>[];
    if (!rangeEnd.isBefore(rangeStart)) {
      var month = DateTime(rangeStart.year, rangeStart.month);
      final lastMonth = DateTime(rangeEnd.year, rangeEnd.month);
      while (!month.isAfter(lastMonth)) {
        monthlyPayments.add(
          MonthlyPaymentTotal(
            month: month,
            amountPaise: monthlyAmounts[month] ?? 0,
          ),
        );
        month = DateTime(month.year, month.month + 1);
      }
    }

    final knownClientIds = uniqueClients
        .map((client) => _integer(client['id']))
        .whereType<int>()
        .toSet();
    final activeCaseClients = <int>{};
    final casesPerClient = <int, int>{};
    for (final item in uniqueCases) {
      final clientId = _integer(item['clientId']);
      if (clientId == null) continue;
      casesPerClient.update(clientId, (count) => count + 1, ifAbsent: () => 1);
      final archived = _hasValue(item['archivedAt']);
      final disposed =
          _label(item['status'], 'Unspecified').toLowerCase() == 'disposed';
      if (!archived && !disposed && knownClientIds.contains(clientId)) {
        activeCaseClients.add(clientId);
      }
    }

    final clientSummaries =
        uniqueClients
            .map((client) {
              final clientId = _integer(client['id']);
              if (clientId == null) return null;
              final billed = billedByClient[clientId] ?? 0;
              final received = receivedByClient[clientId] ?? 0;
              return ClientPracticeSummary(
                clientId: clientId,
                name: _label(client['name'], 'Client $clientId'),
                caseCount: casesPerClient[clientId] ?? 0,
                billedPaise: billed,
                receivedPaise: received,
                overpaymentsPaise: overpaymentsByClient[clientId] ?? 0,
                outstandingPaise: outstandingByClient[clientId] ?? 0,
              );
            })
            .whereType<ClientPracticeSummary>()
            .toList()
          ..sort((a, b) {
            final balanceOrder = b.outstandingPaise.compareTo(
              a.outstandingPaise,
            );
            return balanceOrder != 0 ? balanceOrder : a.name.compareTo(b.name);
          });

    var pendingTasks = 0;
    var completedTasks = 0;
    var overdueTasks = 0;
    var highPriorityTasks = 0;
    var upcomingTasks = 0;
    final upcomingTaskEnd = today.add(const Duration(days: 7));
    for (final task in uniqueTasks) {
      final status = _label(task['status'], '').toLowerCase();
      if (status == 'completed') {
        completedTasks++;
        continue;
      }
      if (status != 'pending') continue;
      pendingTasks++;
      if (_label(task['priority'], '').toLowerCase() == 'high') {
        highPriorityTasks++;
      }
      final dueDate = _parseDate(task['dueDate']);
      if (dueDate == null) continue;
      final dueDay = _dateOnly(dueDate);
      if (dueDay.isBefore(today)) overdueTasks++;
      if (!dueDay.isBefore(today) && !dueDay.isAfter(upcomingTaskEnd)) {
        upcomingTasks++;
      }
    }

    final totalTasks = pendingTasks + completedTasks;
    return PracticeAnalyticsSnapshot(
      totalCases: uniqueCases.length,
      activeCases: activeCases,
      archivedCases: archivedCases,
      disposedCases: disposedCases,
      caseStatuses: Map.unmodifiable(caseStatuses),
      courtDistribution: Map.unmodifiable(courtDistribution),
      upcomingHearings: upcomingHearings,
      totalBilledPaise: totalBilledPaise,
      totalReceivedPaise: totalReceivedPaise,
      outstandingPaise: outstandingPaise,
      overpaymentsPaise: overpaymentsPaise,
      collectionEfficiency: totalBilledPaise == 0
          ? 0
          : totalReceivedPaise / totalBilledPaise,
      monthlyPayments: List.unmodifiable(monthlyPayments),
      paymentMethods: Map.unmodifiable(paymentMethods),
      pendingTasks: pendingTasks,
      completedTasks: completedTasks,
      overdueTasks: overdueTasks,
      highPriorityTasks: highPriorityTasks,
      upcomingTasks: upcomingTasks,
      taskCompletionRate: totalTasks == 0 ? 0 : completedTasks / totalTasks,
      totalClients: uniqueClients.length,
      activeClients: activeCaseClients.length,
      clientSummaries: List.unmodifiable(clientSummaries),
      caseRegistrationTrendAvailable: false,
    );
  }

  static List<Map<String, dynamic>> _uniqueById(
    List<Map<String, dynamic>> records,
  ) {
    final unique = <int, Map<String, dynamic>>{};
    for (final record in records) {
      final id = _integer(record['id']);
      if (id != null) unique.putIfAbsent(id, () => record);
    }
    return unique.values.toList();
  }

  static int? _integer(Object? value) {
    if (value is int) return value;
    if (value is num && value == value.toInt()) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static int? _positiveInteger(Object? value) {
    final amount = _integer(value);
    return amount != null && amount > 0 ? amount : null;
  }

  static bool _hasValue(Object? value) =>
      value != null && value.toString().trim().isNotEmpty;

  static String _label(Object? value, String fallback) {
    final label = value?.toString().trim() ?? '';
    return label.isEmpty ? fallback : label;
  }

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static DateTime? _parseDate(Object? value) {
    if (value is DateTime) return value.toLocal();
    if (value is! String || value.trim().isEmpty) return null;
    final text = value.trim();
    final isoMatch = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[Tt ].*)?$')
        .firstMatch(text);
    if (isoMatch != null) {
      final year = int.parse(isoMatch.group(1)!);
      final month = int.parse(isoMatch.group(2)!);
      final day = int.parse(isoMatch.group(3)!);
      if (!_isValidDate(year, month, day)) return null;
      return DateTime.tryParse(text)?.toLocal();
    }

    final match = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$')
        .firstMatch(text);
    if (match == null) return null;
    final day = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final year = int.parse(match.group(3)!);
    return _isValidDate(year, month, day) ? DateTime(year, month, day) : null;
  }

  static bool _isValidDate(int year, int month, int day) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return false;
    final parsed = DateTime(year, month, day);
    return parsed.year == year && parsed.month == month && parsed.day == day;
  }
}
