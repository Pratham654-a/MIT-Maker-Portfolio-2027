import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vakildesk/app_config.dart';

const fixtures = [
  (
    name: 'Aarav Test',
    email: 'aarav@example.com',
    address: 'Test Colony, Dhule',
    notes: 'Synthetic evaluation client',
    number: '104/2026',
    court: 'Dhule District Court (Test)',
    day: 28,
  ),
  (
    name: 'Meera Demo',
    email: 'meera@example.com',
    address: 'Evaluation Street, Dhule',
    notes: 'Secondary synthetic evaluation client',
    number: '205/2026',
    court: 'Synthetic Civil Court',
    day: 30,
  ),
];

// Only Flutter widget actions. The host harness owns the temporary database.
// A future device runner must separately verify build, focus and fixture ownership.
class WorkspaceFlow {
  WorkspaceFlow(
    this.tester, {
    this.database = 'vakildesk_synthetic_test.db',
    this.banner = 'EVALUATION BUILD - synthetic data only',
    this.guard,
  });
  final String database;
  final String banner;
  final Future<void> Function()? guard;
  final WidgetTester tester;

  void check() {
    expect(tester.takeException(), isNull);
    expect(AppConfig.current.isEvaluation, isTrue);
    expect(AppConfig.current.databaseName, database);
    expect(find.text(banner), findsOneWidget);
  }

  Future<void> settle() async {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    await guard?.call();
    check();
  }

  Future<void> act(Finder target, {String? text}) async {
    check();
    expect(target, findsOneWidget);
    await guard?.call();
    await tester.ensureVisible(target);
    await tester.pump();
    expect(target.hitTestable(), findsOneWidget);
    await guard?.call();
    if (text == null) {
      await tester.tap(target);
    } else {
      await tester.enterText(target, text);
    }
    await settle();
  }

  Future<void> waitFor(String label) async {
    for (var i = 0; i < 50 && find.text(label).evaluate().isEmpty; i++) {
      await guard?.call();
      await tester.pump(const Duration(milliseconds: 100));
      check();
    }
    expect(find.text(label), findsOneWidget);
  }

  Finder field(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
    description: 'text field labelled $label',
  );

  Future<void> clients() async {
    await act(find.text('Clients'));
    expect(find.text('No clients added yet'), findsOneWidget);
    for (final f in fixtures) {
      await act(find.text('Add Client'));
      await act(find.text('Save Client'));
      expect(find.text('Please enter client name'), findsOneWidget);
      await act(field('Full Name'), text: f.name);
      await act(field('Email Address'), text: f.email);
      await act(field('Residential Address'), text: f.address);
      await act(field('Additional Notes'), text: f.notes);
      await act(find.text('Save Client'));
      await waitFor(f.name);
    }
    final search = find.byType(TextField);
    await act(search, text: 'aaRAV');
    expect(find.text(fixtures.first.name), findsOneWidget);
    expect(find.text(fixtures.last.name), findsNothing);
    await act(search, text: 'no-match-a2');
    expect(find.text('No matching clients found'), findsOneWidget);
    await act(search, text: '');
    await act(find.byType(BackButton));
    expect(find.text('My Cases'), findsOneWidget);
  }

  Future<void> cases() async {
    await act(find.text('My Cases'));
    expect(find.text('No cases found'), findsOneWidget);
    for (final f in fixtures) {
      await act(find.text('Add Case'));
      await act(find.text('Save Case'));
      for (final message in [
        'Enter case number',
        'Please select a client',
        'Enter court name',
      ]) {
        expect(find.text(message), findsOneWidget);
      }
      await act(field('Case Number'), text: f.number);
      await waitFor('Choose a client');
      await act(find.byType(DropdownButton<int>));
      await act(find.text('${f.name} ()').hitTestable());
      await act(field('Court Name'), text: f.court);
      await act(field('Next Hearing Date'));
      await act(find.byTooltip('Switch to input'));
      final input = find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.byType(TextField),
      );
      await act(input, text: '12/${f.day}/2026');
      await act(find.text('OK'));
      await act(find.text('Save Case'));
      expect(
        find.text('Could not save case. Review the details and retry.'),
        findsNothing,
      );
      await waitFor('Case saved successfully!');
      await waitFor('Case No. ${f.number}');
      expect(find.text('Case No. ${f.number}'), findsOneWidget);
      expect(find.text('Case hearing: ${f.day}/12/2026'), findsOneWidget);
    }
    final search = find.byType(TextField);
    for (final query in ['104/2026', 'aarav', 'Dhule District']) {
      await act(search, text: query);
      expect(find.text('Case No. 104/2026'), findsOneWidget);
      expect(find.text('Client: Aarav Test'), findsOneWidget);
      expect(find.text('Status: Pending'), findsOneWidget);
      expect(find.text('Case No. 205/2026'), findsNothing);
    }
  }
}
