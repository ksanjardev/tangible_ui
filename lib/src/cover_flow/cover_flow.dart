import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

const double _overlap = 0.52;
const double _reflectionGap = 6;
const int _window = 6; // cards built on each side of the focused one

/// A classic "cover flow" carousel.
///
/// The centred cover faces the viewer flat; neighbours rotate away on the Y
/// axis like pages of an open book, shrinking, dimming and fading with
/// distance, optionally with a mirrored reflection underneath. The list loops
/// forever.
///
/// How it stays smooth: one position value drives everything. Cards are
/// painted by a [Flow] that only re-applies transforms when the position
/// changes, so scrolling never rebuilds or re-lays-out a card. Only the cheap
/// dimming overlay repaints; each cover's pixels sit in a cached layer.
///
/// Needs bounded constraints.
class CoverFlow extends StatefulWidget {
  /// Creates a cover flow.
  const CoverFlow({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.cardWidth = 240,
    this.cardHeight,
    this.reflection = true,
    this.background = const Color(0x00000000),
    this.cornerRadius = 10,
    this.maxRotation = 55,
    this.perspective = 0.0012,
    this.initialIndex = 0,
    this.onIndexChanged,
  }) : assert(itemCount > 0);

  /// Number of covers. The carousel loops.
  final int itemCount;

  /// Builds the cover at an index in `0..itemCount-1`. For `reflection` it is
  /// called a second time for the same index, so keep it cheap or cached
  /// (network images are shared by the image cache).
  final IndexedWidgetBuilder itemBuilder;

  /// Width of each cover.
  final double cardWidth;

  /// Height of each cover. Defaults to `cardWidth * 1.4`.
  final double? cardHeight;

  /// Show a mirrored reflection under each cover.
  final bool reflection;

  /// The colour behind the carousel. The reflection fades into it.
  final Color background;

  /// Corner radius of the covers.
  final double cornerRadius;

  /// Tilt of a cover one slot away, in degrees. Negate it if the tilt feels
  /// backwards for your art.
  final double maxRotation;

  /// Strength of the 3D perspective (`0` is flat; `0.002` is dramatic).
  final double perspective;

  /// The cover that starts focused.
  final int initialIndex;

  /// Called when the focused cover changes.
  final ValueChanged<int>? onIndexChanged;

  @override
  State<CoverFlow> createState() => _CoverFlowState();
}

class _CoverFlowState extends State<CoverFlow>
    with SingleTickerProviderStateMixin {
  static final SpringDescription _spring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 220, ratio: 0.9);

  late final AnimationController _pos = AnimationController.unbounded(vsync: this);
  int _base = 0;
  int _lastIndex = -1;

  double get _slot => widget.cardWidth * (1 - _overlap);
  double get _cardHeight => widget.cardHeight ?? widget.cardWidth * 1.4;

  @override
  void initState() {
    super.initState();
    _pos.value = widget.initialIndex.toDouble();
    _base = widget.initialIndex;
    _lastIndex = _mod(_base, widget.itemCount);
    _pos.addListener(_onPosition);
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  static int _mod(int a, int n) => ((a % n) + n) % n;

  void _onPosition() {
    final b = _pos.value.round();
    if (b != _base) setState(() => _base = b);
    final index = _mod(b, widget.itemCount);
    if (index != _lastIndex) {
      _lastIndex = index;
      widget.onIndexChanged?.call(index);
    }
  }

  void _animateTo(int target, [double velocity = 0]) {
    _pos.animateWith(
      SpringSimulation(_spring, _pos.value, target.toDouble(), velocity),
    );
  }

  void _onDragStart(DragStartDetails d) => _pos.stop();

  void _onDragUpdate(DragUpdateDetails d) {
    _pos.value -= d.delta.dx / _slot;
  }

  void _onDragEnd(DragEndDetails d) {
    final v = math.max(-14.0, math.min(14.0, -d.velocity.pixelsPerSecond.dx / _slot));
    _animateTo((_pos.value + v * 0.15).round(), v);
  }

  void _onTapUp(TapUpDetails d) {
    final width = context.size?.width ?? 0;
    final half = widget.cardWidth / 2;
    final centre = width / 2;
    final current = _pos.value.round();
    if (d.localPosition.dx < centre - half) {
      _animateTo(current - 1);
    } else if (d.localPosition.dx > centre + half) {
      _animateTo(current + 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cardH = _cardHeight;
    final totalH = widget.reflection
        ? cardH + _reflectionGap + cardH * 0.5
        : cardH;
    final radius = BorderRadius.circular(widget.cornerRadius);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: _onDragStart,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      onTapUp: _onTapUp,
      child: Flow(
        delegate: _CoverFlowDelegate(
          position: _pos,
          firstIndex: _base - _window,
          itemWidth: widget.cardWidth,
          itemHeight: totalH,
          maxRotation: widget.maxRotation,
          perspective: widget.perspective,
        ),
        children: <Widget>[
          for (var i = -_window; i <= _window; i++)
            _CoverItem(
              key: ValueKey<int>(_base + i),
              absoluteIndex: _base + i,
              index: _mod(_base + i, widget.itemCount),
              position: _pos,
              builder: widget.itemBuilder,
              width: widget.cardWidth,
              height: cardH,
              radius: radius,
              reflection: widget.reflection,
              background: widget.background,
            ),
        ],
      ),
    );
  }
}

class _CoverFlowDelegate extends FlowDelegate {
  _CoverFlowDelegate({
    required this.position,
    required this.firstIndex,
    required this.itemWidth,
    required this.itemHeight,
    required this.maxRotation,
    required this.perspective,
  }) : super(repaint: position);

  final Animation<double> position;
  final int firstIndex;
  final double itemWidth;
  final double itemHeight;
  final double maxRotation;
  final double perspective;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size(itemWidth, itemHeight));

  @override
  void paintChildren(FlowPaintingContext context) {
    final p = position.value;
    final size = context.size;
    final n = context.childCount;

    // Far to near, so the focused cover is painted last (on top).
    final order = List<int>.generate(n, (i) => i)
      ..sort((a, b) =>
          (firstIndex + b - p).abs().compareTo((firstIndex + a - p).abs()));

    for (final i in order) {
      final d = firstIndex + i - p;
      final ax = d.abs();
      final sign = d < 0 ? -1.0 : 1.0;

      // Pull covers into a tight overlap near the centre, then fan out.
      final shift = ax <= 1 ? ax * _overlap : _overlap + (ax - 1) * 0.16;
      final cx = size.width / 2 + sign * (ax - shift) * itemWidth;
      final cy = size.height / 2;

      final scale = math.max(1 - ax * 0.20, 0.72);
      final alpha = math.max(1 - ax * 0.40, 0.45);
      final theta = math.max(-1.0, math.min(1.0, d)) * maxRotation * math.pi / 180;

      final m = Matrix4.translationValues(cx, cy, 0) *
          (Matrix4.identity()..setEntry(3, 2, perspective)) *
          Matrix4.rotationY(theta) *
          Matrix4.diagonal3Values(scale, scale, 1) *
          Matrix4.translationValues(-itemWidth / 2, -itemHeight / 2, 0);

      context.paintChild(i, transform: m, opacity: alpha);
    }
  }

  @override
  bool shouldRepaint(_CoverFlowDelegate old) =>
      old.firstIndex != firstIndex ||
      old.itemWidth != itemWidth ||
      old.itemHeight != itemHeight ||
      old.maxRotation != maxRotation ||
      old.perspective != perspective;

  @override
  bool shouldRelayout(_CoverFlowDelegate old) =>
      old.itemWidth != itemWidth || old.itemHeight != itemHeight;
}

class _CoverItem extends StatelessWidget {
  const _CoverItem({
    super.key,
    required this.absoluteIndex,
    required this.index,
    required this.position,
    required this.builder,
    required this.width,
    required this.height,
    required this.radius,
    required this.reflection,
    required this.background,
  });

  final int absoluteIndex;
  final int index;
  final Animation<double> position;
  final IndexedWidgetBuilder builder;
  final double width;
  final double height;
  final BorderRadius radius;
  final bool reflection;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final card = SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Rasterised once; moving the card only re-composites this layer.
          RepaintBoundary(
            child: ClipRRect(borderRadius: radius, child: builder(context, index)),
          ),
          IgnorePointer(
            child: CustomPaint(
              painter: _DimPainter(position, absoluteIndex, radius),
            ),
          ),
        ],
      ),
    );
    if (!reflection) return card;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        card,
        const SizedBox(height: _reflectionGap),
        RepaintBoundary(
          child: SizedBox(
            width: width,
            height: height * 0.5,
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Opacity(
                    opacity: 0.35,
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minWidth: width,
                      maxWidth: width,
                      minHeight: height,
                      maxHeight: height,
                      child: Transform.flip(
                        flipY: true,
                        child: SizedBox(
                          width: width,
                          height: height,
                          child: builder(context, index),
                        ),
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[background.withValues(alpha: 0), background],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Darkens a cover with distance from the focus. Repaints a single rounded
/// rectangle per frame.
class _DimPainter extends CustomPainter {
  _DimPainter(this.position, this.index, this.radius) : super(repaint: position);

  final Animation<double> position;
  final int index;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final a = math.min((index - position.value).abs() * 0.5, 0.55);
    if (a < 0.004) return;
    canvas.drawRRect(
      radius.toRRect(Offset.zero & size),
      Paint()..color = Color.fromRGBO(0, 0, 0, a),
    );
  }

  @override
  bool shouldRepaint(_DimPainter old) => old.index != index || old.radius != radius;
}
