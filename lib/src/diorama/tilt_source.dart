import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Supplies the viewer's "eye" position for a diorama.
///
/// The eye is a small offset in roughly `-0.38..0.38` on each axis: `(0, 0)`
/// is looking straight on, and elements lifted higher slide further as it
/// moves. The package ships no sensor code, so it carries no native
/// dependency: implement this with `sensors_plus` (see the example app) or
/// anything else that can produce an offset.
///
/// Smoothing belongs in the source (see [GyroIntegrator]), which runs inside
/// the sensor callback. That is what lets a still phone cost no frames at all.
abstract interface class TiltSource {
  /// The current, already smoothed, eye position.
  ValueListenable<Offset> get eye;

  /// Begin producing values (subscribe to the sensor).
  void start();

  /// Stop producing values (cancel the subscription).
  void stop();
}

/// Turns gyroscope angular velocity into a usable, smoothed eye position.
///
/// A gyroscope reports rotation *speed*. Integrating it gives how far the
/// device has turned. Four adjustments keep that usable in a hand:
/// * a soft dead zone, so tremor does not jitter the scene;
/// * a slow leak back to centre, so however you hold the phone becomes
///   "straight";
/// * exponential smoothing on top;
/// * clamping.
///
/// Pure Dart: feed it `add(x, y, dt)` from any sensor stream.
class GyroIntegrator {
  /// Creates an integrator.
  GyroIntegrator({
    this.gain = 1.6,
    this.deadZone = 0.03,
    this.recenterSeconds = 7.0,
    this.smoothing = 7.0,
    this.maxEye = 0.38,
    this.invertX = false,
    this.invertY = false,
  });

  /// Radians to eye units.
  final double gain;

  /// Angular speeds (rad/s) inside this band are ignored; outside it the band
  /// is subtracted, so there is no jump at its edge.
  final double deadZone;

  /// Time constant for the leak back to centre.
  final double recenterSeconds;

  /// Rate (per second) at which the published eye follows the target.
  final double smoothing;

  /// Eye is clamped to `±maxEye`.
  final double maxEye;

  /// Flip the horizontal direction if the parallax feels backwards.
  final bool invertX;

  /// Flip the vertical direction if the parallax feels backwards.
  final bool invertY;

  double _gx = 0, _gy = 0, _sx = 0, _sy = 0;

  /// The latest smoothed eye position.
  Offset eye = Offset.zero;

  double _soft(double rate) {
    if (rate > deadZone) return rate - deadZone;
    if (rate < -deadZone) return rate + deadZone;
    return 0;
  }

  double _clamp(double v) => math.max(-maxEye, math.min(maxEye, v));

  /// Feeds one gyroscope sample: [rateX] and [rateY] are rad/s about the
  /// device's x and y axes, measured over [dt] seconds.
  Offset add(double rateX, double rateY, double dt) {
    final h = math.max(0.0, math.min(0.05, dt));
    final leak = math.exp(-h / recenterSeconds);
    // Turning about the device's Y axis moves the eye horizontally, about its
    // X axis vertically.
    _gx = _clamp((_gx + _soft(rateY) * h * gain) * leak);
    _gy = _clamp((_gy - _soft(rateX) * h * gain) * leak);
    final follow = 1 - math.exp(-h * smoothing);
    _sx += (_gx - _sx) * follow;
    _sy += (_gy - _sy) * follow;
    eye = Offset(
      _sx * (invertX ? -1 : 1),
      _sy * (invertY ? -1 : 1),
    );
    return eye;
  }

  /// Re-centres.
  void reset() {
    _gx = _gy = _sx = _sy = 0;
    eye = Offset.zero;
  }
}
