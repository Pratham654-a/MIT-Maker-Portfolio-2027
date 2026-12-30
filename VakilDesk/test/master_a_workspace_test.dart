import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/main.dart';
import 'package:vakildesk/document_access.dart';

void main() {
  testWidgets(
    'Workspace gives usable local shortcuts and explains local reminder limits',
    (tester) async {
      await tester.pumpWidget(const VakilDeskApp());
      await tester.tap(find.byTooltip('Review hearings and deadlines'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Local notifications are scheduled'),
        findsOneWidget,
      );
      expect(
        find.textContaining('only for enabled reminders with permission'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Delivery can be delayed or missed'),
        findsOneWidget,
      );
      expect(find.text('Tasks and deadlines'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    },
  );
  test('Document viewer rejects sibling and missing files', () async {
    final base = await Directory.systemTemp.createTemp('synthetic_vault_');
    addTearDown(() => base.delete(recursive: true));
    final vault = await Directory('${base.path}/document_vault').create();
    final local = await File('${vault.path}/fixture.pdf').create();
    final outside = await File('${base.path}/other.pdf').create();
    expect(await isVaultFile(base, local), isTrue);
    expect(await isVaultFile(base, outside), isFalse);
    expect(await isVaultFile(base, File('${vault.path}/absent.pdf')), isFalse);
  });
}
