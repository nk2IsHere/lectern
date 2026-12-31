// The places on which the game lets a character walk, seen from above.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_math/clamp.dart';

import '../space/space_floors.dart';

/// Something that knows the nearest place to stand on.
abstract interface class FlatPlaces {
  /// The place nearest to ([x], [z]) as seen from above, into [out] as x, y, z.
  /// Of several floors it takes the one nearest to [y]. Returns the way to it, 0
  /// on the places and infinity without one.
  double nearestFlat(double x, double y, double z, Float64List out);
}

/// The triangles of the game's walk boxes.
final class WalkTriangles implements FlatPlaces {
  WalkTriangles(this.corners, this.normals, this.usable)
    : assert(corners.length == 9 * usable.length),
      assert(normals.length == 3 * usable.length);

  /// Three places of three numbers for each triangle, and its normal.
  final Float64List corners, normals;

  /// Whether the game lets a character on the triangle now, 1 or 0. The
  /// scripts of the game can change it. The list is another one when its memory
  /// has moved.
  Uint8List usable;

  int get count => usable.length;

  @override
  double nearestFlat(double x, double y, double z, Float64List out) {
    var best = double.infinity, rise = double.infinity;
    final c = corners, n = normals;
    for (var i = 0; i < usable.length; i++) {
      if (usable[i] == 0) continue;
      final nx = n[3 * i], ny = n[3 * i + 1], nz = n[3 * i + 2];
      if (ny == 0) continue;
      var px = x, pz = z, way = 0.0, left = false, right = false;
      var edge = double.infinity;
      for (var e = 0; e < 3; e++) {
        final p = 9 * i + 3 * e, q = 9 * i + (e == 2 ? 0 : 3 * e + 3);
        final dx = c[q] - c[p], dz = c[q + 2] - c[p + 2];
        final wx = x - c[p], wz = z - c[p + 2];
        final side = dx * wz - dz * wx;
        if (side > 0) left = true;
        if (side < 0) right = true;
        final dd = dx * dx + dz * dz;
        final u = dd == 0 ? 0.0 : clampDouble((wx * dx + wz * dz) / dd, 0, 1);
        final ex = c[p] + dx * u, ez = c[p + 2] + dz * u;
        final d = (ex - x) * (ex - x) + (ez - z) * (ez - z);
        if (d >= edge) continue;
        edge = d;
        px = ex;
        pz = ez;
      }
      if (left && right) {
        way = math.sqrt(edge); // alloc: one instruction, no box
      } else {
        px = x;
        pz = z;
      }
      final ax = c[9 * i], ay = c[9 * i + 1], az = c[9 * i + 2];
      final py = ay - (nx * (px - ax) + nz * (pz - az)) / ny;
      final up = (py - y).abs();
      if (way > best || way == best && up >= rise) continue;
      best = way;
      rise = up;
      out
        ..[0] = px
        ..[1] = py
        ..[2] = pz;
    }
    return best;
  }

  // alloc-cold: once per place that a mod sets up.
  /// Sets [PlaceMark.boxes] on the places of [floors] that are on a usable
  /// triangle, up to [apart] above or below it.
  void markOn(SpaceFloors floors, {double apart = 0.75}) {
    floors.mark(PlaceMark.boxes, (_, _, _) => false);
    const reach = 0.05;
    for (var t = 0; t < count; t++) {
      if (usable[t] == 0) continue;
      final at = 9 * t, c = corners;
      final ax = c[at], ay = c[at + 1], az = c[at + 2];
      final bx = c[at + 3], by = c[at + 4], bz = c[at + 5];
      final cx = c[at + 6], cy = c[at + 7], cz = c[at + 8];
      final area = (bx - ax) * (cz - az) - (bz - az) * (cx - ax);
      if (area == 0) continue;
      int first(double v, double from) => ((v - from) / floors.spacing).floor();
      int within(int v, int most) =>
          clampDouble(v + 0.0, 0, most - 1.0).toInt();
      final xs = [ax, bx, cx]..sort(), zs = [az, bz, cz]..sort();
      final li = within(first(xs.first, floors.x0), floors.nx);
      final hi = within(first(xs.last, floors.x0) + 1, floors.nx);
      final lk = within(first(zs.first, floors.z0), floors.nz);
      final hk = within(first(zs.last, floors.z0) + 1, floors.nz);
      for (var k = lk; k <= hk; k++) {
        for (var i = li; i <= hi; i++) {
          final x = floors.x0 + i * floors.spacing;
          final z = floors.z0 + k * floors.spacing;
          // The weights of the corners. A place on an edge counts.
          final v = ((x - ax) * (cz - az) - (z - az) * (cx - ax)) / area;
          final w = ((bx - ax) * (z - az) - (bz - az) * (x - ax)) / area;
          if (v < -reach || w < -reach || v + w > 1 + reach) continue;
          final y = ay + (by - ay) * v + (cy - ay) * w;
          final column = i + floors.nx * k;
          for (var p = floors.first[column]; p < floors.last[column]; p++) {
            if ((floors.heights[p] - y).abs() <= apart) {
              floors.marks[p] |= PlaceMark.boxes;
            }
          }
        }
      }
    }
  }

  // alloc-cold: as above.
  /// The lowest and the highest corner of the usable triangles, wider by [aside]
  /// and higher by [above], or null without one.
  List<double>? box({double aside = 16, double above = 16}) {
    final out = [
      for (var i = 0; i < 6; i++) i < 3 ? double.infinity : -double.infinity,
    ];
    for (var t = 0; t < count; t++) {
      if (usable[t] == 0) continue;
      for (var k = 0; k < 9; k++) {
        final v = corners[9 * t + k], i = k % 3;
        if (v < out[i]) out[i] = v;
        if (v > out[i + 3]) out[i + 3] = v;
      }
    }
    if (out[0] > out[3]) return null;
    return [
      out[0] - aside,
      out[1] - above,
      out[2] - aside,
      out[3] + aside,
      out[4] + above,
      out[5] + aside,
    ];
  }
}
