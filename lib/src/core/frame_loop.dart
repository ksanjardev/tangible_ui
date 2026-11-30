import 'package:flutter/scheduler.dart';

/// Called once per frame with the seconds since the previous frame.
typedef StepCallback = void Function(double dt);

/// A [Ticker] wrapper that only runs while an effect is animating.
///
/// Nothing is scheduled while idle, so a wrapped widget costs nothing until
/// the user interacts with it.
class FrameLoop {
  /// Creates a loop that calls [onStep] on every frame while running.
  FrameLoop(TickerProvider vsync, this.onStep) {
    _ticker = vsync.createTicker(_onTick);
  }

  /// Per-frame callback.
  final StepCallback onStep;

  late final Ticker _ticker;
  Duration _last = Duration.zero;
  bool _first = true;

  /// Whether frames are currently being delivered.
  bool get isRunning => _ticker.isActive;

  /// Starts delivering frames. No-op if already running.
  void start() {
    if (_ticker.isActive) return;
    _first = true;
    _ticker.start();
  }

  /// Stops delivering frames. No-op if already stopped.
  void stop() {
    if (_ticker.isActive) _ticker.stop();
  }

  void _onTick(Duration elapsed) {
    if (_first) {
      _first = false;
      _last = elapsed;
      return;
    }
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    // Clamp so a dropped frame never makes the simulation jump.
    onStep(seconds < 1 / 240 ? 1 / 240 : (seconds > 1 / 20 ? 1 / 20 : seconds));
  }

  /// Releases the ticker.
  void dispose() => _ticker.dispose();
}
