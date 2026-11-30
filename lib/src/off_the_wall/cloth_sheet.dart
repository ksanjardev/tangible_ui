/*
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

/// Which edge of the sheet is nailed to the wall.
enum ClothEdge {
  /// Hangs from the top edge.
  top,

  /// Hangs from the bottom edge.
  bottom,

  /// Hangs from the left edge (swipe-style rows).
  left,

  /// Hangs from the right edge.
  right,
}

/// A woven sheet simulated as a 3D mass-spring cloth, nailed along one edge.
///
/// Pure Dart (no Flutter imports) so it can be unit-tested. Units are logical
/// pixels and seconds, y points down, and **+z points toward the viewer**.
///
/// Two personalities:
/// * **Hanging cloth** (`elastic: false`): gravity and a faint breeze act, the
///   nails can tear out one by one, and once all are gone the sheet falls.
/// * **Elastic sheet** (`elastic: true`): the nailed edge never gives way, no
///   gravity; every node is also pulled gently back to its home position, so
///   the sheet stretches under a finger and wobbles back like jelly.
///
/// What keeps it smooth and natural:
/// * a finger takes a *soft* grip on a patch of nodes (smoothstep weights),
///   not one node, so the fabric bulges instead of tenting into a spike;
/// * the finger position is low-pass filtered, so touch sampling jitter and
///   120 Hz vs 60 Hz sampling never reach the cloth;
/// * Verlet integration is *time-corrected* (velocity rescaled by
///   `dt / previousDt`) and damping is per second, not per frame;
/// * the grip hands its velocity to the fabric on release, so a flick keeps
///   flying;
/// * constraint passes alternate direction, so no side is favoured;
/// * shading is two-sided with an ambient floor: no black faces;
/// * all state lives in flat typed lists; nothing is allocated per frame.
class ClothSheet {
  /// Builds a flat sheet [width] x [height] with [columns] cells across.
  ClothSheet({
    required this.width,
    required this.height,
    int columns = 22,
    this.pin = ClothEdge.top,
    this.elastic = false,
    double grabRadius = 0.35,
  })  : assert(columns >= 3),
        assert(width > 0 && height > 0),
        cols = columns,
        rows = math.max(4, math.min(80, (columns * height / width).round())),
        grabRadius = grabRadius.clamp(0.05, 3.0).toDouble() {
    _build();
    reset();
  }

  // Spring stiffness: structural along the weave, shear across diagonals,
  // bend two nodes out. Their balance is the fabric.
  static const double _structural = 1.0;
  static const double _shear = 0.45;
  static const double _bend = 0.2;
  static const int _iterations = 8;

  // Tuned for a ~390 dp wide screen; all in logical pixels.
  static const double _gravity = 900;
  static const double _damping = 0.982; // per 1/60 s, hanging
  static const double _elasticDamping = 0.86; // per 1/60 s, soft (about zeta 0.55)
  static const double _airDrag = 0.97; // extra, on z only
  static const double _homePull = 80; // 1/s^2, soft mode only (omega 8.9 rad/s)
  static const double _softRamp = 5; // 1/s: how fast gravity fades out / home pull fades in
  static const double _windForce = 70;
  static const double _breezeScaleX = 0.0115;
  static const double _breezeScaleY = 0.0085;
  static const double _breezeSpeedX = 1.7;
  static const double _breezeSpeedY = 1.1;
  static const double _breezeBias = 0.35;

  static const double _pinchDepth = 0.12; // of width
  static const double _pinchRiseSeconds = 0.3;
  static const double _fingerFollowRate = 40; // 1/s low-pass
  static const double _maxStepTravel = 0.05; // of the longer side
  static const double _camera = 2.2; // of the longer side

  static const double _lightX = -0.35;
  static const double _lightY = -0.54;
  static const double _lightZ = 0.76;
  static const double _shadeGain = 1.2;
  static const double _sheen = 1.4;
  static const double _maxDarken = 0.42; // darkest a face gets: 58 % bright

  static const double _minStep = 1 / 240;
  static const double _maxStep = 1 / 24;

  /// Sheet width in logical pixels.
  final double width;

  /// Sheet height in logical pixels.
  final double height;

  /// Cells across (nodes across is `cols + 1`).
  final int cols;

  /// Cells down (derived so cells stay roughly square).
  final int rows;

  /// The nailed edge.
  final ClothEdge pin;

  /// Elastic (stretch and snap back, nails never tear) instead of hanging.
  final bool elastic;

  /// Radius of a finger's grip, as a fraction of the width. Small is a local
  /// bump; `1.0` or more moves nearly the whole sheet.
  final double grabRadius;

  /// Nodes per row.
  late final int stride = cols + 1;

  /// Total node count.
  late final int nodeCount = stride * (rows + 1);

  late final double _cellW = width / cols;
  late final double _cellH = height / rows;

  late final Float32List _x = Float32List(nodeCount);
  late final Float32List _y = Float32List(nodeCount);
  late final Float32List _z = Float32List(nodeCount);
  late final Float32List _prevX = Float32List(nodeCount);
  late final Float32List _prevY = Float32List(nodeCount);
  late final Float32List _prevZ = Float32List(nodeCount);
  late final Float32List _invMass = Float32List(nodeCount);
  late final Float32List _baseInv = Float32List(nodeCount);
  late final Float32List _homeX = Float32List(nodeCount);
  late final Float32List _homeY = Float32List(nodeCount);

  late final Int32List _springA;
  late final Int32List _springB;
  late final Float32List _springRest;
  late final Float32List _springK;

  late final Int32List _nail;
  late final Int32List _nailInward;
  late final double _nailLimitUnit;

  // Ripping: nails nearest the finger let go first as the pull grows.
  late final Int32List _ripOrder = Int32List(_nail.length);
  int _ripCount = 0;
  int _ripped = 0;
  bool _ripCommitted = false;
  bool _detached = false;
  double _detachClock = 0;
  double _ripClock = 0;
  double _lastGrabX = 0, _lastGrabY = 0;

  late final Float32List _breezeAcross = Float32List(stride);
  late final Float32List _breezeDown = Float32List(rows + 1);

  // The finger's soft grip.
  late final Int32List _heldIdx = Int32List(nodeCount);
  late final Float32List _heldW = Float32List(nodeCount);
  late final Float32List _heldX0 = Float32List(nodeCount);
  late final Float32List _heldY0 = Float32List(nodeCount);
  int _heldCount = 0;
  double _heldFor = 0;
  double _startX = 0, _startY = 0;
  double _targetX = 0, _targetY = 0;
  double _fx = 0, _fy = 0;

  /// Projected node positions `x0, y0, x1, y1, ...` ready for
  /// `Vertices.raw`. Valid after [project].
  late final Float32List vertices = Float32List(nodeCount * 2);

  /// Per-vertex ARGB gray that darkens the texture (use with `modulate`).
  late final Int32List modulateColors = Int32List(nodeCount);

  /// Per-vertex ARGB white with alpha: the specular sheen on top.
  late final Int32List highlightColors = Int32List(nodeCount);

  /// Two triangles per cell.
  late final Uint16List indices;

  double _time = 0;
  double _lastDt = 1 / 60;
  int _nailsLeft = 0;
  bool _gone = false;
  bool _returning = false;
  double _soft = 0; // 0 = hanging cloth, 1 = elastic/returning; blended, never switched

  /// Whether any nail still holds.
  bool get anyPinned => _nailsLeft > 0;

  /// Whether the whole sheet has fallen off the screen.
  bool get gone => _gone;

  /// Whether the sheet is springing back to its flat home shape
  /// ([beginReturn]); true until the next [grab] or [reset].
  bool get returning => _returning;

  /// A rip has started: the nails will all let go within a fraction of a
  /// second whatever the finger does.
  bool get ripCommitted => _ripCommitted;

  /// Where the finger last took hold (sheet coordinates).
  Offset get lastGrab => Offset(_lastGrabX, _lastGrabY);

  /// Average displacement of the nodes from their home positions.
  Offset get meanShift {
    var sx = 0.0, sy = 0.0;
    for (var n = 0; n < nodeCount; n++) {
      sx += _x[n] - _homeX[n];
      sy += _y[n] - _homeY[n];
    }
    return Offset(sx / nodeCount, sy / nodeCount);
  }

  /// Average node velocity in px/s.
  Offset get meanVelocity {
    var vx = 0.0, vy = 0.0;
    for (var n = 0; n < nodeCount; n++) {
      vx += _x[n] - _prevX[n];
      vy += _y[n] - _prevY[n];
    }
    final k = 1 / (nodeCount * _lastDt);
    return Offset(vx * k, vy * k);
  }

  /// Whether a finger currently holds the sheet.
  bool get isHeld => _heldCount > 0;

  void _build() {
    final a = <int>[], b = <int>[];
    final rest = <double>[], k = <double>[];

    void link(int fromRow, int fromCol, int toRow, int toCol, double stiffness) {
      if (toRow > rows || toCol > cols || toCol < 0) return;
      final sx = (toCol - fromCol) * _cellW;
      final sy = (toRow - fromRow) * _cellH;
      a.add(fromRow * stride + fromCol);
      b.add(toRow * stride + toCol);
      rest.add(math.sqrt(sx * sx + sy * sy));
      k.add(stiffness);
    }

    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= cols; c++) {
        link(r, c, r, c + 1, _structural);
        link(r, c, r + 1, c, _structural);
        link(r, c, r + 1, c + 1, _shear);
        if (c > 0) link(r, c, r + 1, c - 1, _shear);
        link(r, c, r, c + 2, _bend);
        link(r, c, r + 2, c, _bend);
      }
    }
    _springA = Int32List.fromList(a);
    _springB = Int32List.fromList(b);
    _springRest = Float32List.fromList(rest);
    _springK = Float32List.fromList(k);

    final idx = <int>[];
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final i = r * stride + c;
        idx
          ..add(i)
          ..add(i + 1)
          ..add(i + stride)
          ..add(i + 1)
          ..add(i + stride + 1)
          ..add(i + stride);
      }
    }
    indices = Uint16List.fromList(idx);

    final nail = <int>[], inward = <int>[];
    switch (pin) {
      case ClothEdge.top:
        for (var c = 0; c <= cols; c++) {
          nail.add(c);
          inward.add(c + stride);
        }
        _nailLimitUnit = _cellH;
      case ClothEdge.bottom:
        for (var c = 0; c <= cols; c++) {
          nail.add(rows * stride + c);
          inward.add((rows - 1) * stride + c);
        }
        _nailLimitUnit = _cellH;
      case ClothEdge.left:
        for (var r = 0; r <= rows; r++) {
          nail.add(r * stride);
          inward.add(r * stride + 1);
        }
        _nailLimitUnit = _cellW;
      case ClothEdge.right:
        for (var r = 0; r <= rows; r++) {
          nail.add(r * stride + cols);
          inward.add(r * stride + cols - 1);
        }
        _nailLimitUnit = _cellW;
    }
    _nail = Int32List.fromList(nail);
    _nailInward = Int32List.fromList(inward);
  }

  /// Nails the sheet back up, flat and at rest.
  void reset() {
    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= cols; c++) {
        final n = r * stride + c;
        _x[n] = _homeX[n] = c * _cellW;
        _y[n] = _homeY[n] = r * _cellH;
        _z[n] = 0;
        _prevX[n] = _x[n];
        _prevY[n] = _y[n];
        _prevZ[n] = 0;
        _baseInv[n] = 1;
        _invMass[n] = 1;
      }
    }
    for (final n in _nail) {
      _baseInv[n] = 0;
      _invMass[n] = 0;
    }
    _nailsLeft = _nail.length;
    _heldCount = 0;
    _heldFor = 0;
    _time = 0;
    _lastDt = 1 / 60;
    _gone = false;
    _returning = false;
    _ripCommitted = false;
    _detached = false;
    _detachClock = 0;
    _ripClock = 0;
    _ripCount = 0;
    _ripped = 0;
    _soft = elastic ? 1 : 0;
  }

  /// Pulls every nail at once (no effect on an [elastic] sheet).
  void unpin() {
    if (elastic) return;
    for (var n = 0; n < nodeCount; n++) {
      _baseInv[n] = 1;
      _invMass[n] = 1;
    }
    _nailsLeft = 0;
    // Restore the weights of any grip in progress.
    for (var i = 0; i < _heldCount; i++) {
      _invMass[_heldIdx[i]] = 1 - _heldW[i];
    }
  }

  /// Stops gravity and wind and springs every node back to its flat home
  /// position, nails that tore out included. Check [atRest] to know when it
  /// has arrived. The next [grab] cancels it.
  void beginReturn() {
    if (_gone || _ripCommitted || _nailsLeft == 0) return;
    _returning = true;
  }

  /// Advances the simulation by [dt] seconds (clamped to a sane range).
  ///
  /// [tearAt] is how far a nail's spring may stretch (in cells) before the
  /// nail pulls out; `0` disables tearing. Ignored when [elastic].
  ///
  /// [tearPull] is a second, more predictable way to tear: once the finger has
  /// pulled the sheet away from its nailed edge by `tearPull` times the sheet's
  /// size along that direction, the nails start letting go, nearest to the
  /// finger first, and all are gone after another half of that distance.
  /// `0` disables it.
  void step(double dt,
      {double wind = 1.0, double tearAt = 1.45, double tearPull = 0}) {
    final h = math.max(_minStep, math.min(_maxStep, dt));
    _time += h;
    if (_detached) _detachClock += h;
    // Gravity fades out and the home pull fades in over about 0.4 s instead of
    // switching, so beginning a return never jerks the fabric.
    final softTarget = (elastic || _returning) ? 1.0 : 0.0;
    _soft += (softTarget - _soft) * (1 - math.exp(-_softRamp * h));
    if ((softTarget - _soft).abs() < 0.002) _soft = softTarget;
    _followFinger(h);
    _integrate(h, wind);
    for (var i = 0; i < _iterations; i++) {
      _relax(i.isOdd);
    }
    if (!elastic && !_returning) {
      if (tearPull > 0) _rip(tearPull, h);
      if (tearAt > 0) _tear(tearAt);
      // Torn completely free: the finger must not carry the piece along.
      // The grip lets go and the piece keeps the speed it had.
      if (_nailsLeft == 0 && _heldCount > 0) release();
      if (_nailsLeft == 0 && !_detached) _detach();
    }
    if (!elastic && _nailsLeft == 0 && !_gone) _gone = _hasLeftScreen();
    _lastDt = h;
  }

  void _followFinger(double dt) {
    if (_heldCount == 0) return;
    _heldFor = math.min(1.0, _heldFor + dt / _pinchRiseSeconds);

    final k = 1 - math.exp(-_fingerFollowRate * dt);
    final px = _fx, py = _fy;
    _fx += (_targetX - _fx) * k;
    _fy += (_targetY - _fy) * k;
    final fvx = _fx - px, fvy = _fy - py;
    final dx = _fx - _startX, dy = _fy - _startY;
    final lift = _pinchDepth * width * _heldFor;

    for (var i = 0; i < _heldCount; i++) {
      final n = _heldIdx[i];
      final w = _heldW[i];
      final tx = _heldX0[i] + dx;
      final ty = _heldY0[i] + dy;
      final nx = _x[n] + (tx - _x[n]) * w;
      final ny = _y[n] + (ty - _y[n]) * w;
      final nz = _z[n] + (lift - _z[n]) * w;
      // Hand the finger's velocity to the fabric so releasing flings it.
      _prevX[n] = nx - fvx * w;
      _prevY[n] = ny - fvy * w;
      _prevZ[n] = _z[n];
      _x[n] = nx;
      _y[n] = ny;
      _z[n] = nz;
    }
  }

  void _integrate(double dt, double wind) {
    final ratio = math.max(0.5, math.min(2.0, dt / _lastDt));
    final steps60 = dt * 60;
    final s = _soft;
    final damp = math
        .pow(_damping + (_elasticDamping - _damping) * s, steps60)
        .toDouble();
    final dragZ = math.pow(_airDrag, steps60).toDouble();
    final dt2 = dt * dt;
    // For half a second after tearing free, sideways motion is damped hard so
    // the stretched fabric cannot recoil sideways: the piece falls straight.
    final sideways = _detached && _detachClock < 0.5
        ? math.pow(0.86, steps60).toDouble()
        : 1.0;
    final windy = wind != 0 && s < 0.999;
    final gravity = _gravity * (1 - s);
    final home = _homePull * s * s; // eases in
    final vMax = math.max(width, height) * _maxStepTravel;

    if (windy) {
      for (var c = 0; c <= cols; c++) {
        _breezeAcross[c] =
            math.sin(c * _cellW * _breezeScaleX + _time * _breezeSpeedX);
      }
      for (var r = 0; r <= rows; r++) {
        _breezeDown[r] =
            math.cos(r * _cellH * _breezeScaleY - _time * _breezeSpeedY);
      }
    }

    for (var r = 0; r <= rows; r++) {
      final down = windy ? _breezeDown[r] : 0.0;
      for (var c = 0; c <= cols; c++) {
        final n = r * stride + c;
        if (_invMass[n] == 0) continue;

        var vx = (_x[n] - _prevX[n]) * ratio * damp * sideways;
        var vy = (_y[n] - _prevY[n]) * ratio * damp;
        var vz = (_z[n] - _prevZ[n]) * ratio * damp * dragZ;
        final speed = math.sqrt(vx * vx + vy * vy + vz * vz);
        if (speed > vMax) {
          final limit = vMax / speed;
          vx *= limit;
          vy *= limit;
          vz *= limit;
        }

        _prevX[n] = _x[n];
        _prevY[n] = _y[n];
        _prevZ[n] = _z[n];

        final breeze =
        windy
            ? wind * (1 - s) * _windForce * (_breezeAcross[c] * down + _breezeBias)
            : 0.0;

        _x[n] += vx - home * (_x[n] - _homeX[n]) * dt2;
        _y[n] += vy + gravity * dt2 - home * (_y[n] - _homeY[n]) * dt2;
        _z[n] += vz + breeze * dt2 - home * _z[n] * dt2;
      }
    }
  }

  void _relax(bool backwards) {
    final n = _springA.length;
    for (var i = 0; i < n; i++) {
      final s = backwards ? n - 1 - i : i;
      final a = _springA[s], b = _springB[s];
      final ma = _invMass[a], mb = _invMass[b];
      final total = ma + mb;
      if (total == 0) continue;

      final dx = _x[b] - _x[a];
      final dy = _y[b] - _y[a];
      final dz = _z[b] - _z[a];
      final dist = math.sqrt(dx * dx + dy * dy + dz * dz);
      if (dist < 1e-4) continue;

      final corr = (dist - _springRest[s]) / dist * _springK[s] / total;
      final sa = corr * ma, sb = corr * mb;
      _x[a] += dx * sa;
      _y[a] += dy * sa;
      _z[a] += dz * sa;
      _x[b] -= dx * sb;
      _y[b] -= dy * sb;
      _z[b] -= dz * sb;
    }
  }

  void _rip(double fraction, double dt) {
    if (_ripCount == 0 || _ripped >= _ripCount) return;
    if (_heldCount == 0 && !_ripCommitted) return;
    var fingerTarget = 0;
    if (_heldCount > 0) {
      final double pulled;
      final double extent;
      switch (pin) {
        case ClothEdge.top:
          pulled = _fy - _startY;
          extent = height;
        case ClothEdge.bottom:
          pulled = _startY - _fy;
          extent = height;
        case ClothEdge.left:
          pulled = _fx - _startX;
          extent = width;
        case ClothEdge.right:
          pulled = _startX - _fx;
          extent = width;
      }
      final start = fraction * extent;
      final progress =
      math.max(0.0, math.min(1.0, (pulled - start) / (start * 0.5)));
      fingerTarget = (progress * _ripCount).ceil();
      if (progress > 0) _ripCommitted = true;
    }
    // Once a rip has started it unzips by itself (0.3 s end to end): a tear
    // does not stop because the hand slowed down.
    var target = fingerTarget;
    if (_ripCommitted) {
      _ripClock += dt;
      target = math.max(target, (math.min(1.0, _ripClock / 0.3) * _ripCount).ceil());
    }
    while (_ripped < target) {
      final nail = _nail[_ripOrder[_ripped++]];
      if (_baseInv[nail] != 0) continue;
      _baseInv[nail] = 1;
      _invMass[nail] = 1;
      _nailsLeft--;
    }
  }

  /// The moment the last nail lets go. The stretched fabric would recoil
  /// toward the nailed side and slide sideways, and a flick could send it
  /// upward. A piece that has been torn off falls: remove the sideways drift
  /// and any upward motion of the whole piece (shape changes are untouched).
  void _detach() {
    _detached = true;
    var vx = 0.0, vy = 0.0;
    for (var n = 0; n < nodeCount; n++) {
      vx += _x[n] - _prevX[n];
      vy += _y[n] - _prevY[n];
    }
    vx /= nodeCount;
    vy = math.min(0.0, vy / nodeCount);
    for (var n = 0; n < nodeCount; n++) {
      _prevX[n] += vx;
      _prevY[n] += vy;
    }
  }

  void _tear(double threshold) {
    if (_nailsLeft == 0) return;
    final limit = _nailLimitUnit * threshold;
    var remaining = 0;
    for (var i = 0; i < _nail.length; i++) {
      final nail = _nail[i];
      if (_baseInv[nail] != 0) continue;
      final inward = _nailInward[i];
      final dx = _x[inward] - _x[nail];
      final dy = _y[inward] - _y[nail];
      final dz = _z[inward] - _z[nail];
      if (math.sqrt(dx * dx + dy * dy + dz * dz) > limit) {
        _baseInv[nail] = 1;
        _invMass[nail] = 1;
      } else {
        remaining++;
      }
    }
    _nailsLeft = remaining;
  }

  /// Whether every node is back home and still (elastic sheets: time to
  /// swap the live widget back in and stop simulating).
  bool get atRest {
    if (_heldCount > 0 || _soft < 0.99) return false;
    for (var n = 0; n < nodeCount; n++) {
      if ((_x[n] - _homeX[n]).abs() > 0.1 ||
          (_y[n] - _homeY[n]).abs() > 0.1 ||
          _z[n].abs() > 0.1 ||
          (_x[n] - _prevX[n]).abs() > 0.02 ||
          (_y[n] - _prevY[n]).abs() > 0.02) {
        return false;
      }
    }
    return true;
  }

  bool _hasLeftScreen() {
    // Every node is well outside the original rectangle (half the longer side
    // of margin), so a short row visibly falls away before it counts as gone.
    final m = math.max(width, height) * 0.5;
    for (var n = 0; n < nodeCount; n++) {
      if (_x[n] >= -m && _x[n] <= width + m && _y[n] >= -m && _y[n] <= height + m) {
        return false;
      }
    }
    return true;
  }

  /// Takes a soft grip on the patch of fabric around ([x], [y]).
  ///
  /// Nodes keep their offset from the finger, so grabbing never makes the
  /// sheet jump. Nailed nodes stay nailed: pulling strains them instead.
  void grab(double x, double y) {
    _returning = false;
    _lastGrabX = x;
    _lastGrabY = y;
    final radius = grabRadius * width;
    final r2 = radius * radius;
    var count = 0;
    var nearest = -1;
    var best = double.infinity;

    for (var n = 0; n < nodeCount; n++) {
      final dx = _x[n] - x, dy = _y[n] - y;
      final d2 = dx * dx + dy * dy;
      if (d2 < best && _baseInv[n] != 0) {
        best = d2;
        nearest = n;
      }
      if (d2 >= r2 || _baseInv[n] == 0) continue;
      final t = 1 - math.sqrt(d2) / radius;
      final w = t * t * (3 - 2 * t);
      if (w < 0.02) continue;
      _heldIdx[count] = n;
      _heldW[count] = w;
      count++;
    }
    if (count == 0 && nearest >= 0) {
      _heldIdx[0] = nearest;
      _heldW[0] = 1;
      count = 1;
    }
    if (count == 0) return;

    // Rip order: remaining nails, nearest to the finger first.
    final order = <int>[];
    for (var i = 0; i < _nail.length; i++) {
      if (_baseInv[_nail[i]] == 0) order.add(i);
    }
    order.sort((int a, int b) {
      final na = _nail[a], nb = _nail[b];
      final da = (_x[na] - x) * (_x[na] - x) + (_y[na] - y) * (_y[na] - y);
      final db = (_x[nb] - x) * (_x[nb] - x) + (_y[nb] - y) * (_y[nb] - y);
      return da.compareTo(db);
    });
    _ripCount = order.length;
    _ripped = 0;
    for (var i = 0; i < order.length; i++) {
      _ripOrder[i] = order[i];
    }

    _heldCount = count;
    _heldFor = 0;
    _startX = _targetX = _fx = x;
    _startY = _targetY = _fy = y;
    for (var i = 0; i < count; i++) {
      final n = _heldIdx[i];
      _heldX0[i] = _x[n];
      _heldY0[i] = _y[n];
      _invMass[n] = _baseInv[n] * (1 - _heldW[i]);
    }
  }

  /// Moves the finger to ([x], [y]).
  void dragTo(double x, double y) {
    if (_heldCount == 0) return;
    _targetX = x;
    _targetY = y;
  }

  /// Lets go of the grip. Its velocity stays with the fabric.
  void release() {
    for (var i = 0; i < _heldCount; i++) {
      final n = _heldIdx[i];
      _invMass[n] = _baseInv[n];
    }
    _heldCount = 0;
    _heldFor = 0;
  }

  /// Fills [vertices], [modulateColors] and [highlightColors] from the
  /// current state: a perspective projection plus per-node two-sided
  /// Lambert shading with an ambient floor.
  void project() {
    final camera = math.max(width, height) * _camera;
    final cx = width * 0.5, cy = height * 0.5;

    for (var n = 0; n < nodeCount; n++) {
      final depth = math.max(camera - _z[n], camera * 0.25);
      final scale = camera / depth;
      vertices[n * 2] = cx + (_x[n] - cx) * scale;
      vertices[n * 2 + 1] = cy + (_y[n] - cy) * scale;
    }

    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= cols; c++) {
        final n = r * stride + c;
        final left = c > 0 ? n - 1 : n;
        final right = c < cols ? n + 1 : n;
        final above = r > 0 ? n - stride : n;
        final below = r < rows ? n + stride : n;

        final ax = _x[right] - _x[left];
        final ay = _y[right] - _y[left];
        final az = _z[right] - _z[left];
        final dx = _x[below] - _x[above];
        final dy = _y[below] - _y[above];
        final dz = _z[below] - _z[above];

        var nx = ay * dz - az * dy;
        var ny = az * dx - ax * dz;
        var nz = ax * dy - ay * dx;
        final len = math.sqrt(nx * nx + ny * ny + nz * nz);
        if (len < 1e-5) {
          modulateColors[n] = 0xFFFFFFFF;
          highlightColors[n] = 0x00FFFFFF;
          continue;
        }
        // Two-sided: a face seen from behind is lit like one seen from front.
        final flip = nz < 0 ? -1.0 : 1.0;
        nx = nx / len * flip;
        ny = ny / len * flip;
        nz = nz / len * flip;

        final lambert = nx * _lightX + ny * _lightY + nz * _lightZ - _lightZ;
        final sheen = lambert > 0 ? lambert * lambert * _sheen : 0.0;
        final level = math.max(-1.0, math.min(1.0, (lambert + sheen) * _shadeGain));

        if (level > 0) {
          modulateColors[n] = 0xFFFFFFFF;
          highlightColors[n] =
          (math.min(255, (level * 0.8 * 255).toInt()) << 24) | 0x00FFFFFF;
        } else {
          final g = 255 - (-level * _maxDarken * 255).toInt();
          modulateColors[n] = 0xFF000000 | (g << 16) | (g << 8) | g;
          highlightColors[n] = 0x00FFFFFF;
        }
      }
    }
  }
}*/


/*
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

/// Which edge of the sheet is nailed to the wall.
enum ClothEdge {
  /// Hangs from the top edge.
  top,

  /// Hangs from the bottom edge.
  bottom,

  /// Hangs from the left edge (swipe-style rows).
  left,

  /// Hangs from the right edge.
  right,
}

/// A woven sheet simulated as a 3D mass-spring cloth, nailed along one edge.
///
/// Pure Dart (no Flutter imports) so it can be unit-tested. Units are logical
/// pixels and seconds, y points down, and **+z points toward the viewer**.
///
/// Two personalities:
/// * **Hanging cloth** (`elastic: false`): gravity and a faint breeze act, the
///   nails can tear out one by one, and once all are gone the sheet falls.
/// * **Elastic sheet** (`elastic: true`): the nailed edge never gives way, no
///   gravity; every node is also pulled gently back to its home position, so
///   the sheet stretches under a finger and wobbles back like jelly.
///
/// What keeps it smooth and natural:
/// * a finger takes a *soft* grip on a patch of nodes (smoothstep weights),
///   not one node, so the fabric bulges instead of tenting into a spike;
/// * the finger position is low-pass filtered, so touch sampling jitter and
///   120 Hz vs 60 Hz sampling never reach the cloth;
/// * Verlet integration is *time-corrected* (velocity rescaled by
///   `dt / previousDt`) and damping is per second, not per frame;
/// * the grip hands its velocity to the fabric on release, so a flick keeps
///   flying;
/// * constraint passes alternate direction, so no side is favoured;
/// * shading is two-sided with an ambient floor: no black faces;
/// * all state lives in flat typed lists; nothing is allocated per frame.
class ClothSheet {
  /// Builds a flat sheet [width] x [height] with [columns] cells across.
  ClothSheet({
    required this.width,
    required this.height,
    int columns = 22,
    this.pin = ClothEdge.top,
    this.elastic = false,
    double grabRadius = 0.35,
  })  : assert(columns >= 3),
        assert(width > 0 && height > 0),
        cols = columns,
        rows = math.max(4, math.min(80, (columns * height / width).round())),
        grabRadius = grabRadius.clamp(0.05, 3.0).toDouble() {
    _build();
    reset();
  }

  // Spring stiffness: structural along the weave, shear across diagonals,
  // bend two nodes out. Their balance is the fabric.
  static const double _structural = 1.0;
  static const double _shear = 0.45;
  static const double _bend = 0.2;
  static const int _iterations = 8;

  // Tuned for a ~390 dp wide screen; all in logical pixels.
  static const double _gravity = 900;
  static const double _damping = 0.982; // per 1/60 s, hanging
  static const double _elasticDamping = 0.86; // per 1/60 s, soft (about zeta 0.55)
  static const double _airDrag = 0.97; // extra, on z only
  static const double _homePull = 80; // 1/s^2, soft mode only (omega 8.9 rad/s)
  static const double _softRamp = 5; // 1/s: how fast gravity fades out / home pull fades in
  static const double _windForce = 70;
  // Two planar waves travelling in different directions: long, soft folds
  // that sweep across the sheet (a sin*cos product would make round blobs).
  static const double _waveKx1 = 0.0105, _waveKy1 = 0.0062, _waveSpeed1 = 2.1;
  static const double _waveKx2 = -0.0048, _waveKy2 = 0.0091, _waveSpeed2 = 1.5;
  static const double _breezeBias = 0.35;

  static const double _pinchDepth = 0.12; // of width
  static const double _pinchRiseSeconds = 0.3;
  static const double _fingerFollowRate = 40; // 1/s low-pass
  static const double _maxStepTravel = 0.05; // of the longer side
  static const double _camera = 2.2; // of the longer side

  static const double _lightX = -0.35;
  static const double _lightY = -0.54;
  static const double _lightZ = 0.76;
  static const double _shadeGain = 1.35;
  static const double _relief = 1.8; // lifts gentle folds into light bands
  static const double _sheen = 1.4;
  static const double _maxDarken = 0.5; // darkest a face gets: 50 % bright

  static const double _minStep = 1 / 240;
  static const double _maxStep = 1 / 24;

  /// Sheet width in logical pixels.
  final double width;

  /// Sheet height in logical pixels.
  final double height;

  /// Cells across (nodes across is `cols + 1`).
  final int cols;

  /// Cells down (derived so cells stay roughly square).
  final int rows;

  /// The nailed edge.
  final ClothEdge pin;

  /// Elastic (stretch and snap back, nails never tear) instead of hanging.
  final bool elastic;

  /// Radius of a finger's grip, as a fraction of the width. Small is a local
  /// bump; `1.0` or more moves nearly the whole sheet.
  final double grabRadius;

  /// Nodes per row.
  late final int stride = cols + 1;

  /// Total node count.
  late final int nodeCount = stride * (rows + 1);

  late final double _cellW = width / cols;
  late final double _cellH = height / rows;

  late final Float32List _x = Float32List(nodeCount);
  late final Float32List _y = Float32List(nodeCount);
  late final Float32List _z = Float32List(nodeCount);
  late final Float32List _prevX = Float32List(nodeCount);
  late final Float32List _prevY = Float32List(nodeCount);
  late final Float32List _prevZ = Float32List(nodeCount);
  late final Float32List _invMass = Float32List(nodeCount);
  late final Float32List _baseInv = Float32List(nodeCount);
  late final Float32List _homeX = Float32List(nodeCount);
  late final Float32List _homeY = Float32List(nodeCount);

  late final Int32List _springA;
  late final Int32List _springB;
  late final Float32List _springRest;
  late final Float32List _springK;

  late final Int32List _nail;
  late final Int32List _nailInward;
  late final double _nailLimitUnit;

  // Ripping: nails nearest the finger let go first as the pull grows.
  late final Int32List _ripOrder = Int32List(_nail.length);
  int _ripCount = 0;
  int _ripped = 0;
  bool _ripCommitted = false;
  bool _detached = false;
  double _detachClock = 0;
  double _ripClock = 0;
  double _lastGrabX = 0, _lastGrabY = 0;


  // The finger's soft grip.
  late final Int32List _heldIdx = Int32List(nodeCount);
  late final Float32List _heldW = Float32List(nodeCount);
  late final Float32List _heldX0 = Float32List(nodeCount);
  late final Float32List _heldY0 = Float32List(nodeCount);
  int _heldCount = 0;
  double _heldFor = 0;
  double _startX = 0, _startY = 0;
  double _targetX = 0, _targetY = 0;
  double _fx = 0, _fy = 0;

  /// Projected node positions `x0, y0, x1, y1, ...` ready for
  /// `Vertices.raw`. Valid after [project].
  late final Float32List vertices = Float32List(meshCount * 2);

  /// Per-vertex ARGB gray that darkens the texture (use with `modulate`).
  late final Int32List modulateColors = Int32List(meshCount);

  /// Per-vertex ARGB white with alpha: the specular sheen on top.
  late final Int32List highlightColors = Int32List(meshCount);

  late final Float32List _level = Float32List(meshCount);
  late final Float32List _mx = Float32List(meshCount);
  late final Float32List _my = Float32List(meshCount);
  late final Float32List _mz = Float32List(meshCount);
  late final Float32List _hx = Float32List((rows + 1) * meshStride);
  late final Float32List _hy = Float32List((rows + 1) * meshStride);
  late final Float32List _hz = Float32List((rows + 1) * meshStride);

  /// Render mesh: every physics cell is drawn as [sub] x [sub] smaller cells
  /// on a Catmull-Rom surface through the nodes, so folds are curved, not
  /// stair-stepped, and the lighting is smooth.
  late final int sub = _pickSub();
  late final int meshCols = cols * sub;
  late final int meshRows = rows * sub;
  late final int meshStride = meshCols + 1;
  late final int meshCount = meshStride * (meshRows + 1);

  int _pickSub() {
    for (final s in const [3, 2]) {
      if ((cols * s + 1) * (rows * s + 1) <= 60000) return s;
    }
    return 1;
  }

  /// Two triangles per cell.
  late final Uint16List indices;

  double _time = 0;
  double _lastDt = 1 / 60;
  int _nailsLeft = 0;
  bool _gone = false;
  bool _returning = false;
  double _soft = 0; // 0 = hanging cloth, 1 = elastic/returning; blended, never switched

  /// Whether any nail still holds.
  bool get anyPinned => _nailsLeft > 0;

  /// Whether the whole sheet has fallen off the screen.
  bool get gone => _gone;

  /// Whether the sheet is springing back to its flat home shape
  /// ([beginReturn]); true until the next [grab] or [reset].
  bool get returning => _returning;

  /// A rip has started: the nails will all let go within a fraction of a
  /// second whatever the finger does.
  bool get ripCommitted => _ripCommitted;

  /// Where the finger last took hold (sheet coordinates).
  Offset get lastGrab => Offset(_lastGrabX, _lastGrabY);

  /// Average displacement of the nodes from their home positions.
  Offset get meanShift {
    var sx = 0.0, sy = 0.0;
    for (var n = 0; n < nodeCount; n++) {
      sx += _x[n] - _homeX[n];
      sy += _y[n] - _homeY[n];
    }
    return Offset(sx / nodeCount, sy / nodeCount);
  }

  /// Average node velocity in px/s.
  Offset get meanVelocity {
    var vx = 0.0, vy = 0.0;
    for (var n = 0; n < nodeCount; n++) {
      vx += _x[n] - _prevX[n];
      vy += _y[n] - _prevY[n];
    }
    final k = 1 / (nodeCount * _lastDt);
    return Offset(vx * k, vy * k);
  }

  /// Whether a finger currently holds the sheet.
  bool get isHeld => _heldCount > 0;

  void _build() {
    final a = <int>[], b = <int>[];
    final rest = <double>[], k = <double>[];

    void link(int fromRow, int fromCol, int toRow, int toCol, double stiffness) {
      if (toRow > rows || toCol > cols || toCol < 0) return;
      final sx = (toCol - fromCol) * _cellW;
      final sy = (toRow - fromRow) * _cellH;
      a.add(fromRow * stride + fromCol);
      b.add(toRow * stride + toCol);
      rest.add(math.sqrt(sx * sx + sy * sy));
      k.add(stiffness);
    }

    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= cols; c++) {
        link(r, c, r, c + 1, _structural);
        link(r, c, r + 1, c, _structural);
        link(r, c, r + 1, c + 1, _shear);
        if (c > 0) link(r, c, r + 1, c - 1, _shear);
        link(r, c, r, c + 2, _bend);
        link(r, c, r + 2, c, _bend);
      }
    }
    _springA = Int32List.fromList(a);
    _springB = Int32List.fromList(b);
    _springRest = Float32List.fromList(rest);
    _springK = Float32List.fromList(k);

    final idx = <int>[];
    for (var r = 0; r < meshRows; r++) {
      for (var c = 0; c < meshCols; c++) {
        final i = r * meshStride + c;
        idx
          ..add(i)
          ..add(i + 1)
          ..add(i + meshStride)
          ..add(i + 1)
          ..add(i + meshStride + 1)
          ..add(i + meshStride);
      }
    }
    indices = Uint16List.fromList(idx);

    final nail = <int>[], inward = <int>[];
    switch (pin) {
      case ClothEdge.top:
        for (var c = 0; c <= cols; c++) {
          nail.add(c);
          inward.add(c + stride);
        }
        _nailLimitUnit = _cellH;
      case ClothEdge.bottom:
        for (var c = 0; c <= cols; c++) {
          nail.add(rows * stride + c);
          inward.add((rows - 1) * stride + c);
        }
        _nailLimitUnit = _cellH;
      case ClothEdge.left:
        for (var r = 0; r <= rows; r++) {
          nail.add(r * stride);
          inward.add(r * stride + 1);
        }
        _nailLimitUnit = _cellW;
      case ClothEdge.right:
        for (var r = 0; r <= rows; r++) {
          nail.add(r * stride + cols);
          inward.add(r * stride + cols - 1);
        }
        _nailLimitUnit = _cellW;
    }
    _nail = Int32List.fromList(nail);
    _nailInward = Int32List.fromList(inward);
  }

  /// Nails the sheet back up, flat and at rest.
  void reset() {
    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= cols; c++) {
        final n = r * stride + c;
        _x[n] = _homeX[n] = c * _cellW;
        _y[n] = _homeY[n] = r * _cellH;
        _z[n] = 0;
        _prevX[n] = _x[n];
        _prevY[n] = _y[n];
        _prevZ[n] = 0;
        _baseInv[n] = 1;
        _invMass[n] = 1;
      }
    }
    for (final n in _nail) {
      _baseInv[n] = 0;
      _invMass[n] = 0;
    }
    _nailsLeft = _nail.length;
    _heldCount = 0;
    _heldFor = 0;
    _time = 0;
    _lastDt = 1 / 60;
    _gone = false;
    _returning = false;
    _ripCommitted = false;
    _detached = false;
    _detachClock = 0;
    _ripClock = 0;
    _ripCount = 0;
    _ripped = 0;
    _soft = elastic ? 1 : 0;
  }

  /// Pulls every nail at once (no effect on an [elastic] sheet).
  void unpin() {
    if (elastic) return;
    for (var n = 0; n < nodeCount; n++) {
      _baseInv[n] = 1;
      _invMass[n] = 1;
    }
    _nailsLeft = 0;
    // Restore the weights of any grip in progress.
    for (var i = 0; i < _heldCount; i++) {
      _invMass[_heldIdx[i]] = 1 - _heldW[i];
    }
  }

  /// Stops gravity and wind and springs every node back to its flat home
  /// position, nails that tore out included. Check [atRest] to know when it
  /// has arrived. The next [grab] cancels it.
  void beginReturn() {
    if (_gone || _ripCommitted || _nailsLeft == 0) return;
    _returning = true;
  }

  /// Advances the simulation by [dt] seconds (clamped to a sane range).
  ///
  /// [tearAt] is how far a nail's spring may stretch (in cells) before the
  /// nail pulls out; `0` disables tearing. Ignored when [elastic].
  ///
  /// [tearPull] is a second, more predictable way to tear: once the finger has
  /// pulled the sheet away from its nailed edge by `tearPull` times the sheet's
  /// size along that direction, the nails start letting go, nearest to the
  /// finger first, and all are gone after another half of that distance.
  /// `0` disables it.
  void step(double dt,
      {double wind = 1.0, double tearAt = 1.45, double tearPull = 0}) {
    final h = math.max(_minStep, math.min(_maxStep, dt));
    _time += h;
    if (_detached) _detachClock += h;
    // Gravity fades out and the home pull fades in over about 0.4 s instead of
    // switching, so beginning a return never jerks the fabric.
    final softTarget = (elastic || _returning) ? 1.0 : 0.0;
    _soft += (softTarget - _soft) * (1 - math.exp(-_softRamp * h));
    if ((softTarget - _soft).abs() < 0.002) _soft = softTarget;
    _followFinger(h);
    _integrate(h, wind);
    for (var i = 0; i < _iterations; i++) {
      _relax(i.isOdd);
    }
    if (!elastic && !_returning) {
      if (tearPull > 0) _rip(tearPull, h);
      if (tearAt > 0) _tear(tearAt);
      // Torn completely free: the finger must not carry the piece along.
      // The grip lets go and the piece keeps the speed it had.
      if (_nailsLeft == 0 && _heldCount > 0) release();
      if (_nailsLeft == 0 && !_detached) _detach();
    }
    if (!elastic && _nailsLeft == 0 && !_gone) _gone = _hasLeftScreen();
    _lastDt = h;
  }

  void _followFinger(double dt) {
    if (_heldCount == 0) return;
    _heldFor = math.min(1.0, _heldFor + dt / _pinchRiseSeconds);

    final k = 1 - math.exp(-_fingerFollowRate * dt);
    final px = _fx, py = _fy;
    _fx += (_targetX - _fx) * k;
    _fy += (_targetY - _fy) * k;
    final fvx = _fx - px, fvy = _fy - py;
    final dx = _fx - _startX, dy = _fy - _startY;
    final lift = _pinchDepth * width * _heldFor;

    for (var i = 0; i < _heldCount; i++) {
      final n = _heldIdx[i];
      final w = _heldW[i];
      final tx = _heldX0[i] + dx;
      final ty = _heldY0[i] + dy;
      final nx = _x[n] + (tx - _x[n]) * w;
      final ny = _y[n] + (ty - _y[n]) * w;
      final nz = _z[n] + (lift - _z[n]) * w;
      // Hand the finger's velocity to the fabric so releasing flings it.
      _prevX[n] = nx - fvx * w;
      _prevY[n] = ny - fvy * w;
      _prevZ[n] = _z[n];
      _x[n] = nx;
      _y[n] = ny;
      _z[n] = nz;
    }
  }

  void _integrate(double dt, double wind) {
    final ratio = math.max(0.5, math.min(2.0, dt / _lastDt));
    final steps60 = dt * 60;
    final s = _soft;
    final damp = math
        .pow(_damping + (_elasticDamping - _damping) * s, steps60)
        .toDouble();
    final dragZ = math.pow(_airDrag, steps60).toDouble();
    final dt2 = dt * dt;
    // For half a second after tearing free, sideways motion is damped hard so
    // the stretched fabric cannot recoil sideways: the piece falls straight.
    final sideways = _detached && _detachClock < 0.5
        ? math.pow(0.86, steps60).toDouble()
        : 1.0;
    final windy = wind != 0 && s < 0.999;
    final gravity = _gravity * (1 - s);
    final home = _homePull * s * s; // eases in
    final vMax = math.max(width, height) * _maxStepTravel;

    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= cols; c++) {
        final n = r * stride + c;
        if (_invMass[n] == 0) continue;

        var vx = (_x[n] - _prevX[n]) * ratio * damp * sideways;
        var vy = (_y[n] - _prevY[n]) * ratio * damp;
        var vz = (_z[n] - _prevZ[n]) * ratio * damp * dragZ;
        final speed = math.sqrt(vx * vx + vy * vy + vz * vz);
        if (speed > vMax) {
          final limit = vMax / speed;
          vx *= limit;
          vy *= limit;
          vz *= limit;
        }

        _prevX[n] = _x[n];
        _prevY[n] = _y[n];
        _prevZ[n] = _z[n];

        final breeze =
        windy
            ? wind *
            (1 - s) *
            _windForce *
            (_wave(c * _cellW, r * _cellH) + _breezeBias)
            : 0.0;

        _x[n] += vx - home * (_x[n] - _homeX[n]) * dt2;
        _y[n] += vy + gravity * dt2 - home * (_y[n] - _homeY[n]) * dt2;
        _z[n] += vz + breeze * dt2 - home * _z[n] * dt2;
      }
    }
  }

  void _relax(bool backwards) {
    final n = _springA.length;
    for (var i = 0; i < n; i++) {
      final s = backwards ? n - 1 - i : i;
      final a = _springA[s], b = _springB[s];
      final ma = _invMass[a], mb = _invMass[b];
      final total = ma + mb;
      if (total == 0) continue;

      final dx = _x[b] - _x[a];
      final dy = _y[b] - _y[a];
      final dz = _z[b] - _z[a];
      final dist = math.sqrt(dx * dx + dy * dy + dz * dz);
      if (dist < 1e-4) continue;

      final corr = (dist - _springRest[s]) / dist * _springK[s] / total;
      final sa = corr * ma, sb = corr * mb;
      _x[a] += dx * sa;
      _y[a] += dy * sa;
      _z[a] += dz * sa;
      _x[b] -= dx * sb;
      _y[b] -= dy * sb;
      _z[b] -= dz * sb;
    }
  }

  void _rip(double fraction, double dt) {
    if (_ripCount == 0 || _ripped >= _ripCount) return;
    if (_heldCount == 0 && !_ripCommitted) return;
    var fingerTarget = 0;
    if (_heldCount > 0) {
      final double pulled;
      final double extent;
      switch (pin) {
        case ClothEdge.top:
          pulled = _fy - _startY;
          extent = height;
        case ClothEdge.bottom:
          pulled = _startY - _fy;
          extent = height;
        case ClothEdge.left:
          pulled = _fx - _startX;
          extent = width;
        case ClothEdge.right:
          pulled = _startX - _fx;
          extent = width;
      }
      final start = fraction * extent;
      final progress =
      math.max(0.0, math.min(1.0, (pulled - start) / (start * 0.5)));
      fingerTarget = (progress * _ripCount).ceil();
      if (progress > 0) _ripCommitted = true;
    }
    // Once a rip has started it unzips by itself (0.3 s end to end): a tear
    // does not stop because the hand slowed down.
    var target = fingerTarget;
    if (_ripCommitted) {
      _ripClock += dt;
      target = math.max(target, (math.min(1.0, _ripClock / 0.3) * _ripCount).ceil());
    }
    while (_ripped < target) {
      final nail = _nail[_ripOrder[_ripped++]];
      if (_baseInv[nail] != 0) continue;
      _baseInv[nail] = 1;
      _invMass[nail] = 1;
      _nailsLeft--;
    }
  }

  /// The moment the last nail lets go. The stretched fabric would recoil
  /// toward the nailed side and slide sideways, and a flick could send it
  /// upward. A piece that has been torn off falls: remove the sideways drift
  /// and any upward motion of the whole piece (shape changes are untouched).
  void _detach() {
    _detached = true;
    var vx = 0.0, vy = 0.0;
    for (var n = 0; n < nodeCount; n++) {
      vx += _x[n] - _prevX[n];
      vy += _y[n] - _prevY[n];
    }
    vx /= nodeCount;
    vy = math.min(0.0, vy / nodeCount);
    for (var n = 0; n < nodeCount; n++) {
      _prevX[n] += vx;
      _prevY[n] += vy;
    }
  }

  void _tear(double threshold) {
    if (_nailsLeft == 0) return;
    final limit = _nailLimitUnit * threshold;
    var remaining = 0;
    for (var i = 0; i < _nail.length; i++) {
      final nail = _nail[i];
      if (_baseInv[nail] != 0) continue;
      final inward = _nailInward[i];
      final dx = _x[inward] - _x[nail];
      final dy = _y[inward] - _y[nail];
      final dz = _z[inward] - _z[nail];
      if (math.sqrt(dx * dx + dy * dy + dz * dz) > limit) {
        _baseInv[nail] = 1;
        _invMass[nail] = 1;
      } else {
        remaining++;
      }
    }
    _nailsLeft = remaining;
  }

  /// Whether every node is back home and still (elastic sheets: time to
  /// swap the live widget back in and stop simulating).
  bool get atRest {
    if (_heldCount > 0 || _soft < 0.99) return false;
    for (var n = 0; n < nodeCount; n++) {
      if ((_x[n] - _homeX[n]).abs() > 0.1 ||
          (_y[n] - _homeY[n]).abs() > 0.1 ||
          _z[n].abs() > 0.1 ||
          (_x[n] - _prevX[n]).abs() > 0.02 ||
          (_y[n] - _prevY[n]).abs() > 0.02) {
        return false;
      }
    }
    return true;
  }

  bool _hasLeftScreen() {
    // Every node is well outside the original rectangle (half the longer side
    // of margin), so a short row visibly falls away before it counts as gone.
    final m = math.max(width, height) * 0.5;
    for (var n = 0; n < nodeCount; n++) {
      if (_x[n] >= -m && _x[n] <= width + m && _y[n] >= -m && _y[n] <= height + m) {
        return false;
      }
    }
    return true;
  }

  /// Takes a soft grip on the patch of fabric around ([x], [y]).
  ///
  /// Nodes keep their offset from the finger, so grabbing never makes the
  /// sheet jump. Nailed nodes stay nailed: pulling strains them instead.
  void grab(double x, double y) {
    _returning = false;
    _lastGrabX = x;
    _lastGrabY = y;
    final radius = grabRadius * width;
    final r2 = radius * radius;
    var count = 0;
    var nearest = -1;
    var best = double.infinity;

    for (var n = 0; n < nodeCount; n++) {
      final dx = _x[n] - x, dy = _y[n] - y;
      final d2 = dx * dx + dy * dy;
      if (d2 < best && _baseInv[n] != 0) {
        best = d2;
        nearest = n;
      }
      if (d2 >= r2 || _baseInv[n] == 0) continue;
      final t = 1 - math.sqrt(d2) / radius;
      final w = t * t * (3 - 2 * t);
      if (w < 0.02) continue;
      _heldIdx[count] = n;
      _heldW[count] = w;
      count++;
    }
    if (count == 0 && nearest >= 0) {
      _heldIdx[0] = nearest;
      _heldW[0] = 1;
      count = 1;
    }
    if (count == 0) return;

    // Rip order: remaining nails, nearest to the finger first.
    final order = <int>[];
    for (var i = 0; i < _nail.length; i++) {
      if (_baseInv[_nail[i]] == 0) order.add(i);
    }
    order.sort((int a, int b) {
      final na = _nail[a], nb = _nail[b];
      final da = (_x[na] - x) * (_x[na] - x) + (_y[na] - y) * (_y[na] - y);
      final db = (_x[nb] - x) * (_x[nb] - x) + (_y[nb] - y) * (_y[nb] - y);
      return da.compareTo(db);
    });
    _ripCount = order.length;
    _ripped = 0;
    for (var i = 0; i < order.length; i++) {
      _ripOrder[i] = order[i];
    }

    _heldCount = count;
    _heldFor = 0;
    _startX = _targetX = _fx = x;
    _startY = _targetY = _fy = y;
    for (var i = 0; i < count; i++) {
      final n = _heldIdx[i];
      _heldX0[i] = _x[n];
      _heldY0[i] = _y[n];
      _invMass[n] = _baseInv[n] * (1 - _heldW[i]);
    }
  }

  /// Moves the finger to ([x], [y]).
  void dragTo(double x, double y) {
    if (_heldCount == 0) return;
    _targetX = x;
    _targetY = y;
  }

  /// Lets go of the grip. Its velocity stays with the fabric.
  void release() {
    for (var i = 0; i < _heldCount; i++) {
      final n = _heldIdx[i];
      _invMass[n] = _baseInv[n];
    }
    _heldCount = 0;
    _heldFor = 0;
  }

  static double _tanh(double v) {
    if (v > 12) return 1;
    if (v < -12) return -1;
    final e = math.exp(2 * v);
    return (e - 1) / (e + 1);
  }

  double _wave(double px, double py) =>
      0.65 * math.sin(px * _waveKx1 + py * _waveKy1 - _time * _waveSpeed1) +
          0.35 * math.sin(px * _waveKx2 + py * _waveKy2 - _time * _waveSpeed2);

  static double _cr(double p0, double p1, double p2, double p3, double t) =>
      0.5 *
          (2 * p1 +
              (p2 - p0) * t +
              (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t +
              (3 * p1 - p0 - 3 * p2 + p3) * t * t * t);

  /// Fills [vertices], [modulateColors] and [highlightColors] for the render
  /// mesh: a smooth surface through the nodes, perspective projection, then
  /// per-vertex two-sided Lambert light with a sheen.
  void project() {
    final camera = math.max(width, height) * _camera;
    final cx = width * 0.5, cy = height * 0.5;
    final ms = meshStride;

    // Surface pass 1: along each node row, interpolate to the fine columns.
    for (var r = 0; r <= rows; r++) {
      final base = r * stride;
      for (var f = 0; f <= meshCols; f++) {
        final u = f / sub;
        var i = u.floor();
        if (i >= cols) i = cols - 1;
        final t = u - i;
        final i0 = base + (i > 0 ? i - 1 : 0);
        final i1 = base + i;
        final i2 = base + i + 1;
        final i3 = base + (i + 2 <= cols ? i + 2 : cols);
        final o = r * ms + f;
        _hx[o] = _cr(_x[i0], _x[i1], _x[i2], _x[i3], t);
        _hy[o] = _cr(_y[i0], _y[i1], _y[i2], _y[i3], t);
        _hz[o] = _cr(_z[i0], _z[i1], _z[i2], _z[i3], t);
      }
    }

    // Surface pass 2: down the fine columns; also project to the screen.
    final zl = camera * 0.4;
    for (var fr = 0; fr <= meshRows; fr++) {
      final v = fr / sub;
      var j = v.floor();
      if (j >= rows) j = rows - 1;
      final t = v - j;
      final j0 = (j > 0 ? j - 1 : 0) * ms;
      final j1 = j * ms;
      final j2 = (j + 1) * ms;
      final j3 = (j + 2 <= rows ? j + 2 : rows) * ms;
      for (var f = 0; f <= meshCols; f++) {
        final m = fr * ms + f;
        final x = _cr(_hx[j0 + f], _hx[j1 + f], _hx[j2 + f], _hx[j3 + f], t);
        final y = _cr(_hy[j0 + f], _hy[j1 + f], _hy[j2 + f], _hy[j3 + f], t);
        final z = _cr(_hz[j0 + f], _hz[j1 + f], _hz[j2 + f], _hz[j3 + f], t);
        _mx[m] = x;
        _my[m] = y;
        _mz[m] = z;
        // Soft-limit z so a fold swinging toward the lens cannot throw a
        // vertex far off screen.
        final zs = zl * _tanh(z / zl);
        final scale = camera / (camera - zs);
        vertices[m * 2] = cx + (x - cx) * scale;
        vertices[m * 2 + 1] = cy + (y - cy) * scale;
      }
    }

    // Light pass 1: level per vertex from its surface normal.
    for (var r = 0; r <= meshRows; r++) {
      for (var c = 0; c <= meshCols; c++) {
        final n = r * ms + c;
        final left = c > 0 ? n - 1 : n;
        final right = c < meshCols ? n + 1 : n;
        final above = r > 0 ? n - ms : n;
        final below = r < meshRows ? n + ms : n;

        final ax = _mx[right] - _mx[left];
        final ay = _my[right] - _my[left];
        final az = _mz[right] - _mz[left];
        final dx = _mx[below] - _mx[above];
        final dy = _my[below] - _my[above];
        final dz = _mz[below] - _mz[above];

        var nx = ay * dz - az * dy;
        var ny = az * dx - ax * dz;
        var nz = ax * dy - ay * dx;
        final len = math.sqrt(nx * nx + ny * ny + nz * nz);
        if (len < 1e-6) {
          _level[n] = 0;
          continue;
        }
        // Two-sided without a jump: |n.L| is continuous where the surface
        // turns over, so folds crease smoothly.
        nx = nx / len * _relief;
        ny = ny / len * _relief;
        nz = nz / len;
        final rl = math.sqrt(nx * nx + ny * ny + nz * nz);
        final lambert =
            (nx * _lightX + ny * _lightY + nz * _lightZ).abs() / rl - _lightZ;
        final sheen = lambert > 0 ? lambert * lambert * _sheen : 0.0;
        _level[n] = math.max(-1.0, math.min(1.0, (lambert + sheen) * _shadeGain));
      }
    }

    // Light pass 2: 3x3 binomial smoothing, then vertex colours.
    for (var r = 0; r <= meshRows; r++) {
      final r0 = r > 0 ? r - 1 : r, r1 = r < meshRows ? r + 1 : r;
      for (var c = 0; c <= meshCols; c++) {
        final c0 = c > 0 ? c - 1 : c, c1 = c < meshCols ? c + 1 : c;
        double at(int rr, int cc) => _level[rr * ms + cc];
        final level = (at(r0, c0) + 2 * at(r0, c) + at(r0, c1) +
            2 * at(r, c0) + 4 * at(r, c) + 2 * at(r, c1) +
            at(r1, c0) + 2 * at(r1, c) + at(r1, c1)) /
            16;
        final n = r * ms + c;
        if (level > 0) {
          modulateColors[n] = 0xFFFFFFFF;
          highlightColors[n] =
          (math.min(255, (level * 0.8 * 255).toInt()) << 24) | 0x00FFFFFF;
        } else {
          final g = 255 - (-level * _maxDarken * 255).toInt();
          modulateColors[n] = 0xFF000000 | (g << 16) | (g << 8) | g;
          highlightColors[n] = 0x00FFFFFF;
        }
      }
    }
  }
}*/


import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

/// Which edge of the sheet is nailed to the wall.
enum ClothEdge {
  /// Hangs from the top edge.
  top,

  /// Hangs from the bottom edge.
  bottom,

  /// Hangs from the left edge (swipe-style rows).
  left,

  /// Hangs from the right edge.
  right,
}

/// A woven sheet simulated as a 3D mass-spring cloth, nailed along one edge.
///
/// Pure Dart (no Flutter imports) so it can be unit-tested. Units are logical
/// pixels and seconds, y points down, and **+z points toward the viewer**.
///
/// Two personalities:
/// * **Hanging cloth** (`elastic: false`): gravity and a faint breeze act, the
///   nails can tear out one by one, and once all are gone the sheet falls.
/// * **Elastic sheet** (`elastic: true`): the nailed edge never gives way, no
///   gravity; every node is also pulled gently back to its home position, so
///   the sheet stretches under a finger and wobbles back like jelly.
///
/// What keeps it smooth and natural:
/// * a finger takes a *soft* grip on a patch of nodes (smoothstep weights),
///   not one node, so the fabric bulges instead of tenting into a spike;
/// * the finger position is low-pass filtered, so touch sampling jitter and
///   120 Hz vs 60 Hz sampling never reach the cloth;
/// * Verlet integration is *time-corrected* (velocity rescaled by
///   `dt / previousDt`) and damping is per second, not per frame;
/// * the grip hands its velocity to the fabric on release, so a flick keeps
///   flying;
/// * constraint passes alternate direction, so no side is favoured;
/// * shading is two-sided with an ambient floor: no black faces;
/// * all state lives in flat typed lists; nothing is allocated per frame.
class ClothSheet {
  /// Builds a flat sheet [width] x [height] with [columns] cells across.
  ClothSheet({
    required this.width,
    required this.height,
    int columns = 22,
    this.pin = ClothEdge.top,
    this.elastic = false,
    double grabRadius = 0.35,
  })  : assert(columns >= 3),
        assert(width > 0 && height > 0),
        cols = columns,
        rows = math.max(4, math.min(80, (columns * height / width).round())),
        grabRadius = grabRadius.clamp(0.05, 3.0).toDouble() {
    _build();
    reset();
  }

  // Spring stiffness: structural along the weave, shear across diagonals,
  // bend two nodes out. Their balance is the fabric.
  static const double _structural = 1.0;
  static const double _shear = 0.45;
  static const double _bend = 0.45;
  static const int _iterations = 8;

  // Self-collision (layer separation). Two layers of the sheet may not pass
  // through each other: nodes that are close on screen but far apart along
  // the fabric are pushed apart in depth. Sizes are fractions of a cell.
  static const double _collideRadius = 0.95;
  static const double _collideGap = 0.5;
  static const double _collideStrength = 0.5;

  // Tuned for a ~390 dp wide screen; all in logical pixels.
  static const double _gravity = 900;
  static const double _damping = 0.982; // per 1/60 s, hanging
  static const double _elasticDamping = 0.86; // per 1/60 s, soft (about zeta 0.55)
  static const double _airDrag = 0.97; // extra, on z only
  static const double _homePull = 80; // 1/s^2, soft mode only (omega 8.9 rad/s)
  static const double _softRamp = 5; // 1/s: how fast gravity fades out / home pull fades in
  static const double _windForce = 70;
  // Two planar waves travelling in different directions: long, soft folds
  // that sweep across the sheet (a sin*cos product would make round blobs).
  static const double _waveKx1 = 0.0105, _waveKy1 = 0.0062, _waveSpeed1 = 2.1;
  static const double _waveKx2 = -0.0048, _waveKy2 = 0.0091, _waveSpeed2 = 1.5;
  static const double _breezeBias = 0.35;

  static const double _pinchDepth = 0.12; // of width
  static const double _pinchRiseSeconds = 0.3;
  static const double _fingerFollowRate = 40; // 1/s low-pass
  static const double _maxStepTravel = 0.05; // of the longer side
  static const double _camera = 2.2; // of the longer side

  static const double _lightX = -0.35;
  static const double _lightY = -0.54;
  static const double _lightZ = 0.76;
  static const double _shadeGain = 1.35;
  static const double _relief = 1.8; // lifts gentle folds into light bands
  static const double _sheen = 1.4;
  static const double _maxDarken = 0.5; // darkest a face gets: 50 % bright

  static const double _minStep = 1 / 240;
  static const double _maxStep = 1 / 24;

  /// Sheet width in logical pixels.
  final double width;

  /// Sheet height in logical pixels.
  final double height;

  /// Cells across (nodes across is `cols + 1`).
  final int cols;

  /// Cells down (derived so cells stay roughly square).
  final int rows;

  /// The nailed edge.
  final ClothEdge pin;

  /// Elastic (stretch and snap back, nails never tear) instead of hanging.
  final bool elastic;

  /// Radius of a finger's grip, as a fraction of the width. Small is a local
  /// bump; `1.0` or more moves nearly the whole sheet.
  final double grabRadius;

  /// Nodes per row.
  late final int stride = cols + 1;

  /// Total node count.
  late final int nodeCount = stride * (rows + 1);

  late final double _cellW = width / cols;
  late final double _cellH = height / rows;

  late final Float32List _x = Float32List(nodeCount);
  late final Float32List _y = Float32List(nodeCount);
  late final Float32List _z = Float32List(nodeCount);
  late final Float32List _prevX = Float32List(nodeCount);
  late final Float32List _prevY = Float32List(nodeCount);
  late final Float32List _prevZ = Float32List(nodeCount);
  late final Float32List _invMass = Float32List(nodeCount);
  late final Float32List _baseInv = Float32List(nodeCount);
  late final Float32List _homeX = Float32List(nodeCount);
  late final Float32List _homeY = Float32List(nodeCount);

  late final Int32List _springA;
  late final Int32List _springB;
  late final Float32List _springRest;
  late final Float32List _springK;

  late final Int32List _nail;
  late final Int32List _nailInward;
  late final double _nailLimitUnit;

  // Ripping: nails nearest the finger let go first as the pull grows.
  late final Int32List _ripOrder = Int32List(_nail.length);
  int _ripCount = 0;
  int _ripped = 0;
  bool _ripCommitted = false;
  bool _detached = false;
  double _detachClock = 0;
  double _ripClock = 0;
  double _lastGrabX = 0, _lastGrabY = 0;


  // The finger's soft grip.
  late final Int32List _heldIdx = Int32List(nodeCount);
  late final Float32List _heldW = Float32List(nodeCount);
  late final Float32List _heldX0 = Float32List(nodeCount);
  late final Float32List _heldY0 = Float32List(nodeCount);
  int _heldCount = 0;
  double _heldFor = 0;
  double _startX = 0, _startY = 0;
  double _targetX = 0, _targetY = 0;
  double _fx = 0, _fy = 0;

  /// Projected node positions `x0, y0, x1, y1, ...` ready for
  /// `Vertices.raw`. Valid after [project].
  late final Float32List vertices = Float32List(meshCount * 2);

  /// Per-vertex ARGB gray that darkens the texture (use with `modulate`).
  late final Int32List modulateColors = Int32List(meshCount);

  /// Per-vertex ARGB white with alpha: the specular sheen on top.
  late final Int32List highlightColors = Int32List(meshCount);

  late final Float32List _level = Float32List(meshCount);
  late final Float32List _mx = Float32List(meshCount);
  late final Float32List _my = Float32List(meshCount);
  late final Float32List _mz = Float32List(meshCount);
  // Depth sort buffers (painter's algorithm for a sheet that folds over itself).
  static const int _depthBuckets = 512;
  late final int _cellCount = meshCols * meshRows;
  late final Float32List _cellZ = Float32List(_cellCount);
  late final Uint16List _cellKey = Uint16List(_cellCount);
  late final Int32List _order = Int32List(_cellCount);
  final Int32List _bucket = Int32List(_depthBuckets + 1);
  // Spatial hash for [_separate]: the plane is cut into cell-sized squares
  // covering one extra sheet size around the page on every side.
  late final double _gridSize = math.max(_cellW, _cellH);
  late final int _gridW = (3 * width / _gridSize).ceil() + 1;
  late final int _gridH = (3 * height / _gridSize).ceil() + 1;
  late final Int32List _gridHead = Int32List(_gridW * _gridH);
  late final Int32List _gridNext = Int32List(nodeCount);
  late final Int32List _gridCell = Int32List(nodeCount);
  late final Float32List _hx = Float32List((rows + 1) * meshStride);
  late final Float32List _hy = Float32List((rows + 1) * meshStride);
  late final Float32List _hz = Float32List((rows + 1) * meshStride);

  /// Render mesh: every physics cell is drawn as [sub] x [sub] smaller cells
  /// on a Catmull-Rom surface through the nodes, so folds are curved, not
  /// stair-stepped, and the lighting is smooth.
  late final int sub = _pickSub();
  late final int meshCols = cols * sub;
  late final int meshRows = rows * sub;
  late final int meshStride = meshCols + 1;
  late final int meshCount = meshStride * (meshRows + 1);

  int _pickSub() {
    for (final s in const [4, 3, 2]) {
      if ((cols * s + 1) * (rows * s + 1) <= 30000) return s;
    }
    return 1;
  }

  /// Two triangles per cell.
  late final Uint16List indices;

  double _time = 0;
  double _lastDt = 1 / 60;
  int _nailsLeft = 0;
  bool _gone = false;
  bool _returning = false;
  double _soft = 0; // 0 = hanging cloth, 1 = elastic/returning; blended, never switched

  /// Whether any nail still holds.
  bool get anyPinned => _nailsLeft > 0;

  /// Whether the whole sheet has fallen off the screen.
  bool get gone => _gone;

  /// Whether the sheet is springing back to its flat home shape
  /// ([beginReturn]); true until the next [grab] or [reset].
  bool get returning => _returning;

  /// A rip has started: the nails will all let go within a fraction of a
  /// second whatever the finger does.
  bool get ripCommitted => _ripCommitted;

  /// Where the finger last took hold (sheet coordinates).
  Offset get lastGrab => Offset(_lastGrabX, _lastGrabY);

  /// Average displacement of the nodes from their home positions.
  Offset get meanShift {
    var sx = 0.0, sy = 0.0;
    for (var n = 0; n < nodeCount; n++) {
      sx += _x[n] - _homeX[n];
      sy += _y[n] - _homeY[n];
    }
    return Offset(sx / nodeCount, sy / nodeCount);
  }

  /// Average node velocity in px/s.
  Offset get meanVelocity {
    var vx = 0.0, vy = 0.0;
    for (var n = 0; n < nodeCount; n++) {
      vx += _x[n] - _prevX[n];
      vy += _y[n] - _prevY[n];
    }
    final k = 1 / (nodeCount * _lastDt);
    return Offset(vx * k, vy * k);
  }

  /// Whether a finger currently holds the sheet.
  bool get isHeld => _heldCount > 0;

  void _build() {
    final a = <int>[], b = <int>[];
    final rest = <double>[], k = <double>[];

    void link(int fromRow, int fromCol, int toRow, int toCol, double stiffness) {
      if (toRow > rows || toCol > cols || toCol < 0) return;
      final sx = (toCol - fromCol) * _cellW;
      final sy = (toRow - fromRow) * _cellH;
      a.add(fromRow * stride + fromCol);
      b.add(toRow * stride + toCol);
      rest.add(math.sqrt(sx * sx + sy * sy));
      k.add(stiffness);
    }

    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= cols; c++) {
        link(r, c, r, c + 1, _structural);
        link(r, c, r + 1, c, _structural);
        link(r, c, r + 1, c + 1, _shear);
        if (c > 0) link(r, c, r + 1, c - 1, _shear);
        link(r, c, r, c + 2, _bend);
        link(r, c, r + 2, c, _bend);
      }
    }
    _springA = Int32List.fromList(a);
    _springB = Int32List.fromList(b);
    _springRest = Float32List.fromList(rest);
    _springK = Float32List.fromList(k);

    final idx = <int>[];
    for (var r = 0; r < meshRows; r++) {
      for (var c = 0; c < meshCols; c++) {
        final i = r * meshStride + c;
        idx
          ..add(i)
          ..add(i + 1)
          ..add(i + meshStride)
          ..add(i + 1)
          ..add(i + meshStride + 1)
          ..add(i + meshStride);
      }
    }
    indices = Uint16List.fromList(idx);

    final nail = <int>[], inward = <int>[];
    switch (pin) {
      case ClothEdge.top:
        for (var c = 0; c <= cols; c++) {
          nail.add(c);
          inward.add(c + stride);
        }
        _nailLimitUnit = _cellH;
      case ClothEdge.bottom:
        for (var c = 0; c <= cols; c++) {
          nail.add(rows * stride + c);
          inward.add((rows - 1) * stride + c);
        }
        _nailLimitUnit = _cellH;
      case ClothEdge.left:
        for (var r = 0; r <= rows; r++) {
          nail.add(r * stride);
          inward.add(r * stride + 1);
        }
        _nailLimitUnit = _cellW;
      case ClothEdge.right:
        for (var r = 0; r <= rows; r++) {
          nail.add(r * stride + cols);
          inward.add(r * stride + cols - 1);
        }
        _nailLimitUnit = _cellW;
    }
    _nail = Int32List.fromList(nail);
    _nailInward = Int32List.fromList(inward);
  }

  /// Nails the sheet back up, flat and at rest.
  void reset() {
    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= cols; c++) {
        final n = r * stride + c;
        _x[n] = _homeX[n] = c * _cellW;
        _y[n] = _homeY[n] = r * _cellH;
        _z[n] = 0;
        _prevX[n] = _x[n];
        _prevY[n] = _y[n];
        _prevZ[n] = 0;
        _baseInv[n] = 1;
        _invMass[n] = 1;
      }
    }
    for (final n in _nail) {
      _baseInv[n] = 0;
      _invMass[n] = 0;
    }
    _nailsLeft = _nail.length;
    _heldCount = 0;
    _heldFor = 0;
    _time = 0;
    _lastDt = 1 / 60;
    _gone = false;
    _returning = false;
    _ripCommitted = false;
    _detached = false;
    _detachClock = 0;
    _ripClock = 0;
    _ripCount = 0;
    _ripped = 0;
    _soft = elastic ? 1 : 0;
  }

  /// Pulls every nail at once (no effect on an [elastic] sheet).
  void unpin() {
    if (elastic) return;
    for (var n = 0; n < nodeCount; n++) {
      _baseInv[n] = 1;
      _invMass[n] = 1;
    }
    _nailsLeft = 0;
    // Restore the weights of any grip in progress.
    for (var i = 0; i < _heldCount; i++) {
      _invMass[_heldIdx[i]] = 1 - _heldW[i];
    }
  }

  /// Stops gravity and wind and springs every node back to its flat home
  /// position, nails that tore out included. Check [atRest] to know when it
  /// has arrived. The next [grab] cancels it.
  void beginReturn() {
    if (_gone || _ripCommitted || _nailsLeft == 0) return;
    _returning = true;
  }

  /// Advances the simulation by [dt] seconds (clamped to a sane range).
  ///
  /// [tearAt] is how far a nail's spring may stretch (in cells) before the
  /// nail pulls out; `0` disables tearing. Ignored when [elastic].
  ///
  /// [tearPull] is a second, more predictable way to tear: once the finger has
  /// pulled the sheet away from its nailed edge by `tearPull` times the sheet's
  /// size along that direction, the nails start letting go, nearest to the
  /// finger first, and all are gone after another half of that distance.
  /// `0` disables it.
  void step(double dt,
      {double wind = 1.0, double tearAt = 1.45, double tearPull = 0}) {
    final h = math.max(_minStep, math.min(_maxStep, dt));
    _time += h;
    if (_detached) _detachClock += h;
    // Gravity fades out and the home pull fades in over about 0.4 s instead of
    // switching, so beginning a return never jerks the fabric.
    final softTarget = (elastic || _returning) ? 1.0 : 0.0;
    _soft += (softTarget - _soft) * (1 - math.exp(-_softRamp * h));
    if ((softTarget - _soft).abs() < 0.002) _soft = softTarget;
    _followFinger(h);
    _integrate(h, wind);
    for (var i = 0; i < _iterations; i++) {
      _relax(i.isOdd);
      if (i == 2 || i == 5) _separate();
    }
    _separate();
    if (!elastic && !_returning) {
      if (tearPull > 0) _rip(tearPull, h);
      if (tearAt > 0) _tear(tearAt);
      // Torn completely free: the finger must not carry the piece along.
      // The grip lets go and the piece keeps the speed it had.
      if (_nailsLeft == 0 && _heldCount > 0) release();
      if (_nailsLeft == 0 && !_detached) _detach();
    }
    if (!elastic && _nailsLeft == 0 && !_gone) _gone = _hasLeftScreen();
    _lastDt = h;
  }

  void _followFinger(double dt) {
    if (_heldCount == 0) return;
    _heldFor = math.min(1.0, _heldFor + dt / _pinchRiseSeconds);

    final k = 1 - math.exp(-_fingerFollowRate * dt);
    final px = _fx, py = _fy;
    _fx += (_targetX - _fx) * k;
    _fy += (_targetY - _fy) * k;
    final fvx = _fx - px, fvy = _fy - py;
    final dx = _fx - _startX, dy = _fy - _startY;
    final lift = _pinchDepth * width * _heldFor;

    for (var i = 0; i < _heldCount; i++) {
      final n = _heldIdx[i];
      final w = _heldW[i];
      final tx = _heldX0[i] + dx;
      final ty = _heldY0[i] + dy;
      final nx = _x[n] + (tx - _x[n]) * w;
      final ny = _y[n] + (ty - _y[n]) * w;
      final nz = _z[n] + (lift - _z[n]) * w;
      // Hand the finger's velocity to the fabric so releasing flings it.
      _prevX[n] = nx - fvx * w;
      _prevY[n] = ny - fvy * w;
      _prevZ[n] = _z[n];
      _x[n] = nx;
      _y[n] = ny;
      _z[n] = nz;
    }
  }

  void _integrate(double dt, double wind) {
    final ratio = math.max(0.5, math.min(2.0, dt / _lastDt));
    final steps60 = dt * 60;
    final s = _soft;
    final damp = math
        .pow(_damping + (_elasticDamping - _damping) * s, steps60)
        .toDouble();
    final dragZ = math.pow(_airDrag, steps60).toDouble();
    final dt2 = dt * dt;
    // For half a second after tearing free, sideways motion is damped hard so
    // the stretched fabric cannot recoil sideways: the piece falls straight.
    final sideways = _detached && _detachClock < 0.5
        ? math.pow(0.86, steps60).toDouble()
        : 1.0;
    final windy = wind != 0 && s < 0.999;
    final gravity = _gravity * (1 - s);
    final home = _homePull * s * s; // eases in
    final vMax = math.max(width, height) * _maxStepTravel;

    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= cols; c++) {
        final n = r * stride + c;
        if (_invMass[n] == 0) continue;

        var vx = (_x[n] - _prevX[n]) * ratio * damp * sideways;
        var vy = (_y[n] - _prevY[n]) * ratio * damp;
        var vz = (_z[n] - _prevZ[n]) * ratio * damp * dragZ;
        final speed = math.sqrt(vx * vx + vy * vy + vz * vz);
        if (speed > vMax) {
          final limit = vMax / speed;
          vx *= limit;
          vy *= limit;
          vz *= limit;
        }

        _prevX[n] = _x[n];
        _prevY[n] = _y[n];
        _prevZ[n] = _z[n];

        final breeze =
        windy
            ? wind *
            (1 - s) *
            _windForce *
            (_wave(c * _cellW, r * _cellH) + _breezeBias)
            : 0.0;

        _x[n] += vx - home * (_x[n] - _homeX[n]) * dt2;
        _y[n] += vy + gravity * dt2 - home * (_y[n] - _homeY[n]) * dt2;
        _z[n] += vz + breeze * dt2 - home * _z[n] * dt2;
      }
    }
  }

  void _relax(bool backwards) {
    final n = _springA.length;
    for (var i = 0; i < n; i++) {
      final s = backwards ? n - 1 - i : i;
      final a = _springA[s], b = _springB[s];
      final ma = _invMass[a], mb = _invMass[b];
      final total = ma + mb;
      if (total == 0) continue;

      final dx = _x[b] - _x[a];
      final dy = _y[b] - _y[a];
      final dz = _z[b] - _z[a];
      final dist = math.sqrt(dx * dx + dy * dy + dz * dz);
      if (dist < 1e-4) continue;

      final corr = (dist - _springRest[s]) / dist * _springK[s] / total;
      final sa = corr * ma, sb = corr * mb;
      _x[a] += dx * sa;
      _y[a] += dy * sa;
      _z[a] += dz * sa;
      _x[b] -= dx * sb;
      _y[b] -= dy * sb;
      _z[b] -= dz * sb;
    }
  }

  /// Keeps folded layers apart. Without it the sheet folds straight through
  /// itself and a flap ends up half inside the part it lies on.
  void _separate() {
    final size = _gridSize;
    final inv = 1 / size;
    final ox = -width, oy = -height;
    final gw = _gridW, gh = _gridH;
    _gridHead.fillRange(0, _gridHead.length, -1);
    for (var n = 0; n < nodeCount; n++) {
      final gx = ((_x[n] - ox) * inv).floor();
      final gy = ((_y[n] - oy) * inv).floor();
      if (gx < 0 || gy < 0 || gx >= gw || gy >= gh) {
        _gridCell[n] = -1;
        continue;
      }
      final cell = gy * gw + gx;
      _gridCell[n] = cell;
      _gridNext[n] = _gridHead[cell];
      _gridHead[cell] = n;
    }

    final radius = size * _collideRadius;
    final r2 = radius * radius;
    final gap = size * _collideGap;
    for (var n = 0; n < nodeCount; n++) {
      final cell = _gridCell[n];
      if (cell < 0) continue;
      final gy = cell ~/ gw, gx = cell - gy * gw;
      final ra = n ~/ stride, ca = n - ra * stride;
      final wa = _invMass[n];
      for (var yy = gy - 1; yy <= gy + 1; yy++) {
        if (yy < 0 || yy >= gh) continue;
        for (var xx = gx - 1; xx <= gx + 1; xx++) {
          if (xx < 0 || xx >= gw) continue;
          for (var m = _gridHead[yy * gw + xx]; m >= 0; m = _gridNext[m]) {
            if (m <= n) continue;
            final rb = m ~/ stride, cb = m - rb * stride;
            // Close along the fabric: that is the cloth itself, not a layer.
            if ((ra - rb).abs() <= 2 && (ca - cb).abs() <= 2) continue;
            final dx = _x[m] - _x[n], dy = _y[m] - _y[n];
            if (dx * dx + dy * dy >= r2) continue;
            final dz = _z[m] - _z[n];
            final ad = dz.abs();
            if (ad >= gap) continue;
            final wb = _invMass[m];
            final total = wa + wb;
            if (total == 0) continue;
            final dir = dz > 1e-6 ? 1.0 : (dz < -1e-6 ? -1.0 : 1.0);
            final push = (gap - ad) * _collideStrength * dir;
            _z[n] -= push * wa / total;
            _z[m] += push * wb / total;
          }
        }
      }
    }
  }

  void _rip(double fraction, double dt) {
    if (_ripCount == 0 || _ripped >= _ripCount) return;
    if (_heldCount == 0 && !_ripCommitted) return;
    var fingerTarget = 0;
    if (_heldCount > 0) {
      final double pulled;
      final double extent;
      switch (pin) {
        case ClothEdge.top:
          pulled = _fy - _startY;
          extent = height;
        case ClothEdge.bottom:
          pulled = _startY - _fy;
          extent = height;
        case ClothEdge.left:
          pulled = _fx - _startX;
          extent = width;
        case ClothEdge.right:
          pulled = _startX - _fx;
          extent = width;
      }
      final start = fraction * extent;
      final progress =
      math.max(0.0, math.min(1.0, (pulled - start) / (start * 0.5)));
      fingerTarget = (progress * _ripCount).ceil();
      if (progress > 0) _ripCommitted = true;
    }
    // Once a rip has started it unzips by itself (0.3 s end to end): a tear
    // does not stop because the hand slowed down.
    var target = fingerTarget;
    if (_ripCommitted) {
      _ripClock += dt;
      target = math.max(target, (math.min(1.0, _ripClock / 0.3) * _ripCount).ceil());
    }
    while (_ripped < target) {
      final nail = _nail[_ripOrder[_ripped++]];
      if (_baseInv[nail] != 0) continue;
      _baseInv[nail] = 1;
      _invMass[nail] = 1;
      _nailsLeft--;
    }
  }

  /// The moment the last nail lets go. The stretched fabric would recoil
  /// toward the nailed side and slide sideways, and a flick could send it
  /// upward. A piece that has been torn off falls: remove the sideways drift
  /// and any upward motion of the whole piece (shape changes are untouched).
  void _detach() {
    _detached = true;
    var vx = 0.0, vy = 0.0;
    for (var n = 0; n < nodeCount; n++) {
      vx += _x[n] - _prevX[n];
      vy += _y[n] - _prevY[n];
    }
    vx /= nodeCount;
    vy = math.min(0.0, vy / nodeCount);
    for (var n = 0; n < nodeCount; n++) {
      _prevX[n] += vx;
      _prevY[n] += vy;
    }
  }

  void _tear(double threshold) {
    if (_nailsLeft == 0) return;
    final limit = _nailLimitUnit * threshold;
    var remaining = 0;
    for (var i = 0; i < _nail.length; i++) {
      final nail = _nail[i];
      if (_baseInv[nail] != 0) continue;
      final inward = _nailInward[i];
      final dx = _x[inward] - _x[nail];
      final dy = _y[inward] - _y[nail];
      final dz = _z[inward] - _z[nail];
      if (math.sqrt(dx * dx + dy * dy + dz * dz) > limit) {
        _baseInv[nail] = 1;
        _invMass[nail] = 1;
      } else {
        remaining++;
      }
    }
    _nailsLeft = remaining;
  }

  /// Whether every node is back home and still (elastic sheets: time to
  /// swap the live widget back in and stop simulating).
  bool get atRest {
    if (_heldCount > 0 || _soft < 0.99) return false;
    for (var n = 0; n < nodeCount; n++) {
      if ((_x[n] - _homeX[n]).abs() > 0.1 ||
          (_y[n] - _homeY[n]).abs() > 0.1 ||
          _z[n].abs() > 0.1 ||
          (_x[n] - _prevX[n]).abs() > 0.02 ||
          (_y[n] - _prevY[n]).abs() > 0.02) {
        return false;
      }
    }
    return true;
  }

  bool _hasLeftScreen() {
    // Every node is well outside the original rectangle (half the longer side
    // of margin), so a short row visibly falls away before it counts as gone.
    final m = math.max(width, height) * 0.5;
    for (var n = 0; n < nodeCount; n++) {
      if (_x[n] >= -m && _x[n] <= width + m && _y[n] >= -m && _y[n] <= height + m) {
        return false;
      }
    }
    return true;
  }

  /// Takes a soft grip on the patch of fabric around ([x], [y]).
  ///
  /// Nodes keep their offset from the finger, so grabbing never makes the
  /// sheet jump. Nailed nodes stay nailed: pulling strains them instead.
  void grab(double x, double y) {
    _returning = false;
    _lastGrabX = x;
    _lastGrabY = y;
    final radius = grabRadius * width;
    final r2 = radius * radius;
    var count = 0;
    var nearest = -1;
    var best = double.infinity;

    for (var n = 0; n < nodeCount; n++) {
      final dx = _x[n] - x, dy = _y[n] - y;
      final d2 = dx * dx + dy * dy;
      if (d2 < best && _baseInv[n] != 0) {
        best = d2;
        nearest = n;
      }
      if (d2 >= r2 || _baseInv[n] == 0) continue;
      final t = 1 - math.sqrt(d2) / radius;
      final w = t * t * (3 - 2 * t);
      if (w < 0.02) continue;
      _heldIdx[count] = n;
      _heldW[count] = w;
      count++;
    }
    if (count == 0 && nearest >= 0) {
      _heldIdx[0] = nearest;
      _heldW[0] = 1;
      count = 1;
    }
    if (count == 0) return;

    // Rip order: remaining nails, nearest to the finger first.
    final order = <int>[];
    for (var i = 0; i < _nail.length; i++) {
      if (_baseInv[_nail[i]] == 0) order.add(i);
    }
    order.sort((int a, int b) {
      final na = _nail[a], nb = _nail[b];
      final da = (_x[na] - x) * (_x[na] - x) + (_y[na] - y) * (_y[na] - y);
      final db = (_x[nb] - x) * (_x[nb] - x) + (_y[nb] - y) * (_y[nb] - y);
      return da.compareTo(db);
    });
    _ripCount = order.length;
    _ripped = 0;
    for (var i = 0; i < order.length; i++) {
      _ripOrder[i] = order[i];
    }

    _heldCount = count;
    _heldFor = 0;
    _startX = _targetX = _fx = x;
    _startY = _targetY = _fy = y;
    for (var i = 0; i < count; i++) {
      final n = _heldIdx[i];
      _heldX0[i] = _x[n];
      _heldY0[i] = _y[n];
      _invMass[n] = _baseInv[n] * (1 - _heldW[i]);
    }
  }

  /// Moves the finger to ([x], [y]).
  void dragTo(double x, double y) {
    if (_heldCount == 0) return;
    _targetX = x;
    _targetY = y;
  }

  /// Lets go of the grip. Its velocity stays with the fabric.
  void release() {
    for (var i = 0; i < _heldCount; i++) {
      final n = _heldIdx[i];
      _invMass[n] = _baseInv[n];
    }
    _heldCount = 0;
    _heldFor = 0;
  }

  static double _tanh(double v) {
    if (v > 12) return 1;
    if (v < -12) return -1;
    final e = math.exp(2 * v);
    return (e - 1) / (e + 1);
  }

  double _wave(double px, double py) =>
      0.65 * math.sin(px * _waveKx1 + py * _waveKy1 - _time * _waveSpeed1) +
          0.35 * math.sin(px * _waveKx2 + py * _waveKy2 - _time * _waveSpeed2);

  static double _cr(double p0, double p1, double p2, double p3, double t) =>
      0.5 *
          (2 * p1 +
              (p2 - p0) * t +
              (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t +
              (3 * p1 - p0 - 3 * p2 + p3) * t * t * t);

  /// Fills [vertices], [modulateColors] and [highlightColors] for the render
  /// mesh: a smooth surface through the nodes, perspective projection, then
  /// per-vertex two-sided Lambert light with a sheen.
  void project() {
    final camera = math.max(width, height) * _camera;
    final cx = width * 0.5, cy = height * 0.5;
    final ms = meshStride;

    // Surface pass 1: along each node row, interpolate to the fine columns.
    for (var r = 0; r <= rows; r++) {
      final base = r * stride;
      for (var f = 0; f <= meshCols; f++) {
        final u = f / sub;
        var i = u.floor();
        if (i >= cols) i = cols - 1;
        final t = u - i;
        final i0 = base + (i > 0 ? i - 1 : 0);
        final i1 = base + i;
        final i2 = base + i + 1;
        final i3 = base + (i + 2 <= cols ? i + 2 : cols);
        final o = r * ms + f;
        _hx[o] = _cr(_x[i0], _x[i1], _x[i2], _x[i3], t);
        _hy[o] = _cr(_y[i0], _y[i1], _y[i2], _y[i3], t);
        _hz[o] = _cr(_z[i0], _z[i1], _z[i2], _z[i3], t);
      }
    }

    // Surface pass 2: down the fine columns; also project to the screen.
    final zl = camera * 0.4;
    for (var fr = 0; fr <= meshRows; fr++) {
      final v = fr / sub;
      var j = v.floor();
      if (j >= rows) j = rows - 1;
      final t = v - j;
      final j0 = (j > 0 ? j - 1 : 0) * ms;
      final j1 = j * ms;
      final j2 = (j + 1) * ms;
      final j3 = (j + 2 <= rows ? j + 2 : rows) * ms;
      for (var f = 0; f <= meshCols; f++) {
        final m = fr * ms + f;
        final x = _cr(_hx[j0 + f], _hx[j1 + f], _hx[j2 + f], _hx[j3 + f], t);
        final y = _cr(_hy[j0 + f], _hy[j1 + f], _hy[j2 + f], _hy[j3 + f], t);
        final z = _cr(_hz[j0 + f], _hz[j1 + f], _hz[j2 + f], _hz[j3 + f], t);
        _mx[m] = x;
        _my[m] = y;
        _mz[m] = z;
        // Soft-limit z so a fold swinging toward the lens cannot throw a
        // vertex far off screen.
        final zs = zl * _tanh(z / zl);
        final scale = camera / (camera - zs);
        vertices[m * 2] = cx + (x - cx) * scale;
        vertices[m * 2 + 1] = cy + (y - cy) * scale;
      }
    }

    // Light pass 1: level per vertex from its surface normal.
    for (var r = 0; r <= meshRows; r++) {
      for (var c = 0; c <= meshCols; c++) {
        final n = r * ms + c;
        final left = c > 0 ? n - 1 : n;
        final right = c < meshCols ? n + 1 : n;
        final above = r > 0 ? n - ms : n;
        final below = r < meshRows ? n + ms : n;

        final ax = _mx[right] - _mx[left];
        final ay = _my[right] - _my[left];
        final az = _mz[right] - _mz[left];
        final dx = _mx[below] - _mx[above];
        final dy = _my[below] - _my[above];
        final dz = _mz[below] - _mz[above];

        var nx = ay * dz - az * dy;
        var ny = az * dx - ax * dz;
        var nz = ax * dy - ay * dx;
        final len = math.sqrt(nx * nx + ny * ny + nz * nz);
        if (len < 1e-6) {
          _level[n] = 0;
          continue;
        }
        // Two-sided without a jump: |n.L| is continuous where the surface
        // turns over, so folds crease smoothly.
        nx = nx / len * _relief;
        ny = ny / len * _relief;
        nz = nz / len;
        final rl = math.sqrt(nx * nx + ny * ny + nz * nz);
        final lambert =
            (nx * _lightX + ny * _lightY + nz * _lightZ).abs() / rl - _lightZ;
        final sheen = lambert > 0 ? lambert * lambert * _sheen : 0.0;
        _level[n] = math.max(-1.0, math.min(1.0, (lambert + sheen) * _shadeGain));
      }
    }

    // Light pass 2: 3x3 binomial smoothing, then vertex colours.
    for (var r = 0; r <= meshRows; r++) {
      final r0 = r > 0 ? r - 1 : r, r1 = r < meshRows ? r + 1 : r;
      for (var c = 0; c <= meshCols; c++) {
        final c0 = c > 0 ? c - 1 : c, c1 = c < meshCols ? c + 1 : c;
        double at(int rr, int cc) => _level[rr * ms + cc];
        final level = (at(r0, c0) + 2 * at(r0, c) + at(r0, c1) +
            2 * at(r, c0) + 4 * at(r, c) + 2 * at(r, c1) +
            at(r1, c0) + 2 * at(r1, c) + at(r1, c1)) /
            16;
        final n = r * ms + c;
        if (level > 0) {
          modulateColors[n] = 0xFFFFFFFF;
          highlightColors[n] =
          (math.min(255, (level * 0.8 * 255).toInt()) << 24) | 0x00FFFFFF;
        } else {
          final g = 255 - (-level * _maxDarken * 255).toInt();
          modulateColors[n] = 0xFF000000 | (g << 16) | (g << 8) | g;
          highlightColors[n] = 0x00FFFFFF;
        }
      }
    }

    _sortByDepth();
  }

  /// Orders the render cells far-to-near with a counting sort (O(n)), so a
  /// fold that lies over the rest of the sheet is drawn on top of it. Without
  /// this the triangles are painted in grid order and a turned-over part can
  /// flicker or show underneath what it should cover.
  void _sortByDepth() {
    final ms = meshStride;
    var lo = double.infinity, hi = -double.infinity;
    var k = 0;
    for (var r = 0; r < meshRows; r++) {
      for (var c = 0; c < meshCols; c++, k++) {
        final i = r * ms + c;
        final z = (_mz[i] + _mz[i + 1] + _mz[i + ms] + _mz[i + ms + 1]) * 0.25;
        _cellZ[k] = z;
        if (z < lo) lo = z;
        if (z > hi) hi = z;
      }
    }
    final span = hi - lo;
    if (span < 1e-3) return; // flat: grid order is already right

    _bucket.fillRange(0, _bucket.length, 0);
    final scale = (_depthBuckets - 1) / span;
    for (var n = 0; n < _cellCount; n++) {
      final key = ((_cellZ[n] - lo) * scale).toInt();
      _cellKey[n] = key;
      _bucket[key + 1]++;
    }
    for (var b = 0; b < _depthBuckets; b++) {
      _bucket[b + 1] += _bucket[b];
    }
    for (var n = 0; n < _cellCount; n++) {
      _order[_bucket[_cellKey[n]]++] = n;
    }

    var w = 0;
    for (var p = 0; p < _cellCount; p++) {
      final cell = _order[p];
      final r = cell ~/ meshCols;
      final i = r * ms + (cell - r * meshCols);
      indices[w++] = i;
      indices[w++] = i + 1;
      indices[w++] = i + ms;
      indices[w++] = i + 1;
      indices[w++] = i + ms + 1;
      indices[w++] = i + ms;
    }
  }
}