import 'dart:math' as math;
import 'dart:typed_data';

/// The triangles of one part of a cloud layer. [corners] holds three numbers
/// for each corner and [colours] four, whose last one is the alpha.
typedef CloudPart = ({Float32List corners, Float32List colours});

/// The shape of a layer of block clouds as an image from above, which the
/// program of soft clouds reads (mesh/mesh_cloud_soft.frag).
///
/// S1's cloud meshes are boxes on one plane. Their vertex alpha is highest on
/// that side of the box, the solid side, and 0 on the other. The image has a
/// texel for each piece of the layer. Red is the density, which falls to 0 at
/// the edge of a cloud and differs from place to place. Green is the thickness
/// in shares of [thickest] and blue the height of the solid side over [low] in
/// shares of [spread].
final class CloudShape {
  CloudShape._({
    required this.texels,
    required this.width,
    required this.height,
    required this.low,
    required this.spread,
    required this.thickest,
    required this.usual,
    required this.alpha,
    required this.up,
    required this.wide,
    required this.x,
    required this.z,
    required this.texel,
  });

  final Uint8List texels;
  final int width, height;

  /// The lowest solid side and the range of the solid sides, in units of the
  /// mesh.
  final double low, spread;

  /// The largest thickness and the most common one, in units of the mesh.
  final double thickest, usual;

  /// The vertex alpha of the solid side.
  final double alpha;

  /// Whether the boxes stand up from their solid side. The ones of a layer that
  /// is seen from above hang down from it.
  final bool up;

  /// Whether the layer has clouds many times as wide as they are thick. The
  /// others are groups of single blocks.
  final bool wide;

  /// The place of the image's first corner and the size of a texel, in units of
  /// the mesh.
  final double x, z, texel;

  /// The texels along the longer side.
  static const size = 512;
  static const _margin = 3;

  // alloc-cold: once per cloud mesh.
  /// Returns the shape of [parts], or null for a mesh that is not a layer of
  /// such boxes.
  static CloudShape? of(List<CloudPart> parts) {
    final solid = <double>[], clear = <double>[], heights = <int, int>{};
    var alpha = 0.0, upward = 0, downward = 0;
    var x0 = double.infinity, x1 = -x0, z0 = x0, z1 = -x0;
    var low = double.infinity, high = -low;
    for (final part in parts) {
      for (var i = 3; i < part.colours.length; i += 4) {
        alpha = math.max(alpha, part.colours[i]);
      }
    }
    if (alpha < 0.3) return null;
    for (final (:corners, :colours) in parts) {
      if (colours.length ~/ 4 != corners.length ~/ 3) return null;
      for (var t = 0; t + 8 < corners.length; t += 9) {
        final a = colours[t ~/ 3 * 4 + 3];
        final b = colours[t ~/ 3 * 4 + 7];
        final c = colours[t ~/ 3 * 4 + 11];
        final y = corners[t + 1];
        for (var k = 0; k < 9; k += 3) {
          x0 = math.min(x0, corners[t + k]);
          x1 = math.max(x1, corners[t + k]);
          z0 = math.min(z0, corners[t + k + 2]);
          z1 = math.max(z1, corners[t + k + 2]);
        }
        if ((corners[t + 4] - y).abs() < _level &&
            (corners[t + 7] - y).abs() < _level) {
          final full = a > 0.5 * alpha;
          if (full) {
            low = math.min(low, y);
            high = math.max(high, y);
          }
          (full ? solid : clear).addAll([
            for (var k = 0; k < 9; k++) corners[t + k],
          ]);
          continue;
        }
        // A side of a box has its alpha at one end alone.
        final least = math.min(a, math.min(b, c));
        final most = math.max(a, math.max(b, c));
        if (least > 0.1 * alpha || most < 0.9 * alpha) return null;
        final top = [corners[t + 1], corners[t + 4], corners[t + 7]];
        final at = [a, b, c].indexOf(most), to = [a, b, c].indexOf(least);
        final tall = top[to] - top[at];
        tall > 0 ? upward++ : downward++;
        final key = (tall.abs() * 100).round();
        heights[key] = (heights[key] ?? 0) + 1;
      }
    }
    // A layer that nobody sees from its clear side leaves that out.
    if (solid.isEmpty ||
        clear.length < solid.length ~/ 2 ||
        heights.isEmpty ||
        upward > 0 && downward > 0) {
      return null;
    }
    final usual = heights.entries
        .reduce((a, b) => b.value > a.value ? b : a)
        .key;
    final thickest = heights.keys.reduce(math.max);
    final shape = _Raster(x0, x1, z0, z1, usual / 100);
    shape.add(solid, clear, upward > 0 ? 1 : -1);
    final edge = shape.toEdge();
    final widest = edge.reduce(math.max) * shape.texel;
    return CloudShape._(
      texels: shape.texels(edge, low, high - low, thickest / 100),
      width: shape.width,
      height: shape.height,
      low: low,
      spread: high - low,
      thickest: thickest / 100,
      usual: usual / 100,
      alpha: alpha,
      up: upward > 0,
      wide: widest > _wideFrom * usual / 100,
      x: shape.x,
      z: shape.z,
      texel: shape.texel,
    );
  }

  static const _level = 0.02;

  /// The way from the middle of a wide cloud to its edge, in thicknesses.
  static const _wideFrom = 4.0;
}

/// The columns of a layer while its image is made.
final class _Raster {
  _Raster(double x0, double x1, double z0, double z1, this.usual) {
    final inside = CloudShape.size - 2 * CloudShape._margin;
    texel = math.max(math.max(x1 - x0, z1 - z0) / inside, 0.05);
    x = x0 - CloudShape._margin * texel;
    z = z0 - CloudShape._margin * texel;
    width = ((x1 - x0) / texel).ceil() + 2 * CloudShape._margin;
    height = ((z1 - z0) / texel).ceil() + 2 * CloudShape._margin;
    base = Float32List(width * height)..fillRange(0, width * height, _none);
    tall = Float32List(width * height)..fillRange(0, width * height, usual);
  }

  static const _none = -1e9;

  /// The longest way over which a cloud thins out to its edge, in thicknesses.
  static const _soft = 2.4;
  final double usual;
  late final double x, z, texel;
  late final int width, height;

  /// The solid side of each column, [_none] without a cloud, and its thickness.
  late final Float32List base, tall;

  void add(List<double> solid, List<double> clear, int up) {
    _fill(solid, (i, y) => base[i] = y);
    _fill(clear, (i, y) {
      if (base[i] == _none) return;
      final t = (y - base[i]) * up;
      if (t > 0) tall[i] = t;
    });
  }

  /// Calls [put] with the columns whose centres are in the level triangles
  /// [t], nine numbers each, and their height.
  void _fill(List<double> t, void Function(int column, double y) put) {
    for (var i = 0; i + 8 < t.length; i += 9) {
      final ax = (t[i] - x) / texel, az = (t[i + 2] - z) / texel;
      final bx = (t[i + 3] - x) / texel, bz = (t[i + 5] - z) / texel;
      final cx = (t[i + 6] - x) / texel, cz = (t[i + 8] - z) / texel;
      final area = (bx - ax) * (cz - az) - (bz - az) * (cx - ax);
      if (area.abs() < 1e-6) continue;
      final s = area > 0 ? 1.0 : -1.0;
      final u0 = math.max(0, math.min(ax, math.min(bx, cx)).floor());
      final u1 = math.min(width - 1, math.max(ax, math.max(bx, cx)).ceil());
      final v0 = math.max(0, math.min(az, math.min(bz, cz)).floor());
      final v1 = math.min(height - 1, math.max(az, math.max(bz, cz)).ceil());
      for (var v = v0; v <= v1; v++) {
        final pz = v + 0.5;
        for (var u = u0; u <= u1; u++) {
          final px = u + 0.5;
          if (s * ((bx - ax) * (pz - az) - (bz - az) * (px - ax)) < 0 ||
              s * ((cx - bx) * (pz - bz) - (cz - bz) * (px - bx)) < 0 ||
              s * ((ax - cx) * (pz - cz) - (az - cz) * (px - cx)) < 0) {
            continue;
          }
          put(v * width + u, t[i + 1]);
        }
      }
    }
  }

  /// The way of each column to the edge of its cloud, in texels.
  Float32List toEdge() {
    // Two sweeps with the steps of a knight's distance transform, whose error
    // is below a tenth of the way.
    final d = Float32List(width * height);
    for (var i = 0; i < d.length; i++) {
      d[i] = base[i] == _none ? 0 : 1e6;
    }
    const side = 1.0, across = 1.4142;
    for (var v = 1; v < height; v++) {
      for (var u = 1; u < width - 1; u++) {
        final i = v * width + u;
        if (d[i] == 0) continue;
        d[i] = math.min(
          math.min(d[i], d[i - 1] + side),
          math.min(
            d[i - width] + side,
            math.min(d[i - width - 1], d[i - width + 1]) + across,
          ),
        );
      }
    }
    for (var v = height - 2; v >= 0; v--) {
      for (var u = width - 2; u > 0; u--) {
        final i = v * width + u;
        if (d[i] == 0) continue;
        d[i] = math.min(
          math.min(d[i], d[i + 1] + side),
          math.min(
            d[i + width] + side,
            math.min(d[i + width - 1], d[i + width + 1]) + across,
          ),
        );
      }
    }
    return d;
  }

  /// The largest of [edge] in the cloud of each column, for the columns with one.
  Float32List _widest(Float32List edge) {
    final out = Float32List(edge.length), todo = <int>[], cloud = <int>[];
    for (var from = 0; from < edge.length; from++) {
      if (edge[from] == 0 || out[from] > 0) continue;
      var widest = 0.0;
      cloud.clear();
      todo.add(from);
      out[from] = 1;
      while (todo.isNotEmpty) {
        final i = todo.removeLast();
        cloud.add(i);
        widest = math.max(widest, edge[i]);
        // The image has a margin, thus each of these places is in it.
        for (final n in [i - 1, i + 1, i - width, i + width]) {
          if (edge[n] == 0 || out[n] > 0) continue;
          out[n] = 1;
          todo.add(n);
        }
      }
      for (final i in cloud) {
        out[i] = widest;
      }
    }
    return out;
  }

  /// The image of the clouds, which thin out over [edge], the way of each column
  /// to its edge.
  Uint8List texels(
    Float32List edge,
    double low,
    double spread,
    double thickest,
  ) {
    final widest = _widest(edge);
    final out = Uint8List(width * height * 4);
    for (var v = 0; v < height; v++) {
      for (var u = 0; u < width; u++) {
        final i = v * width + u, o = i * 4;
        out[o + 3] = 255;
        if (base[i] == _none) continue;
        final soft = math.min(_soft * usual, widest[i] * texel);
        final way = (edge[i] - 0.5) * texel / soft;
        final near = way >= 1 ? 1.0 : way * way * (3 - 2 * way);
        final lump = 0.2 + 0.8 * _noise(u * texel, v * texel);
        out[o] = (255 * near * lump).round();
        out[o + 1] = (255 * tall[i] / thickest).round().clamp(0, 255);
        out[o + 2] = spread <= 0
            ? 0
            : (255 * (base[i] - low) / spread).round().clamp(0, 255);
      }
    }
    // The columns around a cloud take its height, which the sampler blends
    // with those inside of it.
    for (var v = 1; v < height - 1; v++) {
      for (var u = 1; u < width - 1; u++) {
        final i = v * width + u, o = i * 4;
        if (base[i] != _none) continue;
        for (final n in [i - 1, i + 1, i - width, i + width]) {
          if (base[n] == _none) continue;
          out[o + 1] = out[n * 4 + 1];
          out[o + 2] = out[n * 4 + 2];
        }
      }
    }
    return out;
  }

  /// Smooth noise from 0 to 1 at a place in units of the mesh. Its lumps are
  /// some times as wide as the clouds are thick.
  double _noise(double px, double pz) {
    var sum = 0.0;
    for (final (wide, share) in [(9.0, 0.65), (3.5, 0.35)]) {
      final a = px / (wide * usual), b = pz / (wide * usual);
      final u = a.floor(), v = b.floor();
      final s = _ease(a - u), t = _ease(b - v);
      final top = _hash(u, v) * (1 - s) + _hash(u + 1, v) * s;
      final end = _hash(u, v + 1) * (1 - s) + _hash(u + 1, v + 1) * s;
      sum += share * (top * (1 - t) + end * t);
    }
    return _ease(sum);
  }

  static double _ease(double t) => t * t * (3 - 2 * t);

  static double _hash(int u, int v) {
    var h = (u * 374761393 + v * 668265263) & 0xffffffff;
    h = ((h ^ (h >> 13)) * 1274126177) & 0xffffffff;
    return ((h ^ (h >> 16)) & 0xffff) / 65535;
  }
}
