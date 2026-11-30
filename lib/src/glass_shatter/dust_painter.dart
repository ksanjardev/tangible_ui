import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// A rectangle cut into a fine grid of small squares ("dust") that blow away
/// one after another, spreading outward from an impact point, like a
/// disintegration. Pure data; [DustPainter] draws it.
///
/// Not part of the public API.
class DustSet {
  DustSet._({
    required this.count,
    required this.cols,
    required this.rows,
    required this.cellW,
    required this.cellH,
    required this.delay,
    required this.drift,
    required this.spin,
    required this.base,
    required this.centre,
    required this.indices,
  });

  /// Cuts [width] x [height] into squares of about [cell] logical px (never
  /// more than [maxCells] of them). The sweep starts at [impact]; particles
  /// drift along [wind].
  factory DustSet.generate({
    required double width,
    required double height,
    required Offset impact,
    required Offset wind,
    double cell = 9,
    int maxCells = 3500,
    int seed = 1,
  }) {
    final rnd = math.Random(seed);
    var size = math.max(3.0, cell);
    size = math.max(size, math.sqrt(width * height / maxCells));
    final cols = math.max(1, (width / size).ceil());
    final rows = math.max(1, (height / size).ceil());
    final count = cols * rows;
    final cw = width / cols, ch = height / rows;
    final maxDist = math.sqrt(width * width + height * height);

    final delay = Float32List(count);
    final drift = Float32List(count * 2);
    final spin = Float32List(count);
    final base = Float32List(count * 8);
    final centre = Float32List(count * 2);
    final indices = Uint16List(count * 6);

    final wl = math.max(1e-6, wind.distance);
    final wx = wind.dx / wl, wy = wind.dy / wl;

    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final i = r * cols + c;
        final x0 = c * cw, y0 = r * ch, x1 = x0 + cw, y1 = y0 + ch;
        final cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
        centre[i * 2] = cx;
        centre[i * 2 + 1] = cy;
        base.setAll(i * 8, <double>[x0, y0, x1, y0, x1, y1, x0, y1]);

        final dist = (Offset(cx, cy) - impact).distance / maxDist;
        delay[i] = math.min(0.5, dist * 0.55 + rnd.nextDouble() * 0.12);

        // Mostly along the wind, a little scatter either side.
        final spread = (rnd.nextDouble() - 0.5) * 0.9;
        final ca = math.cos(spread), sa = math.sin(spread);
        final dx = wx * ca - wy * sa, dy = wx * sa + wy * ca;
        final far = 60 + rnd.nextDouble() * 120;
        drift[i * 2] = dx * far;
        drift[i * 2 + 1] = dy * far - 25 * rnd.nextDouble();
        spin[i] = (rnd.nextDouble() - 0.5) * 3.2;

        final v = i * 4;
        indices.setAll(i * 6, <int>[v, v + 1, v + 2, v, v + 2, v + 3]);
      }
    }
    return DustSet._(
      count: count,
      cols: cols,
      rows: rows,
      cellW: cw,
      cellH: ch,
      delay: delay,
      drift: drift,
      spin: spin,
      base: base,
      centre: centre,
      indices: indices,
    );
  }

  final int count, cols, rows;
  final double cellW, cellH;
  final Float32List delay, drift, spin, base, centre;
  final Uint16List indices;

  /// Texture coordinates for [base], scaled to the captured image.
  Float32List textureCoordinates(double scaleX, double scaleY) {
    final out = Float32List(base.length);
    for (var i = 0; i < base.length; i += 2) {
      out[i] = base[i] * scaleX;
      out[i + 1] = base[i + 1] * scaleY;
    }
    return out;
  }
}

/// Draws a [DustSet] disintegrating, in a single `drawVertices` call.
class DustPainter extends CustomPainter {
  DustPainter({
    required this.dust,
    required this.texPaint,
    required this.texture,
    required this.progress,
    this.shift = Offset.zero,
    this.carry = Offset.zero,
    this.seconds = 1,
  })  : _positions = Float32List(dust.count * 8),
        _colors = Int32List(dust.count * 4),
        super(repaint: progress);

  /// Offset of the piece when it started to dissolve.
  final Offset shift;

  /// Velocity it had then (px/s); it coasts to a stop (air drag), so the piece
  /// settles instead of sliding away.
  final Offset carry;

  /// Real length of the animation in seconds.
  final double seconds;

  final DustSet dust;
  final Paint texPaint;
  final Float32List texture;
  final Animation<double> progress;
  final Float32List _positions;
  final Int32List _colors;

  static const double _life = 0.45; // fraction of the animation each speck lives
  static const double _drag = 3.0; // 1/s

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final ts = t * seconds;
    final coast = (1 - math.exp(-_drag * ts)) / _drag;
    final ox = shift.dx + carry.dx * coast;
    final oy = shift.dy + carry.dy * coast;
    final d = dust;

    for (var i = 0; i < d.count; i++) {
      final lp = math.max(0.0, math.min(1.0, (t - d.delay[i]) / _life));
      final o = i * 8;
      if (lp >= 1) {
        // Gone: collapse to a point and skip all the maths.
        final px = d.centre[i * 2] + d.drift[i * 2] + ox;
        final py = d.centre[i * 2 + 1] + d.drift[i * 2 + 1] + oy;
        for (var k = 0; k < 8; k += 2) {
          _positions[o + k] = px;
          _positions[o + k + 1] = py;
        }
        _colors.fillRange(i * 4, i * 4 + 4, 0);
        continue;
      }
      final cx = d.centre[i * 2], cy = d.centre[i * 2 + 1];

      if (lp <= 0) {
        for (var k = 0; k < 8; k += 2) {
          _positions[o + k] = d.base[o + k] + ox;
          _positions[o + k + 1] = d.base[o + k + 1] + oy;
        }
        _colors.fillRange(i * 4, i * 4 + 4, 0xFFFFFFFF);
        continue;
      }

      final grow = lp * lp * (3 - 2 * lp); // smoothstep
      final scale = 1 - 0.55 * grow;
      final angle = d.spin[i] * grow;
      final ca = math.cos(angle) * scale, sa = math.sin(angle) * scale;
      final mx = cx + d.drift[i * 2] * grow + ox;
      final my = cy + d.drift[i * 2 + 1] * grow + oy;
      final alpha = 1 - lp * lp;
      final argb = ((alpha * 255).round() << 24) | 0x00FFFFFF;

      for (var k = 0; k < 8; k += 2) {
        final rx = d.base[o + k] - cx, ry = d.base[o + k + 1] - cy;
        _positions[o + k] = mx + rx * ca - ry * sa;
        _positions[o + k + 1] = my + rx * sa + ry * ca;
      }
      _colors.fillRange(i * 4, i * 4 + 4, argb);
    }

    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _positions,
      textureCoordinates: texture,
      colors: _colors,
      indices: dust.indices,
    );
    canvas.drawVertices(vertices, BlendMode.modulate, texPaint);
    vertices.dispose();
  }

  @override
  bool shouldRepaint(DustPainter old) => old.dust != dust;
}