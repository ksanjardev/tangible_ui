import 'package:flutter_test/flutter_test.dart';
import 'package:tangible_ui/tangible_ui.dart';

void main() {
  test('tremor inside the dead zone does nothing', () {
    final g = GyroIntegrator();
    for (var i = 0; i < 200; i++) {
      g.add(0.02, -0.02, 1 / 60);
    }
    expect(g.eye.dx.abs(), lessThan(1e-6));
    expect(g.eye.dy.abs(), lessThan(1e-6));
  });

  test('eye is clamped to maxEye', () {
    final g = GyroIntegrator();
    for (var i = 0; i < 600; i++) {
      g.add(5, 5, 1 / 60);
    }
    expect(g.eye.dx.abs(), lessThanOrEqualTo(g.maxEye + 1e-9));
    expect(g.eye.dy.abs(), lessThanOrEqualTo(g.maxEye + 1e-9));
  });

  test('eye leaks back toward centre when the phone is still', () {
    final g = GyroIntegrator();
    // Rotation about the y axis moves the eye horizontally (dx).
    for (var i = 0; i < 30; i++) {
      g.add(0, 2, 1 / 60);
    }
    final peak = g.eye.dx.abs();
    for (var i = 0; i < 60 * 40; i++) {
      g.add(0, 0, 1 / 60);
    }
    expect(peak, greaterThan(0.05));
    expect(g.eye.dx.abs(), lessThan(peak * 0.1));
  });
}