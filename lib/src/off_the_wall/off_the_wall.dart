import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../core/capture.dart';
import '../core/frame_loop.dart';
import '../core/mesh.dart';
import '../glass_shatter/dust_painter.dart';
import '../glass_shatter/shard_geometry.dart';
import '../glass_shatter/shard_painter.dart';
import 'cloth_sheet.dart';

/// Drives and observes an [OffTheWall].
///
/// Listeners are notified when [awake], [pinned] or [dismissed] change.
class OffTheWallController extends ChangeNotifier {
  _OffTheWallState? _state;
  bool _awake = false;
  bool _pinned = true;
  bool _dismissed = false;

  /// The simulation is running (the content has been captured and is hidden).
  bool get awake => _awake;

  /// At least one nail still holds.
  bool get pinned => _pinned;

  /// The sheet has left the screen.
  bool get dismissed => _dismissed;

  /// Springs the sheet back to its flat shape now, and hands the screen back
  /// to the live widget once it has arrived.
  void restore() => _state?._beginRestore();

  /// Pulls every nail at once.
  void drop() => _state?._drop();

  /// Nails the sheet back up, flat, with the simulation off and the content
  /// live and interactive again.
  void reset() => _state?._reset();

  void _update({bool? awake, bool? pinned, bool? dismissed}) {
    final changed =
        (awake != null && awake != _awake) ||
        (pinned != null && pinned != _pinned) ||
        (dismissed != null && dismissed != _dismissed);
    _awake = awake ?? _awake;
    _pinned = pinned ?? _pinned;
    _dismissed = dismissed ?? _dismissed;
    if (changed) notifyListeners();
  }
}

/// How a torn-off piece breaks up (see [OffTheWall.shatterOnDismiss]).
enum ShatterStyle {
  /// Glass shards that tumble and fall.
  glass,

  /// A fine grid of specks that blow away one after another, spreading from
  /// where you tore it, like a disintegration.
  dust,
}

/// Turns [child] into a sheet of fabric nailed to the wall.
///
/// Until the first drag it is an ordinary widget: live, interactive, nothing
/// simulated and no frame callback. On the first drag the content is captured
/// into a texture and a ~1000 node mass-spring cloth takes over. Pull hard
/// enough and the nails tear out one by one.
///
/// Needs bounded constraints (wrap it in `SizedBox`, `Expanded`, ...).
///
/// Things to know:
/// * The texture is captured once per touch. While the cloth moves the pixels
///   are frozen: a running timer or a late-loading image stops on that frame.
/// * A drag over a scrollable inside [child] scrolls *and* grabs the cloth.
/// * It hangs from the top edge.
class OffTheWall extends StatefulWidget {
  /// Creates a cloth wrapper around [child].
  const OffTheWall({
    super.key,
    required this.child,
    this.controller,
    this.columns = 22,
    this.wind = 1.0,
    this.tearAt = 1.45,
    this.onDismissed,
    this.popOnDismiss = false,
    this.rehangDelay = const Duration(milliseconds: 700),
    this.tearable = true,
    this.pin = ClothEdge.top,
    this.grabRadius = 0.35,
    this.dragAxis,
    this.enabled = true,
    this.restore = true,
    this.restoreDelay = const Duration(milliseconds: 400),
    this.tearPull = 0.3,
    this.removeOnDismiss = false,
    this.removeDuration = const Duration(milliseconds: 260),
    this.removeAxis = Axis.vertical,
    this.onRemoved,
    this.shatterOnDismiss = false,
    this.shatterDelay = const Duration(milliseconds: 120),
    this.shatterDuration,
    this.dismissAt = 0.6,
    this.shatterStyle = ShatterStyle.glass,
  });

  /// The content that becomes fabric.
  final Widget child;

  /// Optional controller to `drop()` / `reset()` and observe state.
  final OffTheWallController? controller;

  /// Cells across; rows follow to keep cells square. Past ~30 buys detail
  /// nobody sees.
  final int columns;

  /// Ambient breeze multiplier. `0` holds the cloth perfectly still.
  final double wind;

  /// How far a nailed spring may stretch (in cell heights) before that nail
  /// pulls out. `0` disables tearing. Below ~1.2 the screen comes off by
  /// accident; above ~1.6 nobody gets it off.
  final double tearAt;

  /// Called once, when the sheet has fallen past the bottom edge.
  final VoidCallback? onDismissed;

  /// What happens once the sheet has fallen off the screen.
  ///
  /// * `true`: the surrounding route is popped (`Navigator.maybePop`), as if
  ///   the user meant to leave the page.
  /// * `false` (default): the user is just playing; the sheet is nailed back
  ///   up after [rehangDelay] and works again.
  final bool popOnDismiss;

  /// Pause before the sheet re-hangs when [popOnDismiss] is `false`.
  final Duration rehangDelay;

  /// `true` (default): hanging cloth. Pull hard and nails tear out, the
  /// sheet falls off.
  ///
  /// `false`: an elastic sheet whose nailed edge is stuck for good. Drag it
  /// anywhere just for fun; it stretches, then wobbles back. Nothing drops.
  /// ([tearAt], [wind], [popOnDismiss] and `drop()` do nothing.)
  final bool tearable;

  /// Which edge is nailed. Use [ClothEdge.left] for a row you pull sideways.
  final ClothEdge pin;

  /// Size of the finger's grip as a fraction of the width: small bulges just
  /// under the finger, large (1.0+) moves nearly the whole sheet.
  final double grabRadius;

  /// Only start a pull when the first movement is mostly along this axis.
  /// Set [Axis.horizontal] on rows inside a vertical list so scrolling and
  /// pulling do not fight. `null` pulls in any direction.
  final Axis? dragAxis;

  /// After the user lets go, spring the cloth back to its flat shape and give
  /// the screen back to the live widget (clickable, scrollable, everything).
  ///
  /// With `false` the cloth stays where physics left it (hanging, stretched)
  /// until `controller.restore()` or `controller.reset()`; and a sheet that
  /// fell off stays gone. Elastic sheets (`tearable: false`) always return.
  final bool restore;

  /// How long the cloth hangs after release before [restore] eases it home
  /// (gravity fades out and the home pull fades in over about 0.4 s more).
  final Duration restoreDelay;

  /// How far the finger must pull the sheet away from its nailed edge before
  /// it starts to rip, as a fraction of the sheet's size in that direction
  /// (0.3 on a 358 dp wide row pulled sideways = 107 dp). Nails then let go,
  /// nearest the finger first, and all are gone after another half of that
  /// distance. `0` leaves only the physical [tearAt] rule.
  final double tearPull;

  /// When the sheet has been ripped off and has fallen away, collapse this
  /// widget's own space along [removeAxis] (a list row closes its gap) and
  /// then call [onRemoved]; the widget stays collapsed. Use it for delete
  /// gestures. Overrides [popOnDismiss] and re-hanging.
  final bool removeOnDismiss;

  /// Length of the collapse.
  final Duration removeDuration;

  /// Which size collapses: vertical for rows in a column or list, horizontal
  /// for items in a row.
  final Axis removeAxis;

  /// Called after the collapse finishes. Remove the item from your data here.
  final VoidCallback? onRemoved;

  /// Once every nail is torn and the piece is falling, break it into glass
  /// shards (the Glass Shatter effect) that tumble down and fade, instead of
  /// the whole sheet falling away. The shards start where the piece is, with
  /// the speed it had, and burst outward from where the finger last held it.
  /// Dismissal ([onDismissed], [removeOnDismiss], [popOnDismiss]) happens when
  /// the last shard is gone.
  final bool shatterOnDismiss;

  /// How long the torn piece falls intact before it shatters.
  final Duration shatterDelay;

  /// Length of the shatter. Shorter is faster. Defaults to 900 ms for
  /// [ShatterStyle.dust] and 1400 ms for [ShatterStyle.glass].
  final Duration? shatterDuration;

  /// How far through the shatter (0..1) the item counts as gone: dismissal
  /// ([onDismissed], the row's gap closing, the page pop) starts then, while
  /// the last specks are still fading, so the list reacts without waiting for
  /// invisible leftovers.
  final double dismissAt;

  /// [ShatterStyle.glass] or [ShatterStyle.dust].
  final ShatterStyle shatterStyle;

  /// `false` makes this wrapper inert (plain child, no capture).
  final bool enabled;

  @override
  State<OffTheWall> createState() => _OffTheWallState();
}

class _OffTheWallState extends State<OffTheWall> with TickerProviderStateMixin {
  final GlobalKey _boundary = GlobalKey();
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  late final FrameLoop _loop = FrameLoop(this, _onStep);

  ClothSheet? _sheet;
  ui.Image? _image;
  Paint? _paint;
  bool _capturing = false;
  bool _awake = false;
  bool _dismissed = false;

  late final AnimationController _collapse = AnimationController(
    vsync: this,
    duration: widget.removeDuration,
    value: 1,
  );
  late final Animation<double> _collapseCurve = CurvedAnimation(parent: _collapse, curve: Curves.easeInOutCubic);

  // Cross-fade from the settled cloth to the live widget (1 = all cloth).
  late final AnimationController _handoff = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
    value: 1,
  );
  late final AnimationController _shatter = AnimationController(vsync: this);
  ShardSet? _shards;
  Float32List? _shardTexture;
  DustSet? _dust;
  CustomPainter? _shatterPainter;
  Offset _shardShift = Offset.zero;
  Offset _shardCarry = Offset.zero;
  double _fallClock = -1;
  bool _shattering = false;
  bool _clothHidden = false;
  bool _handingOff = false;
  bool _removing = false;
  Timer? _restoreTimer;
  double _returnSeconds = 0;
  int? _pointer;
  double _travel = 0;
  Offset _travelVec = Offset.zero;
  bool _holding = false;

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
    _shatter.addListener(_onShatterTick);
  }

  void _onShatterTick() {
    if (_shattering && !_dismissed && _shatter.value >= widget.dismissAt) {
      _finishDismiss();
    }
  }

  double get _shatterSeconds =>
      (widget.shatterDuration ?? Duration(milliseconds: widget.shatterStyle == ShatterStyle.dust ? 900 : 1400))
          .inMicroseconds /
      1e6;

  @override
  void didUpdateWidget(OffTheWall old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      if (old.controller?._state == this) old.controller?._state = null;
      widget.controller?._state = this;
    }
    if (!_awake &&
        (old.columns != widget.columns ||
            old.pin != widget.pin ||
            old.tearable != widget.tearable ||
            old.grabRadius != widget.grabRadius)) {
      _sheet = null;
    }
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) widget.controller?._state = null;
    _restoreTimer?.cancel();
    _collapse.dispose();
    _handoff.dispose();
    _shatter.removeListener(_onShatterTick);
    _shatter.dispose();
    _loop.dispose();
    _image?.dispose();
    _tick.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    if (_capturing || _awake || !mounted) return;
    final size = context.size;
    if (size == null || size.isEmpty) return;
    _capturing = true;
    final ratio = captureRatio(MediaQuery.devicePixelRatioOf(context));
    final image = await captureBoundary(_boundary, pixelRatio: ratio);
    _capturing = false;
    if (!mounted || _awake || image == null) {
      image?.dispose();
      return;
    }
    _image?.dispose();
    _image = image;
    _paint = texturePaint(image);
  }

  ClothSheet _ensureSheet() {
    final size = context.size!;
    var sheet = _sheet;
    if (sheet == null || sheet.width != size.width || sheet.height != size.height) {
      sheet = ClothSheet(
        width: size.width,
        height: size.height,
        columns: widget.columns,
        pin: widget.pin,
        elastic: !widget.tearable,
        grabRadius: widget.grabRadius,
      );
      _sheet = sheet;
    }
    return sheet;
  }

  void _wake() {
    if (_awake) return;
    _ensureSheet();
    _awake = true;
    widget.controller?._update(awake: true);
    setState(() {});
    _loop.start();
  }

  void _drop() {
    unawaited(() async {
      if (_image == null) await _capture();
      if (!mounted || _image == null || _dismissed || !widget.tearable) return;
      _ensureSheet().unpin();
      _wake();
    }());
  }

  void _beginRestore() {
    _restoreTimer?.cancel();
    final sheet = _sheet;
    if (!_awake || sheet == null || _dismissed || sheet.isHeld) return;
    if (sheet.ripCommitted || !sheet.anyPinned || _shattering) return;
    _returnSeconds = 0;
    sheet.beginReturn();
  }

  void _scheduleRestore() {
    _restoreTimer?.cancel();
    if (!widget.tearable || !widget.restore) return;
    _restoreTimer = Timer(widget.restoreDelay, _beginRestore);
  }

  void _reset() {
    _restoreTimer?.cancel();
    _shatter.stop();
    _shards = null;
    _dust = null;
    _shatterPainter = null;
    _shardTexture = null;
    _shattering = false;
    _clothHidden = false;
    _fallClock = -1;
    _handoff.value = 1;
    _loop.stop();
    _sheet?.reset();
    _awake = false;
    _dismissed = false;
    _holding = false;
    _pointer = null;
    widget.controller?._update(awake: false, pinned: true, dismissed: false);
    if (mounted) setState(() {});
  }

  /// An elastic sheet that has come to rest hands the screen back to the live
  /// widget (interactive again, no simulation running).
  void _sleep() {
    if (_handingOff) return;
    // The cloth is flat and still, so it already looks like the live widget.
    // Show the live one underneath (interactive at once) and fade the cloth
    // out, so even a tiny texture difference never pops.
    _loop.stop();
    _holding = false;
    _handingOff = true;
    if (mounted) setState(() {});
    unawaited(
      _handoff.reverse(from: 1).whenComplete(() {
        if (!mounted) return;
        _sheet?.reset();
        _awake = false;
        _handingOff = false;
        _handoff.value = 1;
        widget.controller?._update(awake: false, pinned: true);
        setState(() {});
      }),
    );
  }

  void _startRemove() {
    if (!mounted) return;
    setState(() => _removing = true);
    _collapse.duration = widget.removeDuration;
    unawaited(
      _collapse.reverse().whenComplete(() {
        if (mounted) widget.onRemoved?.call();
      }),
    );
  }

  void _onStep(double dt) {
    final sheet = _sheet;
    if (sheet == null) return;
    sheet.step(dt, wind: widget.wind, tearAt: widget.tearAt, tearPull: widget.tearPull);
    if (sheet.isHeld) {
      _returnSeconds = 0;
    } else if (!widget.tearable || sheet.returning) {
      _returnSeconds += dt;
      if (sheet.atRest || _returnSeconds > 8) _sleep();
    }
    widget.controller?._update(pinned: sheet.anyPinned);
    _tick.value++;
    if (!sheet.anyPinned && _fallClock < 0) _fallClock = 0;
    if (_fallClock >= 0) _fallClock += dt;
    if (widget.shatterOnDismiss &&
        !_shattering &&
        !_dismissed &&
        _fallClock >= widget.shatterDelay.inMicroseconds / 1e6 &&
        !sheet.gone) {
      _startShatter(sheet);
    }
    if (sheet.gone && !_dismissed && !_shattering) {
      _loop.stop();
      _finishDismiss();
    }
  }

  void _finishDismiss() {
    if (_dismissed || !mounted) return;
    _dismissed = true;
    widget.controller?._update(dismissed: true);
    widget.onDismissed?.call();
    if (widget.removeOnDismiss) {
      _startRemove();
    } else if (widget.popOnDismiss) {
      unawaited(Navigator.of(context).maybePop());
    } else if (widget.restore) {
      unawaited(
        Future<void>.delayed(widget.rehangDelay, () {
          if (mounted && _dismissed) _reset();
        }),
      );
    }
  }

  void _startShatter(ClothSheet sheet) {
    final image = _image;
    final size = context.size;
    if (image == null || size == null || size.isEmpty) return;
    _shattering = true;
    final seed = (DateTime.now().microsecondsSinceEpoch & 0xFFFFFF) + 1;
    final sx = image.width / size.width, sy = image.height / size.height;
    if (widget.shatterStyle == ShatterStyle.dust) {
      // Blow away from the nailed edge (the way it was pulled), a little upward.
      final away = switch (widget.pin) {
        ClothEdge.left => const Offset(1, 0),
        ClothEdge.right => const Offset(-1, 0),
        ClothEdge.top => const Offset(0.25, 1),
        ClothEdge.bottom => const Offset(0.25, -1),
      };
      final dust = DustSet.generate(
        width: size.width,
        height: size.height,
        impact: sheet.lastGrab,
        wind: away * 0.8 + const Offset(0, -0.45),
        seed: seed,
      );
      _dust = dust;
      _shardTexture = dust.textureCoordinates(sx, sy);
    } else {
      final shards = ShardSet.generate(width: size.width, height: size.height, impact: sheet.lastGrab, seed: seed);
      _shards = shards;
      _shardTexture = shards.textureCoordinates(sx, sy);
    }
    _shardShift = sheet.meanShift;
    _shardCarry = sheet.meanVelocity;
    _shatter.duration = Duration(microseconds: (_shatterSeconds * 1e6).round());
    final tex = _shardTexture!;
    final paint = _paint;
    if (paint != null) {
      _shatterPainter = _dust != null
          ? DustPainter(
              dust: _dust!,
              texPaint: paint,
              texture: tex,
              progress: _shatter,
              shift: _shardShift,
              carry: _shardCarry,
              seconds: _shatterSeconds,
            )
          : ShardPainter(
              shards: _shards!,
              texPaint: paint,
              texture: tex,
              progress: _shatter,
              shift: _shardShift,
              carry: _shardCarry,
              fall: 900,
              seconds: _shatterSeconds,
            );
    }
    setState(() {});
    // The cloth dissolves into the shards over a moment instead of cutting.
    unawaited(
      _handoff.reverse(from: 1).whenComplete(() {
        if (!mounted) return;
        _clothHidden = true;
        _loop.stop();
        setState(() {});
      }),
    );
    unawaited(
      _shatter.forward(from: 0).whenComplete(() {
        if (!mounted || !_shattering) return;
        _shattering = false;
        _shards = null;
        _dust = null;
        _shatterPainter = null;
        _shardTexture = null;
        setState(() {});
        _finishDismiss();
      }),
    );
  }

  void _onDown(PointerDownEvent e) {
    if (!widget.enabled || _handingOff || _pointer != null || _dismissed) return;
    _pointer = e.pointer;
    _travel = 0;
    _travelVec = Offset.zero;
    _holding = false;
    if (!_awake) unawaited(_capture());
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    _travel += e.delta.distance;
    _travelVec += e.delta;
    if (!_holding && _travel > kTouchSlop && _image != null && !_dismissed) {
      final axis = widget.dragAxis;
      if (axis != null) {
        final along = axis == Axis.horizontal ? _travelVec.dx.abs() : _travelVec.dy.abs();
        final across = axis == Axis.horizontal ? _travelVec.dy.abs() : _travelVec.dx.abs();
        if (along < across * 1.2) {
          // Mostly the other way: this is a scroll, not a pull.
          _pointer = null;
          return;
        }
      }
      _holding = true;
      _restoreTimer?.cancel();
      _returnSeconds = 0;
      _wake();
      // Grab at the finger's current position: the node keeps its offset, so
      // nothing jumps.
      _sheet?.grab(e.localPosition.dx, e.localPosition.dy);
    }
    if (_holding) _sheet?.dragTo(e.localPosition.dx, e.localPosition.dy);
  }

  void _onUp(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_holding) {
      _sheet?.release();
      _holding = false;
      _scheduleRestore();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_removing) {
      // The sheet is gone: only the space it occupied is left, closing.
      // No clip: the last specks of dust may still be flying over the gap.
      final vertical = widget.removeAxis == Axis.vertical;
      return AnimatedBuilder(
        animation: _collapseCurve,
        builder: (BuildContext context, Widget? child) => Align(
          alignment: Alignment.topLeft,
          heightFactor: vertical ? _collapseCurve.value : null,
          widthFactor: vertical ? null : _collapseCurve.value,
          child: child,
        ),
        child: Stack(
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: <Widget>[
            Opacity(opacity: 0, child: IgnorePointer(child: widget.child)),
            if (_shattering && _shatterPainter != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(child: CustomPaint(painter: _shatterPainter)),
                ),
              ),
          ],
        ),
      );
    }
    final sheet = _sheet;
    final paint = _paint;
    final image = _image;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: <Widget>[
          IgnorePointer(
            ignoring: _awake && !_handingOff,
            child: Opacity(
              opacity: _awake && !_handingOff ? 0 : 1,
              child: RepaintBoundary(key: _boundary, child: widget.child),
            ),
          ),
          if (_awake && !_dismissed && !_clothHidden && sheet != null && paint != null && image != null)
            Positioned.fill(
              child: FadeTransition(
                opacity: _handoff,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _SheetPainter(
                        sheet: sheet,
                        texPaint: paint,
                        imageWidth: image.width,
                        imageHeight: image.height,
                        repaint: _tick,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_shattering && _shatterPainter != null)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(child: CustomPaint(painter: _shatterPainter)),
              ),
            ),
        ],
      ),
    );
  }
}

class _SheetPainter extends CustomPainter {
  _SheetPainter({
    required this.sheet,
    required this.texPaint,
    required this.imageWidth,
    required this.imageHeight,
    required Listenable repaint,
  }) : super(repaint: repaint) {
    _texture = gridTextureCoordinates(
      columns: sheet.meshStride,
      rows: sheet.meshRows + 1,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
    );
  }

  final ClothSheet sheet;
  final Paint texPaint;
  final int imageWidth;
  final int imageHeight;
  late final Float32List _texture;

  // Vertex colors drawn straight over the canvas: transparent paint colour so
  // only the per-vertex white-with-alpha remains.
  final Paint _sheenPaint = Paint()..color = const Color(0x00000000);

  @override
  void paint(Canvas canvas, Size size) {
    sheet.project();

    // Pass 1: the captured UI, darkened where the fabric folds away from the
    // light. `modulate` multiplies texture by the gray vertex colour.
    final textured = ui.Vertices.raw(
      ui.VertexMode.triangles,
      sheet.vertices,
      textureCoordinates: _texture,
      colors: sheet.modulateColors,
      indices: sheet.indices,
    );
    canvas.drawVertices(textured, BlendMode.modulate, texPaint);
    textured.dispose();

    // Pass 2: a soft white sheen where it faces the lamp.
    final sheen = ui.Vertices.raw(
      ui.VertexMode.triangles,
      sheet.vertices,
      colors: sheet.highlightColors,
      indices: sheet.indices,
    );
    canvas.drawVertices(sheen, BlendMode.srcOver, _sheenPaint);
    sheen.dispose();
  }

  @override
  bool shouldRepaint(_SheetPainter old) => old.sheet != sheet;
}
