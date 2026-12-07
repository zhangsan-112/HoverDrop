import 'package:flutter_test/flutter_test.dart';

import 'package:hover_drop/main.dart';

void main() {
  testWidgets('HoverDrop renders main page', (WidgetTester tester) async {
    await tester.pumpWidget(const HoverDropApp());
    expect(find.text('HoverDrop'), findsWidgets);
  });
}
