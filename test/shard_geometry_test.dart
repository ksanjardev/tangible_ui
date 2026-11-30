import 'package:flutter_test/flutter_test.dart';
import 'package:tangible_ui/tangible_ui.dart';

void main() {
  test('shards tile the rectangle exactly', () {
    for (final impact in const <Offset>[Offset(195, 400), Offset(0, 0), Offset(380, 790)]) {
      final set = ShardSet.generate(width: 390, height: 800, impact: impact);
      var total = 0.0;
      for (var i = 0; i < set.count; i++) {
        total += set.areaOf(i);
      }
      expect(set.count, greaterThan(10));
      expect(total, closeTo(390 * 800, 390 * 800 * 0.002));
    }
  });
}
