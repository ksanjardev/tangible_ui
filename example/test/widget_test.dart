import 'package:flutter_test/flutter_test.dart';
import 'package:tangible_ui_example/main.dart';

void main() {
  testWidgets('home lists all six effects', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    for (final t in const <String>[
      'Off The Wall',
      'Diorama',
      'Cover Flow',
      'Fan Cards',
      'Glass Shatter',
      'Rift Toggle',
    ]) {
      expect(find.text(t, skipOffstage: false), findsOneWidget);
    }
  });
}
