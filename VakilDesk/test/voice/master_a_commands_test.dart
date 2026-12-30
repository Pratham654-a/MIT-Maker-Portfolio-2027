import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/voice/voice_command.dart';
import 'package:vakildesk/voice/vakildesk_voice_service.dart';

import '../diary_migration/test_database.dart';

void main() {
  const parser = CommandRecognizer();
  for (final pair in <String, CommandIntent>{
    "Show today's hearings.": const HearingQueryIntent(
      period: TimeWindow.today,
    ),
    "Show tomorrow's hearings.": const HearingQueryIntent(
      period: TimeWindow.tomorrow,
    ),
    "Show pending tasks.": const PendingTasksIntent(),
    "Show upcoming hearings.": const HearingQueryIntent(
      period: TimeWindow.upcoming,
    ),
    "Find case 104 of 2026.": const CaseLookupIntent(caseNumber: '104/2026'),
    "Find case १०४ of २०२६": const CaseLookupIntent(caseNumber: '104/2026'),
    "Show outstanding fees.": const PaymentSummaryIntent(),
    "Show overdue tasks.": const PendingTasksIntent(filter: TaskFilter.overdue),
    "Show upcoming deadlines": const PendingTasksIntent(
      filter: TaskFilter.upcoming,
    ),
    "आजच्या सुनावण्या दाखवा.": const HearingQueryIntent(
      period: TimeWindow.today,
    ),
    "उद्याच्या सुनावण्या दाखवा.": const HearingQueryIntent(
      period: TimeWindow.tomorrow,
    ),
    "प्रलंबित कामे दाखवा.": const PendingTasksIntent(),
    "आज की सुनवाई दिखाओ।": const HearingQueryIntent(period: TimeWindow.today),
    "लंबित कार्य दिखाओ।": const PendingTasksIntent(),
    "आगामी hearings दाखवा": const HearingQueryIntent(
      period: TimeWindow.upcoming,
    ),
  }.entries) {
    test(pair.key, () {
      expect(
        parser.recognize(pair.key),
        isA<RecognizedOutcome>().having((o) => o.intent, 'intent', pair.value),
      );
    });
  }
  test('Ambiguous day, invalid references, conflicting dates and unsafe actions cannot run', () {
    expect(parser.recognize('कल की सुनवाई दिखाओ'), isA<AmbiguousOutcome>());
    for (final raw in [
      'Show overdue tasks tomorrow',
      'Show pending tasks tomorrow',
      'Find case 104 of 1800',
      'Show upcoming hearings for case 104',
      'Show upcoming hearings for case invalid',
      'Show hearings today case 104/2026 and case 9',
      'Delete case 104/2026',
      'Record payment 1000',
    ]) {
      expect(
        parser.recognize(raw),
        isNot(isA<RecognizedOutcome>()),
        reason: raw,
      );
    }
  });
  test('A case-scoped natural task keeps the reviewed title and day', () {
    final outcome = parser.recognize(
      'Create a task to prepare documents tomorrow for case 104 of 2026',
    );
    expect(
      outcome,
      isA<RecognizedOutcome>().having(
        (o) => o.intent,
        'task',
        const CreateTaskIntent(
          title: 'prepare documents',
          caseNumber: '104/2026',
          due: TimeWindow.tomorrow,
        ),
      ),
    );
  });
  setUpAll(initializeDiaryTestDatabase);
  test('Reviewed V13 rows use calendar boundaries, exact scope and single-use confirmation', () async {
    final root = await Directory.systemTemp.createTemp('master_a_voice_');
    final db = await openSyntheticDatabase(root);
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    final service = VakilDeskVoiceService(
      db,
      clock: () => DateTime(2026, 12, 31, 23),
    );
    final id = await db.insert('cases', {
      'caseNumber': '104',
      'caseYear': 2026,
      'courtName': 'Synthetic',
      'clientName': 'Fixture',
      'hearingDate': '2027-01-13',
    });
    for (final value in [
      '2026-12-30',
      '2026-12-31',
      '2027-01-01',
      null,
      '2026-02-30',
    ]) {
      await db.insert('tasks', {
        'title': 'Synthetic',
        'caseId': id,
        'dueDate': value,
        'createdAt': '2026-12-01',
      });
    }
    Future<int> count(String command) async =>
        (await service.review(command) as LocalResults).rows.length;
    expect(await count('Find case 104 of 2026.'), 1);
    expect(await count('Show upcoming hearings'), 1);
    expect(await count('Show overdue tasks'), 1);
    expect(await count('/tasks upcoming'), 2);
    expect(await count('/tasks overdue'), 1);
    final missing = await service.review(
      'Create a task to prepare documents tomorrow.',
    );
    expect(
      missing,
      isA<ReviewBlocked>().having(
        (r) => r.issue,
        'target required',
        ReviewIssue.caseRequired,
      ),
    );
    final task = await service.review(
      '/task create due tomorrow case 104/2026 Prepare documents',
    ) as TaskReview;
    expect(task.caseId, id);
    expect(task.caseNumber, '104/2026');
    expect(task.dueDate, '2027-01-01');
    service.cancel();
    expect(
      await service.confirm(task, token: task.challenge.token, reply: 'yes'),
      TaskDecision.denied,
    );
    await db.insert('cases', {
      'caseNumber': '104/2026',
      'courtName': 'Other',
      'clientName': 'Fixture B',
    });
    expect(
      (await service.review('Find case 104 of 2026') as ReviewBlocked).issue,
      ReviewIssue.multipleMatches,
    );
    expect(await db.query('tasks'), hasLength(5));
  });
}
