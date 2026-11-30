import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'shard_geometry.dart';

/// Draws a [ShardSet] flying apart in a single `drawVertices` call.
///
/// Shared by [GlassShatter] and the shatter-on-tear option of `OffTheWall`.
/// Not part of the public API.
class ShardPainter extends CustomPainter {
  ShardPainter({
    required this.shards,
    required this.texPaint,
    required this.texture,
    required this.progress,
    this.shift = Offset.zero,
    this.carry = Offset.zero,
    this.fall = 0,
    this.seconds = 1,
  })  : _positions = Float32List(shards.vertexCount * 2),
        _colors = Int32List(shards.vertexCount),
        _outline = Float32List((shards.vertexCount + shards.count) * 2),
        _edgeAlpha = Float32List(shards.count),
        super(repaint: progress);

  /// Extra downward travel (logical px) at the end of a shard's flight.
  static const double _gravity = 330;

  final ShardSet shards;
  final Paint texPaint;
  final Float32List texture;
  final Animation<double> progress;

  /// Rigid offset applied to every shard from the start (where the piece was
  /// when it shattered), logical px.
  final Offset shift;

  /// Velocity every shard already has when it breaks, px/s.
  final Offset carry;

  /// Extra downward acceleration (px/s²) while flying; `0` for none.
  final double fall;

  /// Real length of the animation in seconds (to turn progress into time).
  final double seconds;

  final Float32List _positions;
  final Int32List _colors;
  final Float32List _outline;
  final Float32List _edgeAlpha;
  final Paint _edgePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.8;

  @override
  void paint(Canvas canvas, Size size) {
    final s = shards;
    final t = progress.value;
    final base = s.base;
    final ts = t * seconds;
    final ox = shift.dx + carry.dx * ts;
    final oy = shift.dy + carry.dy * ts + 0.5 * fall * ts * ts;

    for (var i = 0; i < s.count; i++) {
      final v0 = s.vertexStart[i], v1 = s.vertexStart[i + 1];
      final delay = s.delay[i];
      final lp = math.max(0.0, math.min(1.0, (t - delay) / (1 - delay)));

      if (lp <= 0) {
        for (var v = v0; v < v1; v++) {
          _positions[v * 2] = base[v * 2] + ox;
          _positions[v * 2 + 1] = base[v * 2 + 1] + oy;
          _colors[v] = 0xFFFFFFFF;
        }
        _edgeAlpha[i] = 0;
        continue;
      }

      final eased = 1 - (1 - lp) * (1 - lp);
      final dx = s.velocity[i * 2] * eased + ox;
      final dy = s.velocity[i * 2 + 1] * eased + _gravity * lp * lp + oy;
      final alpha = math.max(0.0, math.min(1.0, 1 - lp * lp));
      final flip = math.cos(lp * s.flipSpeed[i]);
      final shrink = 1 - 0.25 * lp;
      final sx = flip * shrink, sy = shrink;
      final angle = s.rotationSpeed[i] * eased * math.pi / 180;
      final ca = math.cos(angle), sa = math.sin(angle);
      final cx = s.centroid[i * 2], cy = s.centroid[i * 2 + 1];
      final a8 = (alpha * 255).round();
      final argb = (a8 << 24) | 0x00FFFFFF;

      for (var v = v0; v < v1; v++) {
        final rx = (base[v * 2] - cx) * sx;
        final ry = (base[v * 2 + 1] - cy) * sy;
        _positions[v * 2] = cx + rx * ca - ry * sa + dx;
        _positions[v * 2 + 1] = cy + rx * sa + ry * ca + dy;
        _colors[v] = argb;
      }
      _edgeAlpha[i] = alpha * 0.35;
    }

    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _positions,
      textureCoordinates: texture,
      colors: _colors,
      indices: s.indices,
    );
    canvas.drawVertices(vertices, BlendMode.modulate, texPaint);
    vertices.dispose();

    // A thin highlight along the edges of the shards that are moving.
    for (var i = 0; i < s.count; i++) {
      final a = _edgeAlpha[i];
      if (a <= 0.004) continue;
      final v0 = s.vertexStart[i], v1 = s.vertexStart[i + 1];
      final n = v1 - v0;
      final o = (v0 + i) * 2;
      for (var k = 0; k < n; k++) {
        _outline[o + k * 2] = _positions[(v0 + k) * 2];
        _outline[o + k * 2 + 1] = _positions[(v0 + k) * 2 + 1];
      }
      _outline[o + n * 2] = _positions[v0 * 2];
      _outline[o + n * 2 + 1] = _positions[v0 * 2 + 1];
      _edgePaint.color = Color.fromRGBO(255, 255, 255, a);
      canvas.drawRawPoints(
        ui.PointMode.polygon,
        Float32List.sublistView(_outline, o, o + (n + 1) * 2),
        _edgePaint,
      );
    }
  }

  @override
  bool shouldRepaint(ShardPainter old) => old.shards != shards;
}