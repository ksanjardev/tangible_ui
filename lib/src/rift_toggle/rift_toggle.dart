import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// The effect was tuned in physical pixels on a 2.75x screen; sizes below are
// written as `n * _px` to keep that look in logical pixels.
const double _px = 1 / 2.75;
const int _particleCount = 100;
const int _circleSegments = 64;
const double _twoPi = math.pi * 2;

/// Starts a [RiftToggle] from code, for example from a settings switch.
class RiftToggleController {
  _RiftToggleState? _state;

  /// Whether a transition is running.
  bool get isAnimating => _state?._animating ?? false;

  /// Tears the rift open at [at] (in the widget's own coordinates; defaults
  /// to the centre). Ignored while a transition is running.
  void toggle({Offset? at}) => _state?._start(at);
}

/// How a [RiftToggle] transition looks and behaves.
enum RiftStyle {
  /// The full effect: wobbling, flickering edge, glow, sparks, lightning,
  /// shaking frame (what [RiftToggle.vibrate] and [RiftToggle.lightning]
  /// switch on and off).
  rift,

  /// Calm and smooth: a perfectly round steady edge with glow, sparks and a
  /// glowing frame. No shake, no lightning.
  portal,

  /// Just a glowing ring travelling outward. No sparks, lightning, frame or
  /// dimming.
  ring,

  /// A plain circular reveal with nothing drawn on top.
  wipe,
}

/// Where the reveal starts.
enum RiftOrigin {
  /// At the tap (or at the point given to [RiftToggleController.toggle]).
  tap,

  /// Always at the centre of the widget.
  center,
}

/// Switches between two themed screens by tearing a glowing, lightning-edged
/// rift open from the tap point.
///
/// Both screens are built; during the transition the *other* one is revealed
/// through a wobbling circular clip that grows from the tap, while the whole
/// view shakes. When the rift has swallowed the screen, [onToggle] is called:
/// flip your `isDark` there.
///
/// How it stays smooth: each screen sits in its own cached layer, so the
/// reveal only changes a clip path; the glow, ring, particles, lightning and
/// frame are a single painter driven by one animation controller, with every
/// `Path` reused between frames.
///
/// Needs bounded constraints (it fills its parent).
class RiftToggle extends StatefulWidget {
  /// Creates a rift toggle.
  const RiftToggle({
    super.key,
    required this.isDark,
    required this.onToggle,
    required this.lightBuilder,
    required this.darkBuilder,
    this.riftColor = const Color(0xFFFF1744),
    this.sparkColors,
    this.style = RiftStyle.rift,
    this.origin = RiftOrigin.tap,
    this.curve = Curves.fastOutSlowIn,
    this.duration = const Duration(milliseconds: 2200),
    this.shakeStrength = 3,
    this.lightning = true,
    this.vibrate = true,
    this.controller,
    this.tapToToggle = true,
  });

  /// Which screen is showing now.
  final bool isDark;

  /// Called once the rift has covered the screen; flip [isDark] here.
  final VoidCallback onToggle;

  /// The light screen.
  final WidgetBuilder lightBuilder;

  /// The dark screen.
  final WidgetBuilder darkBuilder;

  /// Colour of the rift: its ring, glow, sparks, lightning and frame.
  ///
  /// Any colour works (the glow and sparks are derived from it). Pass `null`
  /// for no colour at all: nothing is drawn over the reveal, so the new
  /// screen simply grows out of the old one. Default: red.
  final Color? riftColor;

  /// Colours the sparks are picked from. `null` derives a palette from
  /// [riftColor]. Ignored when [riftColor] is `null` or the [style] draws no
  /// sparks.
  final List<Color>? sparkColors;

  /// Which flavour of transition to play. See [RiftStyle].
  final RiftStyle style;

  /// Where the reveal starts. See [RiftOrigin].
  final RiftOrigin origin;

  /// Timing curve of the reveal.
  final Curve curve;

  /// Length of the transition.
  final Duration duration;

  /// Shake amplitude in logical pixels. `0` disables the shake.
  final double shakeStrength;

  /// Draw lightning around the rift (the most expensive layer).
  final bool lightning;

  /// Two flavours of the same switch.
  ///
  /// * `true` (default): with [RiftStyle.rift] the screen shakes, the edge
  ///   wobbles and flickers, lightning crackles and the frame jitters. With
  ///   every style the phone gives haptic pulses.
  /// * `false`: a calm, smooth reveal with no shake, no wobble, no lightning
  ///   and no haptics.
  final bool vibrate;

  /// Optional controller to trigger the switch from code.
  final RiftToggleController? controller;

  /// Toggle when the screen is tapped anywhere. Turn off when a button (via
  /// [controller]) should be the only trigger.
  final bool tapToToggle;

  @override
  State<RiftToggle> createState() => _RiftToggleState();
}

class _RiftToggleState extends State<RiftToggle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
  AnimationController(vsync: this, duration: widget.duration);
  final List<_Particle> _particles = _buildParticles();
  late List<Color> _palette = _paletteFor(widget.riftColor, widget.sparkColors);
  Offset _tap = Offset.zero;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
  }

  @override
  void didUpdateWidget(RiftToggle old) {
    super.didUpdateWidget(old);
    _c.duration = widget.duration;
    if (old.riftColor != widget.riftColor ||
        old.sparkColors != widget.sparkColors) {
      _palette = _paletteFor(widget.riftColor, widget.sparkColors);
    }
    if (old.controller != widget.controller) {
      if (old.controller?._state == this) old.controller?._state = null;
      widget.controller?._state = this;
    }
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) widget.controller?._state = null;
    _c.dispose();
    super.dispose();
  }

  int get _durationMs => widget.duration.inMilliseconds;

  /// Wobble, flicker, shake, lightning: only the full style, only when asked.
  bool get _wild => widget.vibrate && widget.style == RiftStyle.rift;

  void _onTapUp(TapUpDetails d) {
    if (widget.tapToToggle) _start(d.localPosition);
  }

  void _start(Offset? at) {
    if (_animating || !mounted) return;
    final box = context.size ?? Size.zero;
    final middle = Offset(box.width / 2, box.height / 2);
    _tap = widget.origin == RiftOrigin.center ? middle : (at ?? middle);
    setState(() => _animating = true);
    if (widget.vibrate) unawaited(HapticFeedback.heavyImpact());
    unawaited(_run());
  }

  Future<void> _run() async {
    await _c.forward(from: 0);
    if (!mounted) return;
    if (widget.vibrate) unawaited(HapticFeedback.mediumImpact());
    widget.onToggle();
    setState(() => _animating = false);
    _c.value = 0;
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDark;
    final current = dark ? widget.darkBuilder : widget.lightBuilder;
    final other = dark ? widget.lightBuilder : widget.darkBuilder;

    final scene = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        RepaintBoundary(child: current(context)),
        if (_animating)
          ClipPath(
            clipper: _WobbleClipper(
              controller: _c,
              durationMs: _durationMs,
              center: _tap,
              vibrate: _wild,
              curve: widget.curve,
            ),
            child: RepaintBoundary(child: other(context)),
          ),
        if (_animating && widget.riftColor != null && widget.style != RiftStyle.wipe)
          IgnorePointer(
            child: CustomPaint(
              painter: _RiftPainter(
                controller: _c,
                durationMs: _durationMs,
                tap: _tap,
                color: widget.riftColor!,
                curve: widget.curve,
                sparkColors: _palette,
                glow: true,
                sparks: widget.style == RiftStyle.rift || widget.style == RiftStyle.portal,
                frame: widget.style == RiftStyle.rift || widget.style == RiftStyle.portal,
                darkness: widget.style != RiftStyle.ring,
                frameColor: dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
                shake: widget.shakeStrength,
                lightning: widget.lightning && _wild,
                vibrate: _wild,
                particles: _particles,
              ),
            ),
          ),
      ],
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapUp: _onTapUp,
      child: AnimatedBuilder(
        animation: _c,
        child: scene,
        builder: (BuildContext context, Widget? child) {
          if (!_animating || !_wild || widget.shakeStrength == 0) return child!;
          final raw = _c.value;
          final progress = widget.curve.transform(raw);
          final time = raw * _durationMs / 2000 * _twoPi;
          return Transform.translate(
            offset: _shakeOffset(progress, time, widget.shakeStrength),
            child: child,
          );
        },
      ),
    );
  }
}

Offset _shakeOffset(double progress, double time, double strength) {
  final intensity = progress < 0.3
      ? progress * 3
      : progress < 0.7
      ? 1.0
      : (1 - progress) * 3 + 0.5;
  final x = (math.sin(time * 15) * strength * intensity).truncateToDouble();
  final y = (math.cos(time * 12) * strength * 0.75 * intensity).truncateToDouble();
  return Offset(x, y);
}

double _maxReveal(Offset center, Size size) => math.sqrt(
  math.pow(math.max(center.dx, size.width - center.dx), 2) +
      math.pow(math.max(center.dy, size.height - center.dy), 2),
);

double _a(double v) => math.max(0.0, math.min(1.0, v));

void _fillWobblyPath(
    Path path,
    Offset center,
    double radius,
    double time,
    double intensity,
    ) {
  path.reset();
  if (radius <= 0) return;
  for (var i = 0; i <= _circleSegments; i++) {
    final angle = i / _circleSegments * _twoPi;
    final wobble = 1 +
        (math.sin(angle * 7 + time * 1.2) * 0.03 +
            math.cos(angle * 5 - time * 1.9) * 0.025 +
            math.sin(angle * 11 + time * 3) * 0.015) *
            intensity;
    final r = radius * wobble;
    final x = center.dx + math.cos(angle) * r;
    final y = center.dy + math.sin(angle) * r;
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  path.close();
}

class _WobbleClipper extends CustomClipper<Path> {
  _WobbleClipper({
    required this.controller,
    required this.durationMs,
    required this.center,
    required this.vibrate,
    required this.curve,
  }) : super(reclip: controller);

  final AnimationController controller;
  final int durationMs;
  final Offset center;
  final bool vibrate;
  final Curve curve;

  @override
  Path getClip(Size size) {
    final raw = controller.value;
    final progress = curve.transform(raw);
    final time = raw * durationMs / 2000 * _twoPi;
    final path = Path();
    _fillWobblyPath(path, center, _maxReveal(center, size) * progress, time, vibrate ? 1 : 0);
    return path;
  }

  @override
  bool shouldReclip(_WobbleClipper old) =>
      old.center != center || old.vibrate != vibrate || old.curve != curve;
}

class _Particle {
  const _Particle(this.angle, this.distance, this.speed, this.size, this.colorIndex, this.trail);
  final double angle, distance, speed, size;
  final int colorIndex;
  final int trail;
}

List<_Particle> _buildParticles() {
  final rnd = math.Random(7);
  return List<_Particle>.generate(_particleCount, (int _) {
    return _Particle(
      rnd.nextDouble() * _twoPi,
      rnd.nextDouble(),
      0.15 + rnd.nextDouble() * 0.6,
      (1.5 + rnd.nextDouble() * 4) * _px,
      rnd.nextInt(1 << 16),
      3 + rnd.nextInt(3),
    );
  });
}

/// Spark colours: the caller's list, or shades of [base] plus a white one.
List<Color> _paletteFor(Color? base, List<Color>? custom) {
  if (custom != null && custom.isNotEmpty) return List<Color>.of(custom);
  final c = base ?? const Color(0xFFFFFFFF);
  const white = Color(0xFFFFFFFF), black = Color(0xFF000000);
  return <Color>[
    c,
    Color.lerp(c, black, 0.25)!,
    Color.lerp(c, white, 0.25)!,
    Color.lerp(c, white, 0.5)!,
    white,
    Color.lerp(c, black, 0.5)!,
    c,
  ];
}

class _RiftPainter extends CustomPainter {
  _RiftPainter({
    required this.controller,
    required this.durationMs,
    required this.tap,
    required this.color,
    required this.curve,
    required this.sparkColors,
    required this.glow,
    required this.sparks,
    required this.frame,
    required this.darkness,
    required this.frameColor,
    required this.shake,
    required this.lightning,
    required this.vibrate,
    required this.particles,
  }) : super(repaint: controller);

  final AnimationController controller;
  final int durationMs;
  final Offset tap;
  final Color color;
  final Curve curve;
  final List<Color> sparkColors;
  final bool glow, sparks, frame, darkness;
  final Color frameColor;
  final double shake;
  final bool lightning;
  final bool vibrate;
  final List<_Particle> particles;

  double get _v => vibrate ? 1.0 : 0.0;
  double _flicker(double time) => vibrate ? 0.7 + math.sin(time * 8) * 0.3 : 1.0;

  // Reused between frames: nothing below allocates a Path or Paint per frame
  // except the two gradient shaders.
  final Path _main = Path(), _inner = Path();
  final Path _bolt = Path(), _branch = Path(), _sub = Path();
  final Paint _fill = Paint();
  final Paint _glow = Paint();
  final Paint _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final raw = controller.value;
    final progress = curve.transform(raw);
    final time = raw * durationMs / 2000 * _twoPi;
    final radius = _maxReveal(tap, size) * progress;

    if (darkness) _darkness(canvas, size, progress);
    if (glow) _glowRings(canvas, radius, progress, time);
    _edgeRings(canvas, radius, progress, time);
    if (sparks) _sparks(canvas, radius, progress, time);
    if (lightning) _bolts(canvas, radius, progress, time);
    if (frame) _frame(canvas, size, progress, time);
  }

  void _darkness(Canvas canvas, Size size, double progress) {
    if (progress >= 0.85) return;
    _fill
      ..shader = null
      ..color = Color.fromRGBO(0, 0, 0, _a(0.7 * (1 - progress)));
    canvas.drawRect(Offset.zero & size, _fill);
  }

  void _glowRings(Canvas canvas, double radius, double progress, double time) {
    final flicker = _flicker(time);
    final mid = Color.from(
      alpha: 1,
      red: color.r * 0.8,
      green: color.g * 0.6,
      blue: color.b * 0.6,
    );
    final dark = Color.from(
      alpha: 1,
      red: color.r * 0.3,
      green: color.g * 0.1,
      blue: color.b * 0.1,
    );
    const clear = Color(0x00000000);

    final inner = math.max(0.1, radius * 1.2);
    _glow.shader = ui.Gradient.radial(tap, inner, <Color>[
      clear,
      color.withValues(alpha: 0),
      color.withValues(alpha: _a(0.9 * flicker * (1 - progress * 0.6))),
      mid.withValues(alpha: _a(0.6 * flicker * (1 - progress * 0.6))),
      dark.withValues(alpha: _a(0.3 * (1 - progress))),
      clear,
    ], const <double>[0, 0.6, 0.78, 0.9, 0.97, 1]);
    canvas.drawCircle(tap, inner, _glow);

    final outer = math.max(0.1, radius * 1.6);
    _glow.shader = ui.Gradient.radial(tap, outer, <Color>[
      clear,
      clear,
      mid.withValues(alpha: _a(0.3 * flicker * (1 - progress))),
      dark.withValues(alpha: _a(0.15 * (1 - progress))),
      clear,
    ], const <double>[0, 0.55, 0.78, 0.92, 1]);
    canvas.drawCircle(tap, outer, _glow);
  }

  void _edgeRings(Canvas canvas, double radius, double progress, double time) {
    final flicker = _flicker(time);

    _fillWobblyPath(_main, tap, radius, time, _v);
    _stroke
      ..strokeWidth = 6 * _px
      ..color = color.withValues(alpha: _a(flicker * (1 - progress * 0.4)));
    canvas.drawPath(_main, _stroke);

    _fillWobblyPath(_inner, tap, radius * 0.94, time * 1.3 + 1, 1.5 * _v);
    _stroke
      ..strokeWidth = 3 * _px
      ..color = color.withValues(alpha: _a(0.6 * flicker * (1 - progress)));
    canvas.drawPath(_inner, _stroke);

    _fillWobblyPath(_inner, tap, radius * 1.06, time * 1.8 + 0.5, 0.8 * _v);
    _stroke
      ..strokeWidth = 2.5 * _px
      ..color = color.withValues(alpha: _a(0.5 * flicker * (1 - progress)));
    canvas.drawPath(_inner, _stroke);
  }

  void _sparks(Canvas canvas, double radius, double progress, double time) {
    if (progress >= 0.9) return;
    final inv = 1 - progress;
    _fill.shader = null;

    for (final p in particles) {
      final particleRadius = radius * (1.4 + p.distance * 0.6);
      final raw = ((time * p.speed + p.angle) % _twoPi) / _twoPi;
      final dist = particleRadius * (1 - raw);
      if (dist <= radius * 0.1) continue;

      final baseAngle = p.angle + time * 0.5;
      final baseAlpha = (1 - raw) * inv * 0.7;
      final trail = math.min(p.trail, 3);

      for (var t = 0; t < trail; t++) {
        final tp = raw - t * 0.04;
        if (tp < 0) break;
        final d = particleRadius * (1 - tp);
        final spiral = baseAngle + tp * 2;
        _fill.color = sparkColors[p.colorIndex % sparkColors.length].withValues(alpha: _a(baseAlpha * (1 - t * 0.35)));
        canvas.drawCircle(
          Offset(tap.dx + math.cos(spiral) * d, tap.dy + math.sin(spiral) * d),
          p.size * (1 - t * 0.25),
          _fill,
        );
      }
    }
  }

  void _bolts(Canvas canvas, double radius, double progress, double time) {
    if (progress >= 0.75) return;
    final inv = 1 - progress;

    for (var i = 0; i < 12; i++) {
      final flicker = math.sin(time * 7 + i * 2.1);
      if (flicker < -0.2) continue;

      final boltAngle = i / 12 * _twoPi + time * 0.6;
      final startR = radius * 0.99;
      var bx = tap.dx + math.cos(boltAngle) * startR;
      var by = tap.dy + math.sin(boltAngle) * startR;

      _bolt
        ..reset()
        ..moveTo(bx, by);
      final segments = 16 + (math.sin(time + i) * 5).toInt();
      for (var seg = 1; seg <= segments; seg++) {
        final a = boltAngle + math.sin(time * 3 + seg * 1.7 + i * 0.9) * 1.2;
        final len = (50 + math.sin(time * 4 + seg * 2.3) * 25) * _px;
        bx += math.cos(a) * len;
        by += math.sin(a) * len;
        _bolt.lineTo(bx, by);
      }
      _stroke
        ..strokeWidth = 4.5 * _px
        ..color = color.withValues(alpha: _a(0.9 * inv * (0.5 + flicker * 0.5)));
      canvas.drawPath(_bolt, _stroke);

      if (flicker > 0.1) _branchOff(canvas, boltAngle, startR, time, inv, flicker);
    }
  }

  void _branchOff(
      Canvas canvas,
      double boltAngle,
      double startR,
      double time,
      double inv,
      double flicker,
      ) {
    final mx = tap.dx +
        math.cos(boltAngle) * startR +
        math.cos(boltAngle + 0.3) * 80 * _px;
    final my = tap.dy +
        math.sin(boltAngle) * startR +
        math.sin(boltAngle + 0.3) * 80 * _px;

    _branch
      ..reset()
      ..moveTo(mx, my);
    var bx = mx, by = my;
    for (var s = 1; s <= 8; s++) {
      final a = boltAngle + math.sin(time * 5 + s) * 1.4 + 0.5;
      final len = (35 + math.sin(time * 3 + s * 1.5) * 18) * _px;
      bx += math.cos(a) * len;
      by += math.sin(a) * len;
      _branch.lineTo(bx, by);
    }
    _stroke
      ..strokeWidth = 3 * _px
      ..color = color.withValues(alpha: _a(0.7 * inv));
    canvas.drawPath(_branch, _stroke);

    if (flicker > 0.3) {
      _sub
        ..reset()
        ..moveTo(bx, by);
      var sx = bx, sy = by;
      for (var s = 1; s <= 6; s++) {
        final a = boltAngle + math.sin(time * 6 + s * 2) * 1.5 + 1;
        sx += math.cos(a) * 30 * _px;
        sy += math.sin(a) * 30 * _px;
        _sub.lineTo(sx, sy);
      }
      _stroke
        ..strokeWidth = 2 * _px
        ..color = color.withValues(alpha: _a(0.5 * inv));
      canvas.drawPath(_sub, _stroke);
    }
  }

  void _frame(Canvas canvas, Size size, double progress, double time) {
    final intensity = _a(progress < 0.3
        ? progress / 0.3
        : progress < 0.7
        ? 1.0
        : (1 - progress) / 0.3);
    if (intensity <= 0) return;

    final flicker = vibrate ? 0.6 + math.sin(time * 9) * 0.4 : 1.0;
    final jx = math.sin(time * 23) * shake * 0.6 * intensity * _v;
    final jy = math.cos(time * 19) * shake * 0.6 * intensity * _v;
    final inset = 14 * _px;
    final rect = Rect.fromLTWH(
      inset + jx,
      inset + jy,
      size.width - inset * 2,
      size.height - inset * 2,
    );
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(28 * _px));
    final highlight = Color.lerp(frameColor, const Color(0xFFFFFFFF), 0.6)!;

    _stroke
      ..strokeWidth = 30 * _px
      ..color = frameColor.withValues(alpha: _a(0.22 * intensity * flicker));
    canvas.drawRRect(rrect, _stroke);
    _stroke
      ..strokeWidth = 6 * _px
      ..color = color.withValues(alpha: _a(0.9 * intensity * flicker));
    canvas.drawRRect(rrect, _stroke);
    _stroke
      ..strokeWidth = 2 * _px
      ..color = highlight.withValues(alpha: _a(0.5 * intensity * flicker));
    canvas.drawRRect(rrect.deflate(4 * _px), _stroke);
  }

  @override
  bool shouldRepaint(_RiftPainter old) =>
      old.tap != tap ||
          old.color != color ||
          old.curve != curve ||
          !identical(old.sparkColors, sparkColors) ||
          old.glow != glow ||
          old.sparks != sparks ||
          old.frame != frame ||
          old.darkness != darkness ||
          old.frameColor != frameColor ||
          old.shake != shake ||
          old.lightning != lightning ||
          old.vibrate != vibrate;
}