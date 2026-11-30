import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../core/capture.dart';
import '../core/mesh.dart';
import 'shard_geometry.dart';
import 'shard_painter.dart';

/// Drives and observes a [GlassShatter].
class GlassShatterController extends ChangeNotifier {
  _GlassShatterState? _state;
  bool _active = false;

  /// A shatter is in progress (capturing or flying).
  bool get isShattering => _active;

  /// Smashes the child at [at] (in the widget's own coordinates; defaults to
  /// the centre). [onComplete] runs when the last shard is gone, in the same
  /// frame the child comes back, so you can swap the content there.
  void shatter({Offset? at, VoidCallback? onComplete}) => _state?._shatter(at: at, onComplete: onComplete);

  void _setActive(bool value) {
    if (_active == value) return;
    _active = value;
    notifyListeners();
  }
}

/// Smashes [child] into glass shards that fly out from an impact point.
///
/// The child is captured into a texture at the moment of impact, so the shards
/// show exactly what was on screen. A crack propagates outward: shards near the
/// hit launch first and fastest. When the last shard is gone the child
/// reappears.
///
/// How it stays smooth: the shards are one `drawVertices` call with the
/// captured image as texture, instead of a clip and image draw per shard, and
/// the whole motion is a pure function of one animation value.
///
/// Needs bounded constraints. Platform views (maps, WebViews) cannot be
/// captured.
class GlassShatter extends StatefulWidget {
  /// Creates a shatter wrapper around [child].
  const GlassShatter({
    super.key,
    required this.child,
    this.controller,
    this.tapToShatter = false,
    this.duration = const Duration(milliseconds: 1500),
    this.onShattered,
  });

  /// The content to smash.
  final Widget child;

  /// Optional controller to trigger from code and observe.
  final GlassShatterController? controller;

  /// Shatter on tap, at the tapped point.
  final bool tapToShatter;

  /// How long the whole shatter lasts.
  final Duration duration;

  /// Called when every shard has gone and the child is back.
  final VoidCallback? onShattered;

  @override
  State<GlassShatter> createState() => _GlassShatterState();
}

class _GlassShatterState extends State<GlassShatter> with SingleTickerProviderStateMixin {
  final GlobalKey _boundary = GlobalKey();
  late final AnimationController _anim = AnimationController(vsync: this, duration: widget.duration);

  ui.Image? _image;
  ShardSet? _shards;
  Paint? _paint;
  Float32List? _texture;
  bool _busy = false;
  bool _showing = false;
  int _seed = 1;

  int? _pointer;
  double _travel = 0;

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
  }

  @override
  void didUpdateWidget(GlassShatter old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      if (old.controller?._state == this) old.controller?._state = null;
      widget.controller?._state = this;
    }
    _anim.duration = widget.duration;
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) widget.controller?._state = null;
    _anim.dispose();
    _image?.dispose();
    super.dispose();
  }

  Future<void> _shatter({Offset? at, VoidCallback? onComplete}) async {
    if (_busy || !mounted) return;
    final size = context.size;
    if (size == null || size.isEmpty) return;
    _busy = true;
    widget.controller?._setActive(true);

    final ratio = captureRatio(MediaQuery.devicePixelRatioOf(context));
    final image = await captureBoundary(_boundary, pixelRatio: ratio);
    if (!mounted) {
      image?.dispose();
      return;
    }
    if (image == null) {
      _busy = false;
      widget.controller?._setActive(false);
      return;
    }

    final impact = at ?? size.center(Offset.zero);
    _image?.dispose();
    _image = image;
    _paint = texturePaint(image);
    _seed = (DateTime.now().microsecondsSinceEpoch & 0xFFFFFF) + 1;
    final shards = ShardSet.generate(width: size.width, height: size.height, impact: impact, seed: _seed);
    _shards = shards;
    _texture = shards.textureCoordinates(image.width / size.width, image.height / size.height);
    setState(() => _showing = true);

    await _anim.forward(from: 0);
    if (!mounted) return;

    onComplete?.call();
    widget.onShattered?.call();
    _image?.dispose();
    _image = null;
    _shards = null;
    _paint = null;
    _texture = null;
    _busy = false;
    setState(() => _showing = false);
    widget.controller?._setActive(false);
  }

  void _onDown(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _travel = 0;
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer == _pointer) _travel += e.delta.distance;
  }

  void _onUp(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (widget.tapToShatter && _travel < kTouchSlop) {
      unawaited(_shatter(at: e.localPosition));
    }
  }

  void _onCancel(PointerCancelEvent e) {
    if (e.pointer == _pointer) _pointer = null;
  }

  @override
  Widget build(BuildContext context) {
    final shards = _shards, paint = _paint, texture = _texture;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onCancel,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: <Widget>[
          IgnorePointer(
            ignoring: _showing,
            child: Opacity(
              opacity: _showing ? 0 : 1,
              child: RepaintBoundary(key: _boundary, child: widget.child),
            ),
          ),
          if (_showing && shards != null && paint != null && texture != null)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: ShardPainter(shards: shards, texPaint: paint, texture: texture, progress: _anim),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
