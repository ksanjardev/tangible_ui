import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

/// Glass shards cut by a Voronoi tessellation seeded around an impact point.
///
/// Sites run along spokes out from the impact, spaced geometrically, so shards
/// are tiny near the hit and large far away, like real cracked glass. Each
/// cell is the rectangle clipped by the bisector against every other site, so
/// the shards tile the rectangle exactly.
///
/// Everything is stored in flat typed lists so the painter never allocates.
class ShardSet {
  ShardSet._({
    required this.count,
    required this.base,
    required this.vertexStart,
    required this.indices,
    required this.centroid,
    required this.velocity,
    required this.rotationSpeed,
    required this.flipSpeed,
    required this.delay,
  });

  /// Cuts a [width] x [height] rectangle around [impact].
  factory ShardSet.generate({
    required double width,
    required double height,
    required Offset impact,
    int seed = 1,
  }) {
    final rnd = math.Random(seed);
    final maxR = math.sqrt(width * width + height * height);
    const twoPi = math.pi * 2;

    final sites = <Offset>[];
    const spokes = 8;
    final startR = maxR * 0.07;
    const ratio = 1.8;
    const angleJitter = 0.55;
    for (var s = 0; s < spokes; s++) {
      final baseAngle = s / spokes * twoPi;
      var r = startR;
      while (r < maxR * 0.95) {
        final ang = baseAngle + (rnd.nextDouble() - 0.5) * angleJitter;
        final rr = r * (0.82 + rnd.nextDouble() * 0.36);
        sites.add(Offset(
          impact.dx + math.cos(ang) * rr,
          impact.dy + math.sin(ang) * rr,
        ));
        r *= ratio;
      }
    }
    for (var i = 0; i < 6; i++) {
      sites.add(Offset(rnd.nextDouble() * width, rnd.nextDouble() * height));
    }

    final bounds = <Offset>[
      Offset.zero,
      Offset(width, 0),
      Offset(width, height),
      Offset(0, height),
    ];

    final polygons = <List<Offset>>[];
    final centroids = <Offset>[];
    final velocities = <Offset>[];
    final rotations = <double>[];
    final flips = <double>[];
    final delays = <double>[];

    for (var i = 0; i < sites.length; i++) {
      final si = sites[i];
      var cell = bounds;
      for (var j = 0; j < sites.length; j++) {
        if (i == j) continue;
        final sj = sites[j];
        final mid = Offset((si.dx + sj.dx) / 2, (si.dy + sj.dy) / 2);
        final normal = Offset(sj.dx - si.dx, sj.dy - si.dy);
        cell = _clipHalfPlane(cell, mid, normal);
        if (cell.length < 3) break;
      }
      if (cell.length < 3) continue;

      var cx = 0.0, cy = 0.0;
      for (final p in cell) {
        cx += p.dx;
        cy += p.dy;
      }
      final centroid = Offset(cx / cell.length, cy / cell.length);

      var dir = centroid - impact;
      final len = dir.distance;
      if (len < 1) {
        final a = rnd.nextDouble() * twoPi;
        dir = Offset(math.cos(a), math.sin(a));
      } else {
        dir = Offset(dir.dx / len, dir.dy / len);
      }
      final normDist = math.min(1.0, len / (maxR * 0.6));
      // Travel distance in logical pixels.
      final speed = 190 * (1 - 0.55 * normDist) + rnd.nextDouble() * 65;

      polygons.add(cell);
      centroids.add(centroid);
      velocities.add(Offset(dir.dx * speed, dir.dy * speed));
      rotations.add(-240 + rnd.nextDouble() * 480);
      flips.add(1.6 + rnd.nextDouble() * 2.2);
      delays.add(normDist * 0.3); // the crack propagates outward
    }

    var total = 0;
    for (final p in polygons) {
      total += p.length;
    }
    final base = Float32List(total * 2);
    final vertexStart = Int32List(polygons.length + 1);
    final index = <int>[];
    var v = 0;
    for (var s = 0; s < polygons.length; s++) {
      vertexStart[s] = v;
      final poly = polygons[s];
      for (final p in poly) {
        base[v * 2] = p.dx;
        base[v * 2 + 1] = p.dy;
        v++;
      }
      // Cells are convex, so a fan from the first vertex triangulates them.
      for (var k = 1; k < poly.length - 1; k++) {
        index
          ..add(vertexStart[s])
          ..add(vertexStart[s] + k)
          ..add(vertexStart[s] + k + 1);
      }
    }
    vertexStart[polygons.length] = v;

    final n = polygons.length;
    final centroid = Float32List(n * 2);
    final velocity = Float32List(n * 2);
    for (var s = 0; s < n; s++) {
      centroid[s * 2] = centroids[s].dx;
      centroid[s * 2 + 1] = centroids[s].dy;
      velocity[s * 2] = velocities[s].dx;
      velocity[s * 2 + 1] = velocities[s].dy;
    }

    return ShardSet._(
      count: n,
      base: base,
      vertexStart: vertexStart,
      indices: Uint16List.fromList(index),
      centroid: centroid,
      velocity: velocity,
      rotationSpeed: Float32List.fromList(rotations),
      flipSpeed: Float32List.fromList(flips),
      delay: Float32List.fromList(delays),
    );
  }

  /// Number of shards.
  final int count;

  /// Un-moved vertex positions of every shard, `x, y` pairs.
  final Float32List base;

  /// Index of each shard's first vertex; length `count + 1`.
  final Int32List vertexStart;

  /// Triangle indices (a fan per shard).
  final Uint16List indices;

  /// Shard centroids, `x, y` pairs.
  final Float32List centroid;

  /// How far each shard travels by the end of its flight (logical px),
  /// `x, y` pairs.
  final Float32List velocity;

  /// Spin in degrees per second.
  final Float32List rotationSpeed;

  /// Speed of the 3D-looking tumble.
  final Float32List flipSpeed;

  /// Seconds-fraction (0..0.3) before a shard lets go.
  final Float32List delay;

  /// Total vertex count.
  int get vertexCount => vertexStart[count];

  /// Texture coordinates matching [base], scaled by [scaleX] / [scaleY]
  /// (captured image pixels per logical pixel).
  Float32List textureCoordinates(double scaleX, double scaleY) {
    final out = Float32List(base.length);
    for (var i = 0; i < base.length; i += 2) {
      out[i] = base[i] * scaleX;
      out[i + 1] = base[i + 1] * scaleY;
    }
    return out;
  }

  /// Area of shard [i] (shoelace). Handy for checking the tiling.
  double areaOf(int i) {
    final a = vertexStart[i], b = vertexStart[i + 1];
    var sum = 0.0;
    for (var v = a; v < b; v++) {
      final w = v + 1 < b ? v + 1 : a;
      sum += base[v * 2] * base[w * 2 + 1] - base[w * 2] * base[v * 2 + 1];
    }
    return sum.abs() / 2;
  }
}

List<Offset> _clipHalfPlane(List<Offset> poly, Offset point, Offset normal) {
  if (poly.isEmpty) return poly;
  final out = <Offset>[];
  double side(Offset p) =>
      (p.dx - point.dx) * normal.dx + (p.dy - point.dy) * normal.dy;

  for (var i = 0; i < poly.length; i++) {
    final cur = poly[i];
    final prev = poly[(i + poly.length - 1) % poly.length];
    final curIn = side(cur) <= 0;
    final prevIn = side(prev) <= 0;
    if (curIn) {
      if (!prevIn) out.add(_intersect(prev, cur, point, normal));
      out.add(cur);
    } else if (prevIn) {
      out.add(_intersect(prev, cur, point, normal));
    }
  }
  return out;
}

Offset _intersect(Offset a, Offset b, Offset point, Offset normal) {
  final dx = b.dx - a.dx, dy = b.dy - a.dy;
  final denom = dx * normal.dx + dy * normal.dy;
  if (denom == 0) return a;
  final t = ((point.dx - a.dx) * normal.dx + (point.dy - a.dy) * normal.dy) / denom;
  return Offset(a.dx + dx * t, a.dy + dy * t);
}
