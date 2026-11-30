import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:tangible_ui/tangible_ui.dart';

/// Gyroscope-backed [TiltSource] using `sensors_plus`.
///
/// If the parallax feels backwards on your device, flip `invertX` /
/// `invertY` on the [GyroIntegrator].
class SensorsTilt implements TiltSource {
  final ValueNotifier<Offset> _eye = ValueNotifier<Offset>(Offset.zero);
  final GyroIntegrator _integrator = GyroIntegrator();
  final Stopwatch _clock = Stopwatch();
  StreamSubscription<GyroscopeEvent>? _subscription;
  Duration _last = Duration.zero;

  @override
  ValueListenable<Offset> get eye => _eye;

  @override
  void start() {
    if (_subscription != null) return;
    _clock
      ..reset()
      ..start();
    _last = Duration.zero;
    _subscription = gyroscopeEventStream(
      samplingPeriod: SensorInterval.gameInterval,
    ).listen(
      (GyroscopeEvent e) {
        final now = _clock.elapsed;
        final dt = (now - _last).inMicroseconds / 1e6;
        _last = now;
        _eye.value = _integrator.add(e.x, e.y, dt > 0.1 ? 0.1 : dt);
      },
      // No gyroscope (emulator): drag-to-tilt still works.
      onError: (Object _) {},
      cancelOnError: false,
    );
  }

  @override
  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _clock.stop();
    _integrator.reset();
    _eye.value = Offset.zero;
  }
}
