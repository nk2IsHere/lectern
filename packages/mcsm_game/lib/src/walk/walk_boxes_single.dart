part of 'walk_boxes.dart';

// Minecraft2.exe's closest-point and nearest-point walk-box queries
// ([WalkBoxes.single], EngineRules.walkBoxesSingle): single-precision maths
// in the exe's order, and the closest point on an edge taken as
// a + d·((d·p − d·a) / (d·d)), not from p − a, which lands a few
// micrometres inside a long edge where the double form lands on it
// (formats/s2/bindings.md "Pathing and movers").

/// The exe's 1e-5 as a float constant.
final double _epsSingle = f32(_epsIn);

extension _Single on WalkBoxes {
  /// [WalkBoxes._closestInto] as Minecraft2.exe's closest-in-tri runs it.
  int _closestSingle(
    int i,
    double px,
    double py,
    double pz,
    double r,
    bool insideOnly,
  ) {
    final t = _t[i];
    if (t.flags & 0x40 != 0) return 0;
    final n = t.n, v0 = _v[t.v[0]];
    final nx = n.x, ny = n.y, nz = n.z;
    final nv = -f32(f32(f32(ny * v0.y) + f32(nx * v0.x)) + f32(nz * v0.z));
    final k = f32(f32(f32(f32(py * ny) + f32(nx * px)) + f32(pz * nz)) + nv);
    final ppx = f32(px - f32(nx * k)),
        ppy = f32(py - f32(ny * k)),
        ppz = f32(pz - f32(nz * k));
    final c = WalkBoxes._corners;
    for (var j = 0; j < 3; j++) {
      final v = _v[t.v[j]], off = t.off[j], s = t.scale[j];
      c[j * 3] = f32(f32(f32(s * off.x) * r) + v.x);
      c[j * 3 + 1] = f32(f32(f32(s * off.y) * r) + v.y);
      c[j * 3 + 2] = f32(f32(f32(s * off.z) * r) + v.z);
    }
    var found = 0;
    var bx = 0.0, by = 0.0, bz = 0.0, bestD = 0.0;
    for (var e = 0; e < 3; e++) {
      final a = e * 3, b = (e == 2 ? 0 : e + 1) * 3;
      final ax = c[a], ay = c[a + 1], az = c[a + 2];
      final wx = f32(ppx - ax), wy = f32(ppy - ay), wz = f32(ppz - az);
      final dx = f32(c[b] - ax),
          dy = f32(c[b + 1] - ay),
          dz = f32(c[b + 2] - az);
      final cz = f32(f32(dx * wy) - f32(wx * dy));
      final cy = f32(f32(wx * dz) - f32(dx * wz));
      final cx = f32(f32(dy * wz) - f32(dz * wy));
      final side = f32(f32(f32(ny * cy) + f32(nx * cx)) + f32(nz * cz));
      if (!(side < -_epsSingle)) continue;
      if (insideOnly) {
        found = 1;
        break;
      }
      final num = f32(
        f32(f32(f32(dy * ppy) + f32(dx * ppx)) + f32(dz * ppz)) -
            f32(f32(f32(ay * dy) + f32(ax * dx)) + f32(az * dz)),
      );
      final dd = f32(f32(f32(dx * dx) + f32(dy * dy)) + f32(dz * dz));
      double qx, qy, qz;
      if (num < 0) {
        qx = ax;
        qy = ay;
        qz = az;
      } else if (num > dd) {
        qx = c[b];
        qy = c[b + 1];
        qz = c[b + 2];
      } else {
        final u = f32(num / dd);
        qx = f32(f32(dx * u) + ax);
        qy = f32(f32(dy * u) + ay);
        qz = f32(f32(dz * u) + az);
      }
      final ex = f32(qx - ppx), ey = f32(qy - ppy), ez = f32(qz - ppz);
      final dist = f32(f32(f32(ey * ey) + f32(ex * ex)) + f32(ez * ez));
      if (found == 0 || dist < bestD) {
        bx = qx;
        by = qy;
        bz = qz;
        bestD = dist;
      }
      found++;
    }
    final out = WalkBoxes._cp;
    if (insideOnly || found == 0) {
      out
        ..[0] = ppx
        ..[1] = ppy
        ..[2] = ppz;
      return insideOnly && found != 0 ? 2 : 1;
    }
    out
      ..[0] = bx
      ..[1] = by
      ..[2] = bz;
    return 1;
  }

  /// [WalkBoxes.nearest] as Minecraft2.exe's position query runs it: each
  /// usable tri hit by a ray down and a ray up from [p], the closest point
  /// to each hit, the first within 1e-5 of its hit returned at once, else
  /// the one nearest its hit over the best so far.
  (bool, Vec) _nearestSingle(Vec p, double r, bool includeDisabled) {
    var bestX = p.x, bestY = p.y, bestZ = p.z;
    var have = false;
    for (var i = 0; i < _t.length; i++) {
      if (!includeDisabled && !_usable(i)) continue;
      final t = _t[i], n = t.n, v0 = _v[t.v[0]];
      final nv = -f32(f32(f32(n.y * v0.y) + f32(n.x * v0.x)) + f32(n.z * v0.z));
      final np = f32(f32(f32(p.y * n.y) + f32(p.x * n.x)) + f32(p.z * n.z));
      for (final dir in const [-1.0, 1.0]) {
        // The ray's denominator n·(0, dir, 0) is ±n.y.
        final den = f32(n.y * dir);
        if (den == 0) continue;
        final s = f32(f32(np + nv) / den);
        final hy = f32(f32(-dir * s) + p.y);
        if (_closestSingle(i, p.x, hy, p.z, r, false) != 1) continue;
        final cp = WalkBoxes._cp;
        final cx = cp[0], cy = cp[1], cz = cp[2];
        final ex = f32(cx - p.x), ey = f32(cy - hy), ez = f32(cz - p.z);
        final d2 = f32(f32(f32(ex * ex) + f32(ey * ey)) + f32(ez * ez));
        // alloc: math.sqrt's num parameter, a double the VM passes unboxed
        final d = math.sqrt(d2);
        if (f32(d) < _epsSingle) return (true, Vec(cx, cy, cz));
        final fx = f32(p.x - bestX),
            fy = f32(hy - bestY),
            fz = f32(p.z - bestZ);
        final e2 = f32(f32(f32(fy * fy) + f32(fx * fx)) + f32(fz * fz));
        // alloc: math.sqrt's num parameter, a double the VM passes unboxed
        final e = math.sqrt(e2);
        if (f32(d) < f32(e) || !have) {
          have = true;
          bestX = cx;
          bestY = cy;
          bestZ = cz;
        }
      }
    }
    return (false, Vec(bestX, bestY, bestZ));
  }
}
