import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import '../core/frame_loop.dart';
import 'tilt_source.dart';

/// Raises and flattens every [Lifted] inside a [DioramaHost].
class DioramaController {
  _DioramaHostState? _state;

  /// Every lift rises on a spring.
  void raise() => _state?._animateRise(1);

  /// Every lift settles back flat.
  void flatten() => _state?._animateRise(0);

  /// Toggles between raised and flat.
  void toggle() {
    final s = _state;
    if (s == null) return;
    s._animateRise(s._rise.value > 0.5 ? 0 : 1);
  }
}

/// Hosts a paper diorama: provides the eye position that every [Lifted]
/// descendant reacts to.
///
/// The eye follows [tilt] (a gyroscope, typically) and, when [dragToTilt] is
/// on, a finger drag anywhere on the host. The host only *listens* to
/// pointers, so children still scroll and click normally (the scene tilts a
/// little while you scroll; that is by design).
///
/// No frame callback runs while the phone is still and nobody is dragging.
class DioramaHost extends StatefulWidget {
  /// Creates a diorama host.
  const DioramaHost({
    super.key,
    required this.child,
    this.tilt,
    this.controller,
    this.dragToTilt = true,
    this.initiallyRaised = true,
    this.maxEye = 0.38,
  });

  /// The scene.
  final Widget child;

  /// Optional sensor source. Started and stopped with this widget.
  final TiltSource? tilt;

  /// Optional controller for `raise()` / `flatten()`.
  final DioramaController? controller;

  /// Let a finger drag tilt the scene (useful on emulators and on devices
  /// without a gyroscope).
  final bool dragToTilt;

  /// Whether the lifts start raised.
  final bool initiallyRaised;

  /// Eye is clamped to `±maxEye` on each axis.
  final double maxEye;

  @override
  State<DioramaHost> createState() => _DioramaHostState();
}

class _DioramaHostState extends State<DioramaHost>
    with TickerProviderStateMixin {
  static final SpringDescription _riseSpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 110, ratio: 0.78);
  static const double _dragGain = 0.9;
  static const double _dragReturnRate = 3.5;
  static const double _dragFollowRate = 7.0;

  final ValueNotifier<Offset> _eye = ValueNotifier<Offset>(Offset.zero);
  late final AnimationController _rise = AnimationController.unbounded(
    vsync: this,
    value: widget.initiallyRaised ? 1 : 0,
  );
  late final FrameLoop _loop = FrameLoop(this, _onStep);

  Offset _drag = Offset.zero; // smoothed
  Offset _dragTarget = Offset.zero;
  Offset _dragTargetAtDown = Offset.zero;
  Offset _downPosition = Offset.zero;
  bool _dragging = false;
  int? _pointer;

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
    _attachTilt(widget.tilt);
  }

  @override
  void didUpdateWidget(DioramaHost old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      if (old.controller?._state == this) old.controller?._state = null;
      widget.controller?._state = this;
    }
    if (old.tilt != widget.tilt) {
      _detachTilt(old.tilt);
      _attachTilt(widget.tilt);
    }
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) widget.controller?._state = null;
    _detachTilt(widget.tilt);
    _loop.dispose();
    _rise.dispose();
    _eye.dispose();
    super.dispose();
  }

  void _attachTilt(TiltSource? tilt) {
    if (tilt == null) return;
    tilt.eye.addListener(_publish);
    tilt.start();
  }

  void _detachTilt(TiltSource? tilt) {
    if (tilt == null) return;
    tilt.eye.removeListener(_publish);
    tilt.stop();
  }

  void _animateRise(double to) {
    _rise.animateWith(SpringSimulation(_riseSpring, _rise.value, to, _rise.velocity));
  }

  double _clamp(double v) =>
      math.max(-widget.maxEye, math.min(widget.maxEye, v));

  void _publish() {
    final tilt = widget.tilt?.eye.value ?? Offset.zero;
    final sum = tilt + _drag;
    _eye.value = Offset(_clamp(sum.dx), _clamp(sum.dy));
  }

  void _onStep(double dt) {
    if (!_dragging) _dragTarget *= math.exp(-dt * _dragReturnRate);
    final follow = 1 - math.exp(-dt * _dragFollowRate);
    _drag += (_dragTarget - _drag) * follow;
    if (!_dragging && _drag.distance < 0.0005 && _dragTarget.distance < 0.0005) {
      _drag = Offset.zero;
      _dragTarget = Offset.zero;
      _publish();
      _loop.stop(); // settled: sleep until the next drag
      return;
    }
    _publish();
  }

  void _onDown(PointerDownEvent e) {
    if (!widget.dragToTilt || _pointer != null) return;
    _pointer = e.pointer;
    _downPosition = e.localPosition;
    _dragTargetAtDown = _dragTarget;
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    final size = context.size;
    if (size == null || size.isEmpty) return;
    final delta = e.localPosition - _downPosition;
    if (!_dragging && delta.distance > kTouchSlop) {
      _dragging = true;
      _loop.start();
    }
    if (_dragging) {
      _dragTarget = _dragTargetAtDown +
          Offset(delta.dx / size.width, delta.dy / size.width) * _dragGain;
    }
  }

  void _onUp(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_dragging) {
      _dragging = false;
      _loop.start(); // let the eye ease back
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
      child: DioramaScope(eye: _eye, rise: _rise, child: widget.child),
    );
  }
}

/// Shares the eye position and lift amount with [Lifted] descendants.
class DioramaScope extends InheritedWidget {
  /// Creates a scope. Normally created by [DioramaHost].
  const DioramaScope({
    super.key,
    required this.eye,
    required this.rise,
    required super.child,
  });

  /// Eye position.
  final ValueListenable<Offset> eye;

  /// Lift multiplier (1 = fully raised, 0 = flat; the spring may overshoot).
  final ValueListenable<double> rise;

  /// The nearest scope, or null if there is no [DioramaHost] above.
  static DioramaScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DioramaScope>();

  @override
  bool updateShouldNotify(DioramaScope old) =>
      eye != old.eye || rise != old.rise;
}

const double _parallax = 1.2;
const double _lightX = 0.3;
const double _lightY = 0.85;
const double _shadowAlpha = 0.75;
const int _edgeTones = 4;
const double _edgeStep = 1.5; // logical px between rings
const int _maxSlices = 32;

/// Lifts [child] [depth] logical pixels above whatever it sits on.
///
/// With a [shape] the element becomes a solid sheet of card: it slides over
/// its own soft shadow and shows a cut edge on the side you look from.
/// Without one it only floats (good for text).
///
/// Lifts nest: a child's depth is measured from its parent, so what reads as
/// depth is the *difference* between neighbours. Steps of 6-10 between layers
/// look like stacked paper; past ~45 the top layer starts to swim.
///
/// The child is *moved*, not copied, so it stays fully live. The move is a
/// compositing transform: tilting never rebuilds, relayouts or repaints it.
///
/// Parents still clip: a lifted element inside a clipping or scrolling parent
/// is cut at that parent's bounds, together with its shadow and edge.
///
/// Outside a [DioramaHost] this is just [child].
class Lifted extends StatefulWidget {
  /// Creates a lifted element.
  const Lifted({
    super.key,
    required this.depth,
    required this.child,
    this.shape,
    this.edge = const Color(0xFF1E1E26),
    this.shadowColor = const Color(0xFF000000),
  });

  /// Height above the surface, in logical pixels.
  final double depth;

  /// The element's visible outline. Should match what you draw.
  final ShapeBorder? shape;

  /// Colour of the cut edge (darker at the base, lighter on top).
  final Color edge;

  /// Colour of the cast shadow.
  final Color shadowColor;

  /// The lifted content.
  final Widget child;

  @override
  State<Lifted> createState() => _LiftedState();
}

class _LiftedState extends State<Lifted> {
  final _EdgeCache _cache = _EdgeCache();
  final _ShadowCache _shadowCache = _ShadowCache();

  @override
  void dispose() {
    _cache.dispose();
    _shadowCache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = DioramaScope.maybeOf(context);
    if (scope == null) return widget.child;

    final depth = widget.depth;
    final moving = AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[scope.eye, scope.rise]),
      child: RepaintBoundary(child: widget.child),
      builder: (BuildContext context, Widget? child) {
        final e = scope.eye.value;
        final k = -depth * _parallax * scope.rise.value;
        return Transform.translate(offset: Offset(e.dx * k, e.dy * k), child: child);
      },
    );

    final shape = widget.shape;
    if (shape == null) return moving;

    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _ShadowPainter(
                shape: shape,
                depth: depth,
                color: widget.shadowColor,
                rise: scope.rise,
                cache: _shadowCache,
                devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _EdgePainter(
                shape: shape,
                depth: depth,
                edge: widget.edge,
                eye: scope.eye,
                rise: scope.rise,
                cache: _cache,
                devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
              ),
            ),
          ),
        ),
        moving,
      ],
    );
  }
}

/// The blurred shadow, rasterised once. Per frame it is only an image draw
/// whose alpha is the paint colour: no Opacity layer, which Impeller cannot
/// fold into mask-filtered content (it logs "SetInheritedOpacity" errors).
class _ShadowCache {
  ui.Image? image;
  double pad = 0;
  double ratio = 1;
  Size _size = Size.zero;
  ShapeBorder? _shape;
  Color? _color;
  double _depth = -1;

  void dispose() {
    image?.dispose();
    image = null;
  }

  ui.Image ensure(ShapeBorder shape, Size size, double depth, Color color, double dpr) {
    final r = math.min(dpr, 2.0);
    final existing = image;
    if (existing != null &&
        _size == size &&
        _shape == shape &&
        _depth == depth &&
        _color == color &&
        ratio == r) {
      return existing;
    }
    dispose();
    _size = size;
    _shape = shape;
    _depth = depth;
    _color = color;
    ratio = r;
    final sigma = depth * 0.35 + 2.0;
    pad = sigma * 3;
    final w = math.max(1, ((size.width + pad * 2) * r).ceil());
    final h = math.max(1, ((size.height + pad * 2) * r).ceil());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(r)
      ..translate(pad, pad);
    // Opaque colour here; alpha is applied when the image is drawn.
    canvas.drawPath(
      shape.getOuterPath(Offset.zero & size),
      Paint()
        ..color = color.withValues(alpha: 1)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
    );
    final picture = recorder.endRecording();
    final img = picture.toImageSync(w, h);
    picture.dispose();
    image = img;
    return img;
  }
}

class _ShadowPainter extends CustomPainter {
  _ShadowPainter({
    required this.shape,
    required this.depth,
    required this.color,
    required this.rise,
    required this.cache,
    required this.devicePixelRatio,
  }) : super(repaint: rise);

  final ShapeBorder shape;
  final double depth;
  final Color color;
  final ValueListenable<double> rise;
  final _ShadowCache cache;
  final double devicePixelRatio;

  static final Paint _paint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rise.value;
    final alpha = math.max(0.0, math.min(1.0, r * _shadowAlpha)) * color.a;
    if (alpha <= 0.004 || size.isEmpty) return;
    final image = cache.ensure(shape, size, depth, color, devicePixelRatio);
    _paint.color = Color.fromRGBO(255, 255, 255, alpha);
    final pad = cache.pad;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(
        depth * _lightX * r - pad,
        depth * _lightY * r - pad,
        size.width + pad * 2,
        size.height + pad * 2,
      ),
      _paint,
    );
  }

  @override
  bool shouldRepaint(_ShadowPainter old) =>
      old.shape != shape ||
      old.depth != depth ||
      old.color != color ||
      old.devicePixelRatio != devicePixelRatio;
}

/// A few tonal rings of the outline, rasterised once into images, so a frame
/// only places images and never strokes a path again.
class _EdgeCache {
  List<ui.Image>? _tones;
  Size _size = Size.zero;
  ShapeBorder? _shape;
  Color? _edge;
  double _ratio = 1;

  void dispose() {
    final tones = _tones;
    if (tones != null) {
      for (final image in tones) {
        image.dispose();
      }
    }
    _tones = null;
  }

  List<ui.Image> ensure(
    ShapeBorder shape,
    Size size,
    Color edge,
    double devicePixelRatio,
  ) {
    final existing = _tones;
    if (existing != null &&
        _size == size &&
        _shape == shape &&
        _edge == edge &&
        _ratio == math.min(devicePixelRatio, 2.0)) {
      return existing;
    }
    dispose();
    _size = size;
    _shape = shape;
    _edge = edge;
    _ratio = math.min(devicePixelRatio, 2.0);

    final w = math.max(1, (size.width * _ratio).ceil());
    final h = math.max(1, (size.height * _ratio).ceil());
    // Inset outline stroked 2 steps wide: its outer edge lands on the shape.
    final inner = shape.getOuterPath(Rect.fromLTWH(
      _edgeStep,
      _edgeStep,
      math.max(1.0, size.width - _edgeStep * 2),
      math.max(1.0, size.height - _edgeStep * 2),
    ));
    final dark = Color.lerp(edge, const Color(0xFF000000), 0.45)!;
    final light = Color.lerp(edge, const Color(0xFFFFFFFF), 0.18)!;

    final tones = <ui.Image>[];
    for (var i = 0; i < _edgeTones; i++) {
      final t = i / (_edgeTones - 1);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.scale(_ratio);
      canvas.drawPath(
        inner,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _edgeStep * 2
          ..strokeJoin = StrokeJoin.round
          ..color = Color.lerp(dark, light, t)!,
      );
      final picture = recorder.endRecording();
      tones.add(picture.toImageSync(w, h));
      picture.dispose();
    }
    _tones = tones;
    return tones;
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter({
    required this.shape,
    required this.depth,
    required this.edge,
    required this.eye,
    required this.rise,
    required this.cache,
    required this.devicePixelRatio,
  }) : super(repaint: Listenable.merge(<Listenable>[eye, rise]));

  final ShapeBorder shape;
  final double depth;
  final Color edge;
  final ValueListenable<Offset> eye;
  final ValueListenable<double> rise;
  final _EdgeCache cache;
  final double devicePixelRatio;

  static final Paint _paint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    final e = eye.value;
    final k = -depth * _parallax * rise.value;
    final dx = e.dx * k, dy = e.dy * k;
    final reach = math.max(dx.abs(), dy.abs());
    if (reach < 0.5 || size.isEmpty) return;

    final tones = cache.ensure(shape, size, edge, devicePixelRatio);
    final slices = math.min(_maxSlices, math.max(1, (reach / _edgeStep).ceil()));
    for (var s = 0; s <= slices; s++) {
      final t = s / slices;
      final image = tones[(t * (_edgeTones - 1)).round()];
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(dx * t, dy * t, size.width, size.height),
        _paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) =>
      old.shape != shape ||
      old.depth != depth ||
      old.edge != edge ||
      old.devicePixelRatio != devicePixelRatio;
}
