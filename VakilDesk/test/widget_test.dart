import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/main.dart';

void main() {
  testWidgets('VakilDesk startup test', (tester) async {
    await tester.pumpWidget(const VakilDeskApp());

    expect(find.byType(VakilDeskApp), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
