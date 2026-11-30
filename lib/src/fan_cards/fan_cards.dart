import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A three-state stack of cards: stacked, fanned along an arc, and selected.
///
/// Tap the pile and it fans out; tap a card and it comes to the front while
/// the others tuck away; tap the background (or press back) to step back one
/// state. Every property of every card is driven by its own spring, so any
/// transition can be interrupted and reversed mid-flight.
///
/// How it stays smooth: all the springs are integrated by one shared ticker
/// that *sleeps* as soon as everything is at rest, and the cards are painted by
/// a [Flow] that only re-applies transforms. No card is rebuilt or re-laid-out
/// while it moves.
///
/// Needs bounded constraints. Distances are logical pixels.
class FanCards extends StatefulWidget {
  /// Creates a fan of cards.
  const FanCards({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.cardWidth = 230,
    this.cardHeight = 305,
    this.spread = 32,
    this.pivot = 130,
    this.selectedScale = 1.35,
    this.unselectedScale = 0.62,
    this.cornerRadius = 18,
    this.framePadding = 7,
    this.frameColor = const Color(0xFFFFFFFF),
    this.onSelected,
  }) : assert(itemCount > 0);

  /// Number of cards.
  final int itemCount;

  /// Builds the picture inside the card at [index].
  final IndexedWidgetBuilder itemBuilder;

  /// Card width.
  final double cardWidth;

  /// Card height.
  final double cardHeight;

  /// Fan angle in degrees on each side.
  final double spread;

  /// Arc radius the cards curve along.
  final double pivot;

  /// Scale of the picked card.
  final double selectedScale;

  /// Scale of the other cards when one is picked.
  final double unselectedScale;

  /// Corner radius of the card frame.
  final double cornerRadius;

  /// Gap between the frame and the picture.
  final double framePadding;

  /// Colour of the card frame.
  final Color frameColor;

  /// Called when the selected card changes (`null` means none).
  final ValueChanged<int?>? onSelected;

  @override
  State<FanCards> createState() => _FanCardsState();
}

class _Spring {
  _Spring(double v, this.epsilon) : value = v, target = v;

  // Stiffness 400 (medium-low), damping ratio 0.72.
  static const double _k = 400;
  static const double _c = 2 * 0.72 * 20; // 2 * ratio * sqrt(k)

  double value;
  double velocity = 0;
  double target;
  double holdUntil = 0;
  final double epsilon;

  bool get atRest => (value - target).abs() <= epsilon && velocity.abs() <= epsilon * 4;

  void step(double dt, double now) {
    if (now < holdUntil) return;
    var remaining = dt;
    while (remaining > 0) {
      final h = remaining > 1 / 240 ? 1 / 240 : remaining;
      velocity += (-_k * (value - target) - _c * velocity) * h;
      value += velocity * h;
      remaining -= h;
    }
    if (atRest) {
      value = target;
      velocity = 0;
    }
  }
}

class _CardMotion {
  _CardMotion(_Target t)
    : rotation = _Spring(t.rotation, 0.01),
      dx = _Spring(t.dx, 0.01),
      dy = _Spring(t.dy, 0.01),
      scale = _Spring(t.scale, 0.0005),
      alpha = _Spring(t.alpha, 0.0005);

  final _Spring rotation, dx, dy, scale, alpha;

  Iterable<_Spring> get all => <_Spring>[rotation, dx, dy, scale, alpha];
}

class _Target {
  const _Target(this.rotation, this.dx, this.dy, this.scale, this.alpha);

  final double rotation, dx, dy, scale, alpha;
}

class _Tick extends ChangeNotifier {
  void bump() => notifyListeners();
}

class _FanCardsState extends State<FanCards> with SingleTickerProviderStateMixin {
  final _Tick _tick = _Tick();
  late final Ticker _ticker = createTicker(_onTick);
  late List<_CardMotion> _cards;

  bool _expanded = false;
  int? _selected;
  double _now = 0;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _cards = _makeCards();
  }

  @override
  void didUpdateWidget(FanCards old) {
    super.didUpdateWidget(old);
    if (old.itemCount != widget.itemCount) {
      _selected = null;
      _cards = _makeCards();
      _retarget();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _tick.dispose();
    super.dispose();
  }

  List<_CardMotion> _makeCards() => List<_CardMotion>.generate(widget.itemCount, (int i) => _CardMotion(_targetFor(i)));

  _Target _targetFor(int pos) {
    final n = widget.itemCount;
    final centre = (n - 1) / 2.0;
    final off = pos - centre;
    final selected = _selected;

    if (selected != null && pos == selected) {
      return _Target(0, 0, -9, widget.selectedScale, 1);
    }
    if (selected != null) {
      return _Target(off * 7, off * 12, -71, widget.unselectedScale, 0.5);
    }
    if (_expanded) {
      final t = n == 1 ? 0.5 : pos / (n - 1);
      final angle = -widget.spread + (widget.spread * 2) * t;
      final rad = angle * math.pi / 180;
      return _Target(angle, math.sin(rad) * widget.pivot, (1 - math.cos(rad)) * widget.pivot, 1, 1);
    }
    return _Target(off * 1.5, off * 1.2, off * -1.2, 1, 1);
  }

  void _retarget() {
    final stagger = _selected == null;
    for (var i = 0; i < _cards.length; i++) {
      final t = _targetFor(i);
      final c = _cards[i];
      final delay = stagger ? i * 0.022 : 0.0;
      c.rotation
        ..target = t.rotation
        ..holdUntil = _now + delay;
      c.dx
        ..target = t.dx
        ..holdUntil = _now + delay;
      c.dy
        ..target = t.dy
        ..holdUntil = _now + delay;
      c.scale
        ..target = t.scale
        ..holdUntil = 0;
      c.alpha
        ..target = t.alpha
        ..holdUntil = 0;
    }
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = math.min(0.05, (elapsed - _last).inMicroseconds / 1e6);
    _last = elapsed;
    _now += dt;
    var rest = true;
    for (final c in _cards) {
      for (final s in c.all) {
        s.step(dt, _now);
        if (!s.atRest) rest = false;
      }
    }
    _tick.bump();
    if (rest) _ticker.stop(); // sleep until the next tap
  }

  void _select(int? index) {
    setState(() => _selected = index);
    widget.onSelected?.call(index);
    _retarget();
  }

  void _onCardTap(int index) {
    if (!_expanded) {
      setState(() => _expanded = true);
      _retarget();
    } else if (_selected == index) {
      _select(null);
    } else {
      _select(index);
    }
  }

  void _stepBack() {
    if (_selected != null) {
      _select(null);
    } else if (_expanded) {
      setState(() => _expanded = false);
      _retarget();
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final radius = BorderRadius.circular(w.cornerRadius);
    final inner = BorderRadius.circular(math.max(0.0, w.cornerRadius - w.framePadding));

    return PopScope(
      canPop: !_expanded && _selected == null,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) _stepBack();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _stepBack,
        child: Flow(
          delegate: _FanDelegate(
            cards: _cards,
            selected: _selected,
            cardWidth: w.cardWidth,
            cardHeight: w.cardHeight,
            repaint: _tick,
          ),
          children: <Widget>[
            for (var i = 0; i < w.itemCount; i++)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _onCardTap(i),
                child: RepaintBoundary(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: w.frameColor,
                      borderRadius: radius,
                      boxShadow: const <BoxShadow>[
                        BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 8)),
                      ],
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(w.framePadding),
                      child: ClipRRect(borderRadius: inner, child: w.itemBuilder(context, i)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FanDelegate extends FlowDelegate {
  _FanDelegate({
    required this.cards,
    required this.selected,
    required this.cardWidth,
    required this.cardHeight,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final List<_CardMotion> cards;
  final int? selected;
  final double cardWidth;
  final double cardHeight;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size(cardWidth, cardHeight));

  void _paint(FlowPaintingContext context, int i) {
    final c = cards[i];
    final size = context.size;
    final s = c.scale.value;
    final m =
        Matrix4.translationValues(size.width / 2 + c.dx.value, size.height / 2 + c.dy.value, 0) *
        Matrix4.rotationZ(c.rotation.value * math.pi / 180) *
        Matrix4.diagonal3Values(s, s, 1) *
        Matrix4.translationValues(-cardWidth / 2, -cardHeight / 2, 0);
    context.paintChild(i, transform: m, opacity: math.max(0.0, math.min(1.0, c.alpha.value)));
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    // Painting order is z order: the selected card goes last, on top.
    for (var i = 0; i < context.childCount; i++) {
      if (i != selected) _paint(context, i);
    }
    final top = selected;
    if (top != null && top < context.childCount) _paint(context, top);
  }

  @override
  bool shouldRepaint(_FanDelegate old) =>
      old.selected != selected || old.cards != cards || old.cardWidth != cardWidth || old.cardHeight != cardHeight;

  @override
  bool shouldRelayout(_FanDelegate old) => old.cardWidth != cardWidth || old.cardHeight != cardHeight;
}
