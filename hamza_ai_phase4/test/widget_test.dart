import 'package:flutter_test/flutter_test.dart';
import 'package:hamza_ai/main.dart';

void main() {
  testWidgets('HamzaAiApp renders unified title', (WidgetTester tester) async {
    await tester.pumpWidget(const HamzaAiApp());
    expect(find.text('Hamza AI × Skydive'), findsWidgets);
  });
}
