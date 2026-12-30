import 'judicial_twin_service.dart';

class HearingPreparationService {
  static final HearingPreparationService instance =
      HearingPreparationService._();

  HearingPreparationService._();

  final JudicialTwinService _twinService = JudicialTwinService.instance;

  DateTime? parseDate(dynamic value) {
    if (value == null) return null;

    final text = value.toString().trim();

    int? day;
    int? month;
    int? year;

    if (RegExp(r'^\d{1,2}/\d{1,2}/\d{4}$').hasMatch(text)) {
      final parts = text.split('/');

      day = int.tryParse(parts[0]);
      month = int.tryParse(parts[1]);
      year = int.tryParse(parts[2]);
    } else if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
      final parts = text.split('-');

      year = int.tryParse(parts[0]);
      month = int.tryParse(parts[1]);
      day = int.tryParse(parts[2]);
    } else {
      return null;
    }

    if (day == null || month == null || year == null) {
      return null;
    }

    if (year < 1900 || year > 9999) return null;

    final date = DateTime(year, month, day);

    if (date.day != day || date.month != month || date.year != year) {
      return null;
    }

    return date;
  }

  String classifyHearing(dynamic value, {DateTime? referenceDate}) {
    final hearingDate = parseDate(value);

    if (hearingDate == null) {
      return 'Needs Review';
    }

    final now = referenceDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (hearingDate.isAtSameMomentAs(today)) {
      return 'Today';
    }

    if (hearingDate.isAfter(today)) {
      return 'Upcoming';
    }

    return 'Past';
  }

  bool shouldIncludeInSchedule(
    Map<String, dynamic> caseData, {
    DateTime? referenceDate,
  }) {
    if (caseData['status'] == 'Disposed') {
      return false;
    }

    final category = classifyHearing(
      caseData['hearingDate'],
      referenceDate: referenceDate,
    );

    if (caseData['archivedAt'] != null && category == 'Past') {
      return false;
    }

    return true;
  }

  Future<Map<String, dynamic>> buildHearingBrief(
    int caseId, {
    DateTime? referenceDate,
  }) async {
    if (caseId <= 0) {
      throw ArgumentError('Invalid case ID');
    }

    final state = await _twinService.buildCaseState(caseId);

    final caseInfo = Map<String, dynamic>.from(state['caseInformation'] as Map);

    final hearingInfo = Map<String, dynamic>.from(
      state['hearingInformation'] as Map,
    );

    final now = referenceDate ?? DateTime.now();

    final today = DateTime(now.year, now.month, now.day);

    final hearingDate = parseDate(hearingInfo['nextHearingDate']);

    final daysUntilHearing = hearingDate?.difference(today).inDays;

    final taskInfo = Map<String, dynamic>.from(state['taskInformation'] as Map);

    final tasks = (taskInfo['tasks'] as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();

    final pendingTasks = tasks
        .where((task) => task['status'] == 'Pending')
        .toList();

    final overdueTasks = <Map<String, dynamic>>[];
    final urgentTasks = <Map<String, dynamic>>[];
    final tasksDueBeforeHearing = <Map<String, dynamic>>[];
    final tasksWithoutValidDeadline = <Map<String, dynamic>>[];

    for (final task in pendingTasks) {
      final dueDate = parseDate(task['dueDate']);

      if (dueDate == null) {
        tasksWithoutValidDeadline.add(task);
      } else {
        if (dueDate.isBefore(today)) {
          overdueTasks.add(task);
        }

        if (hearingDate != null && !dueDate.isAfter(hearingDate)) {
          tasksDueBeforeHearing.add(task);
        }
      }

      if (task['priority'] == 'High' ||
          (dueDate != null &&
              !dueDate.isAfter(
                DateTime(today.year, today.month, today.day + 2),
              ))) {
        urgentTasks.add(task);
      }
    }

    final documentInfo = Map<String, dynamic>.from(
      state['documentInformation'] as Map,
    );

    final documents = (documentInfo['documents'] as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();

    final documentCategories = <String, int>{};

    for (final document in documents) {
      final category = document['category']?.toString() ?? 'Other';

      documentCategories[category] = (documentCategories[category] ?? 0) + 1;
    }

    final timeline = await _twinService.getCaseTimeline(caseId);

    final recentEvents = timeline.reversed.take(10).toList();

    final hearingEvents = timeline.where((event) {
      final eventType = event['eventType'];

      return eventType == 'HEARING_UPDATED' ||
          eventType == 'HEARING_RECONCILED';
    }).toList();

    final latestSnapshot = await _twinService.getLatestSnapshot(caseId);

    final dataSources = await _twinService.getCaseDataSources(caseId);

    final conflicts = await _twinService.detectSourceConflicts(caseId);

    final hearingConflicts = conflicts
        .where((conflict) => conflict['fieldName'] == 'nextHearingDate')
        .toList();

    final hearingSources = dataSources
        .where((source) => source['fieldName'] == 'nextHearingDate')
        .toList();

    final sourceAssessments = hearingSources
        .map((source) => _twinService.assessSourceReliability(source))
        .toList();

    final warnings = <String>[];

    if (hearingDate == null) {
      warnings.add('Hearing date is missing or invalid.');
    }

    if (daysUntilHearing != null && daysUntilHearing < 0) {
      warnings.add(
        'Recorded hearing date has passed. '
        'Confirm the latest court schedule.',
      );
    }

    if (caseInfo['archivedAt'] != null) {
      warnings.add(
        'This case is archived. Review its '
        'hearing obligations before proceeding.',
      );
    }

    if (caseInfo['status'] == 'Disposed') {
      warnings.add('This case is marked as disposed.');
    }

    warnings.add(
      'Hearing information is based on local '
      'records and is not officially verified.',
    );

    if (overdueTasks.isNotEmpty) {
      warnings.add('${overdueTasks.length} pending task(s) are overdue.');
    }

    if (urgentTasks.isNotEmpty) {
      warnings.add('${urgentTasks.length} task(s) require urgent attention.');
    }

    if (tasksWithoutValidDeadline.isNotEmpty) {
      warnings.add(
        '${tasksWithoutValidDeadline.length} pending task(s) '
        'have missing or invalid deadlines.',
      );
    }

    if (documents.isEmpty) {
      warnings.add('No documents are linked to this case.');
    }

    if (conflicts.isNotEmpty) {
      warnings.add(
        '${conflicts.length} case data field(s) '
        'contain conflicting information.',
      );
    }

    if (hearingConflicts.isNotEmpty) {
      warnings.add(
        'IMPORTANT: Conflicting hearing dates detected. '
        'Confirm the correct date with the court.',
      );
    }

    if (hearingSources.isEmpty) {
      warnings.add('No hearing date provenance records are available.');
    }

    final preparationChecklist = <String>[
      'Confirm the hearing date with the court.',
      'Review the latest case history and court orders.',
      'Review all required documents and evidence.',
      'Confirm client instructions and attendance requirements.',
    ];

    if (pendingTasks.isNotEmpty) {
      preparationChecklist.add(
        'Review ${pendingTasks.length} pending task(s).',
      );
    }

    if (overdueTasks.isNotEmpty) {
      preparationChecklist.add(
        'Address ${overdueTasks.length} overdue task(s).',
      );
    }

    if (urgentTasks.isNotEmpty) {
      preparationChecklist.add(
        'Prioritize ${urgentTasks.length} urgent task(s).',
      );
    }

    if (documents.isEmpty) {
      preparationChecklist.add('Identify and attach relevant case documents.');
    }

    if (hearingEvents.isNotEmpty) {
      preparationChecklist.add('Review previous hearing date changes.');
    }

    if (latestSnapshot == null) {
      preparationChecklist.add(
        'Review the Judicial Digital Twin initialization status.',
      );
    }

    if (caseInfo['archivedAt'] != null) {
      preparationChecklist.add(
        'Confirm whether this archived case requires attendance.',
      );
    }

    if (hearingConflicts.isNotEmpty) {
      preparationChecklist.add(
        'Resolve hearing date conflicts through '
        'the Judicial Digital Twin review workflow.',
      );
    }

    if (conflicts.isNotEmpty) {
      preparationChecklist.add(
        'Review conflicting case information '
        'before relying on the hearing brief.',
      );
    }

    return <String, dynamic>{
      'caseId': caseId,
      'generatedAt': now.toUtc().toIso8601String(),
      'source': 'Local Judicial Digital Twin',
      'caseInformation': caseInfo,
      'hearingInformation': hearingInfo,
      'daysUntilHearing': daysUntilHearing,

      'taskAnalysis': {
        'totalTasks': tasks.length,
        'pendingCount': pendingTasks.length,
        'overdueCount': overdueTasks.length,
        'urgentCount': urgentTasks.length,
        'dueBeforeHearingCount': tasksDueBeforeHearing.length,
        'missingDeadlineCount': tasksWithoutValidDeadline.length,
        'pendingTasks': pendingTasks,
        'overdueTasks': overdueTasks,
        'urgentTasks': urgentTasks,
        'tasksDueBeforeHearing': tasksDueBeforeHearing,
        'tasksWithoutValidDeadline': tasksWithoutValidDeadline,
      },
      'documentAnalysis': {
        'totalDocuments': documents.length,
        'categories': documentCategories,
        'documents': documents,
        'requiresManualReview': true,
      },

      'judicialHistory': {
        'totalEvents': timeline.length,
        'recentEvents': recentEvents,
        'hearingEvents': hearingEvents.reversed.toList(),
        'latestSnapshotVersion': latestSnapshot?['stateVersion'],
        'latestSnapshotAt': latestSnapshot?['createdAt'],
        'totalDataSources': dataSources.length,
      },
      'preparationChecklist': preparationChecklist,

      'conflictAnalysis': {
        'totalConflicts': conflicts.length,
        'hearingConflictCount': hearingConflicts.length,
        'hasHearingConflict': hearingConflicts.isNotEmpty,
        'conflicts': conflicts,
        'hearingConflicts': hearingConflicts,
        'hearingSources': hearingSources,
        'sourceAssessments': sourceAssessments,
        'officiallyVerified': false,
        'requiresHumanReview': true,
      },

      'warnings': warnings,
    };
  }
}
