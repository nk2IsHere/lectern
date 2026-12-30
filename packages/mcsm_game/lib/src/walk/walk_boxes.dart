// Walk boxes (class WalkBoxes) and their queries, as GameApp.exe runs them:
// closest-in-tri, FindTri, nearest and the down-ray, the path build (portal
// A* with equal-f nodes dropped, then a line-of-sight prune, not a funnel)
// and SampleAtDist (see formats/telltale/engine-api/walking.md, "Walk-box
// queries"). Positions are world space.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../util/math3d.dart' show Quat, Vec;

part 'walk_boxes_single.dart';

const _epsIn = 1e-5; // a float constant of the exe
const _slopeMax = 0.009999; // a float constant of the exe

double _dot(Vec a, Vec b) => a.x * b.x + a.y * b.y + a.z * b.z;
Vec _sub(Vec a, Vec b) => Vec(a.x - b.x, a.y - b.y, a.z - b.z);
Vec _add(Vec a, Vec b) => Vec(a.x + b.x, a.y + b.y, a.z + b.z);
Vec _mul(Vec a, double s) => Vec(a.x * s, a.y * s, a.z * s);
Vec _cross(Vec a, Vec b) =>
    Vec(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x);
double _len(Vec a) => math.sqrt(_dot(a, a));

/// The point on [a0, a1] closest to the segment [b0, b1].
Vec _segSegClosestOnFirst(Vec a0, Vec a1, Vec b0, Vec b1) {
  final d1 = _sub(a1, a0), d2 = _sub(b1, b0), c = _cross(d1, d2);
  final cc = _dot(c, c), r = _sub(b0, a0);
  final t = cc != 0 ? _dot(_cross(r, d2), c) / cc : double.nan;
  final s = cc != 0 ? _dot(_cross(r, d1), c) / cc : double.nan;
  var out = t >= 1
      ? a1
      : t > 0
      ? _add(a0, _mul(d1, t))
      : a0;
  if (!(s < 1) || !(s > 0)) {
    final p = s >= 1 ? b1 : b0;
    final u = _dot(p, d1) - _dot(a0, d1), dd = _dot(d1, d1);
    out = u >= dd
        ? a1
        : u > 0
        ? _add(a0, _mul(d1, u / dd))
        : a0;
  }
  return out;
}

class _Tri {
  _Tri(
    this.v,
    this.n,
    this.flags,
    this.off,
    this.scale,
    this.dest, {
    this.material = 1,
  });
  final List<int> v;

  /// The tri's `mFootstepMaterial` (SoundFootsteps::EnumMaterial, the first
  /// field of the 0x8c-byte tri; 1 = default).
  final int material;
  final Vec n;
  int flags;
  final List<Vec> off;
  final List<double> scale;
  final List<int> dest;
}

/// A path: its segments start → end, each with the tri it crosses.
class WalkPath {
  WalkPath(this.segments, this.start, this.end);
  final List<(Vec, Vec, int)> segments;

  /// The (possibly snapped) requested start and end.
  final Vec start, end;

  double get length => segments.fold(0.0, (s, e) => s + _len(_sub(e.$2, e.$1)));

  /// The tris the path crosses.
  Set<int> get tris => {for (final s in segments) s.$3};

  /// SampleAtDist: along the segments, clamped; past the end the
  /// last point.
  Vec sample(double d) {
    if (segments.isEmpty) return end;
    for (final (a, b, _) in segments) {
      final l = _len(_sub(b, a));
      if (d - l > -1e-6) {
        d -= l;
        continue;
      }
      final t = l == 0 ? 0.0 : (d / l).clamp(0.0, 1.0);
      return _add(a, _mul(_sub(b, a), t));
    }
    return segments.last.$2;
  }
}

class _Node {
  _Node(this.tri, this.next, this.edge, this.g, this.h, this.parent, this.x);
  final int tri, next, edge;
  final double g, h;
  final _Node? parent;
  final Vec x;
  double get f => g + h;
}

class WalkBoxes {
  WalkBoxes._(this.name, this._v, this._t, this.single);
  final String name;

  /// The closest-point and nearest-point queries as Minecraft2.exe runs
  /// them, in single precision (walk_boxes_single.dart).
  final bool single;
  final List<Vec> _v;
  final List<_Tri> _t;

  int get triCount => _t.length;

  /// A snapshot of the boxes' state: every tri's flags (Lua enables and
  /// disables tris; the path search marks them).
  void snapWrite(SnapWriter w) => w.list(_t, (t) => w.int_(t.flags));

  void snapRead(SnapReader r) {
    final n = r.uint();
    if (n != _t.length) {
      throw SnapError('walk boxes $name: $n tris, not ${_t.length}');
    }
    for (final t in _t) {
      t.flags = r.int_();
    }
  }

  int get vertCount => _v.length;

  /// Tri [i]'s footstep material (Footsteps2 reads it).
  int triMaterial(int i) => _t[i].material;
  Vec vert(int i) => _v[i];

  /// Corner [k], 0 to 2, of tri [i].
  Vec corner(int i, int k) => _v[_t[i].v[k]];

  /// Loads the typed record (`root` of `json/wbox/<name>.json`): the stored
  /// normals, corner offsets and scales and edge adjacency are the engine's
  /// own fixup output; quads split into two tris; the
  /// degenerate flag 0x40 is set as the load does (dot ≥ 0.99999).
  static WalkBoxes? load(Map json, {bool single = false}) {
    try {
      Vec vec(Object? o) {
        final l = (o as List).cast<num>();
        return Vec(l[0].toDouble(), l[1].toDouble(), l[2].toDouble());
      }

      final verts = [
        for (final v in (json['mVerts'] as List).cast<Map>()) vec(v['mPos']),
      ];
      final normals = [for (final n in json['mNormals'] as List) vec(n)];
      final tris = <_Tri>[];
      for (final t in (json['mTris'] as List).cast<Map>()) {
        final vs = (t['mVerts'] as List)
            .cast<num>()
            .map((e) => e.toInt())
            .toList();
        final edges = (t['mEdgeInfo'] as List).cast<Map>();
        final tri = _Tri(
          vs,
          normals[(t['mNormal'] as num).toInt()],
          (t['mFlags'] as num).toInt(),
          [
            for (final k in (t['mVertOffsets'] as List).cast<num>())
              normals[k.toInt()],
          ],
          [
            for (final s in (t['mVertScales'] as List).cast<num>())
              s.toDouble(),
          ],
          [for (final e in edges) (e['mEdgeDest'] as num).toInt()],
          material: switch (t['mFootstepMaterial']) {
            {'mVal': final num m} => m.toInt(),
            _ => 1,
          },
        );
        final a = _sub(verts[vs[1]], verts[vs[0]]),
            b = _sub(verts[vs[2]], verts[vs[0]]);
        final la = _len(a), lb = _len(b);
        if (la == 0 ||
            lb == 0 ||
            _dot(_mul(a, 1 / la), _mul(b, 1 / lb)) >= 0.99999) {
          tri.flags |= 0x40;
        }
        tris.add(tri);
      }
      return WalkBoxes._(json['mName'] as String? ?? '', verts, tris, single);
    } on Object {
      return null;
    }
  }

  bool _usable(int i) => _t[i].flags & 0x60 == 0;

  /// The closest point in a tri: (inside or found, the point).
  (bool, Vec?) closestInTri(int i, Vec p, double r, {bool insideOnly = false}) {
    final k = single
        ? _closestSingle(i, p.x, p.y, p.z, r, insideOnly)
        : _closestInto(i, p.x, p.y, p.z, r, insideOnly);
    if (k == 0) return (false, null);
    return (k == 1, Vec(_cp[0], _cp[1], _cp[2]));
  }

  /// [closestInTri] of (px, py, pz) over numbers, the point into [_cp]:
  /// 0 for a degenerate tri (no point), 1 inside or found, 2 not inside
  /// ([insideOnly]). The vectors' arithmetic in its order (perf: some
  /// twenty vectors, two lists and their iterators per tri; the down ray
  /// asks every tri each frame a character walks).
  int _closestInto(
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
    final k =
        (nx * px + ny * py + nz * pz) - (nx * v0.x + ny * v0.y + nz * v0.z);
    final ppx = px - nx * k, ppy = py - ny * k, ppz = pz - nz * k;
    final c = _corners;
    for (var j = 0; j < 3; j++) {
      final v = _v[t.v[j]], off = t.off[j];
      final s = r * t.scale[j];
      c[j * 3] = v.x + off.x * s;
      c[j * 3 + 1] = v.y + off.y * s;
      c[j * 3 + 2] = v.z + off.z * s;
    }
    var found = 0;
    var bx = 0.0, by = 0.0, bz = 0.0, bestD = 0.0;
    for (var e = 0; e < 3; e++) {
      final a = e * 3, b = (e == 2 ? 0 : e + 1) * 3;
      final ax = c[a], ay = c[a + 1], az = c[a + 2];
      final dx = c[b] - ax, dy = c[b + 1] - ay, dz = c[b + 2] - az;
      final wx = ppx - ax, wy = ppy - ay, wz = ppz - az;
      final cx = dy * wz - dz * wy;
      final cy = dz * wx - dx * wz;
      final cz = dx * wy - dy * wx;
      if (!(nx * cx + ny * cy + nz * cz < -_epsIn)) continue;
      if (insideOnly) {
        found = 1;
        break;
      }
      // The edge's closest point to the projection (_segClosest).
      final dd = dx * dx + dy * dy + dz * dz;
      var qx = ax, qy = ay, qz = az;
      if (dd != 0) {
        final u = clampDouble((wx * dx + wy * dy + wz * dz) / dd, 0.0, 1.0);
        qx = ax + dx * u;
        qy = ay + dy * u;
        qz = az + dz * u;
      }
      final ex = qx - ppx, ey = qy - ppy, ez = qz - ppz;
      final dist = ex * ex + ey * ey + ez * ez;
      if (found == 0 || dist < bestD) {
        bx = qx;
        by = qy;
        bz = qz;
        bestD = dist;
      }
      found++;
    }
    final out = _cp;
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

  static final _corners = Float64List(9), _cp = Float64List(3);

  /// FindTri: the tri containing [p] (disabled ones included),
  /// the nearest by projection distance; −1 for none.
  int findTri(Vec p) {
    var best = -1;
    var bd = 0.0;
    for (var i = 0; i < _t.length; i++) {
      final (ok, q) = closestInTri(i, p, 0, insideOnly: true);
      if (!ok) continue;
      final d = _len(_sub(q!, p));
      if (best == -1 || bd > d) {
        best = i;
        bd = d;
      }
    }
    return best;
  }

  /// The position query with height −1: the nearest point on a usable tri (vertical
  /// projection); (exact, point) — the point starts as [p].
  (bool, Vec) nearest(Vec p, double r, {bool includeDisabled = false}) {
    if (single) return _nearestSingle(p, r, includeDisabled);
    var best = p;
    var have = false;
    for (var i = 0; i < _t.length; i++) {
      if (!includeDisabled && !_usable(i)) continue;
      final t = _t[i], n = t.n, v0 = _v[t.v[0]];
      if (n.y == 0) continue;
      final proj = Vec(p.x, p.y - (_dot(n, p) - _dot(n, v0)) / n.y, p.z);
      final (ok, c) = closestInTri(i, proj, r);
      if (!ok) continue;
      final d = _len(_sub(c!, proj));
      if (d < _epsIn) return (true, c);
      if (!have || _len(_sub(proj, best)) > d) {
        best = c;
        have = true;
      }
    }
    return (false, best);
  }

  /// The down-ray from `p + (0, h, 0)` (radius 0): (exact, point).
  /// Tri 0 seeds the best without the disabled check.
  (bool, Vec) downRay(Vec p, double h, {bool includeDisabled = false}) {
    final ox = p.x, oy = p.y + h, oz = p.z;
    final cp = _cp;
    // Each tri's hit below the origin (its y; x and z are the origin's, or
    // all zero when the tri is vertical) and its clamp, over numbers.
    var hx = 0.0, hy = 0.0, hz = 0.0;
    var bx = 0.0, by = 0.0, bz = 0.0;
    var bd = 3.4028234663852886e38;
    for (var i = 0; i < _t.length; i++) {
      if (i != 0 && !includeDisabled && !_usable(i)) continue;
      final t = _t[i], n = t.n, v0 = _v[t.v[0]];
      if (n.y == 0) {
        hx = hy = hz = 0;
      } else {
        final d =
            ((n.x * ox + n.y * oy + n.z * oz) -
                (n.x * v0.x + n.y * v0.y + n.z * v0.z)) /
            n.y;
        hx = ox;
        hy = oy - d;
        hz = oz;
      }
      var cx = 0.0, cy = 0.0, cz = 0.0;
      if (_closestInto(i, hx, hy, hz, 0, false) == 1) {
        cx = cp[0];
        cy = cp[1];
        cz = cp[2];
      }
      if (i == 0) {
        bx = cx;
        by = cy;
        bz = cz;
        if (h >= (p.y - hy).abs()) {
          bd = math.sqrt((bx - hx) * (bx - hx) + (bz - hz) * (bz - hz));
        }
        continue;
      }
      if (h < (p.y - hy).abs()) continue;
      final d = math.sqrt((cx - hx) * (cx - hx) + (cz - hz) * (cz - hz));
      if (d < _epsIn) return (true, Vec(cx, cy, cz));
      if (bd > d) {
        bd = d;
        bx = cx;
        by = cy;
        bz = cz;
      }
    }
    return (false, Vec(bx, by, bz));
  }

  /// The down-ray in general: a ray from [o] along [dir] (radius [r]). Each tri's
  /// plane hit `o − dir·(n·(o − v0))/(n·dir)` ((0,0,0) when n·dir is 0) is
  /// clamped into the tri; with [height] −1 the 3D distance clamp→hit ranks
  /// them, else the xz one, skipping tris with `height < |o.y − height −
  /// hit.y|`. Under 1e-5 returns at once (exact); tri 0 seeds the best
  /// without the disabled check. Null without tris (out untouched).
  (bool, Vec)? ray(
    Vec o,
    Vec dir, {
    double r = 0,
    double height = -1,
    bool includeDisabled = false,
  }) {
    if (_t.isEmpty) return null;
    Vec hitOf(int i) {
      final t = _t[i], n = t.n, v0 = _v[t.v[0]];
      final den = _dot(n, dir);
      if (den == 0) return Vec.zero;
      final k = (_dot(n, o) - _dot(n, v0)) / den;
      return Vec(o.x - dir.x * k, o.y - dir.y * k, o.z - dir.z * k);
    }

    const max = 3.4028234663852886e38;
    double dist(Vec c, Vec hit) {
      if (height == -1) return _len(_sub(c, hit));
      if (height < (o.y - height - hit.y).abs()) return max;
      return math.sqrt(
        (c.z - hit.z) * (c.z - hit.z) + (c.x - hit.x) * (c.x - hit.x),
      );
    }

    var hit = hitOf(0);
    final (ok0, c0) = closestInTri(0, hit, r);
    var best = ok0 ? c0! : Vec.zero;
    var bd = dist(best, hit);
    for (var i = 1; i < _t.length; i++) {
      if (!includeDisabled && !_usable(i)) continue;
      hit = hitOf(i);
      final (ok, c) = closestInTri(i, hit, r);
      final cc = ok ? c! : Vec.zero;
      final d = dist(cc, hit);
      if (d == max) continue;
      if (d < _epsIn) return (true, cc);
      if (bd > d) {
        bd = d;
        best = cc;
      }
    }
    return (false, best);
  }

  /// The position query: the down-ray with [height] ≠ −1, else the
  /// nearest point; null without tris.
  Vec? position(Vec p, double r, {double height = -1}) {
    if (_t.isEmpty) return null;
    return height != -1 ? downRay(p, height).$2 : nearest(p, r).$2;
  }

  /// The place on the usable tris nearest to ([x], [z]) as seen from above,
  /// into [out] as x, y, z. Of several floors it takes the one nearest to
  /// [y]. Returns the way to it, 0 on the boxes and infinity without a tri.
  double nearestFlat(double x, double y, double z, Float64List out) {
    var best = double.infinity, rise = double.infinity;
    for (var i = 0; i < _t.length; i++) {
      if (!_usable(i)) continue;
      final t = _t[i], a = _v[t.v[0]], n = t.n;
      if (n.y == 0) continue;
      var px = x, pz = z, way = 0.0, left = false, right = false;
      var edge = double.infinity;
      for (var e = 0; e < 3; e++) {
        final p = _v[t.v[e]], q = _v[t.v[e == 2 ? 0 : e + 1]];
        final dx = q.x - p.x, dz = q.z - p.z;
        final wx = x - p.x, wz = z - p.z;
        final side = dx * wz - dz * wx;
        if (side > 0) left = true;
        if (side < 0) right = true;
        final dd = dx * dx + dz * dz;
        final u = dd == 0 ? 0.0 : clampDouble((wx * dx + wz * dz) / dd, 0, 1);
        final ex = p.x + dx * u, ez = p.z + dz * u;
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
      final py = a.y - (n.x * (px - a.x) + n.z * (pz - a.z)) / n.y;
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

  (Vec, Vec) _portal(int i, int j, double r) {
    final t = _t[i];
    final a = _v[t.v[j]], b = _v[t.v[(j + 1) % 3]];
    var u = _sub(b, a);
    final l = _len(u);
    if (l * l - 1e-20 >= 0) u = _mul(u, 1 / l);
    return (_add(a, _mul(u, r)), _sub(b, _mul(u, r)));
  }

  /// The path build: null when no path.
  WalkPath? path(Vec start, Vec end, {double r = 0, bool noFallback = false}) {
    for (final t in _t) {
      t.flags &= ~0x10;
    }
    var st = start, en = end;
    var ts = findTri(st);
    if (ts == -1) {
      st = nearest(start, r).$2;
      ts = findTri(st);
    }
    var te = findTri(en);
    if (te == -1) {
      en = nearest(end, r).$2;
      te = findTri(en);
    }
    if (ts == -1 || te == -1) return null;
    if (ts == te) return WalkPath([(st, en, ts)], st, en);
    final visited = <int>{};
    final open = <_Node>[];
    void push(_Node n) {
      // std::set keyed by f: an equal f is dropped.
      if (open.any((o) => o.f == n.f)) return;
      open.add(n);
      open.sort((a, b) => a.f.compareTo(b.f));
    }

    for (var j = 0; j < 3; j++) {
      final w = _t[ts].dest[j];
      if (w < 0 || !_usable(w)) continue;
      final (a, b) = _portal(ts, j, r);
      final x = _segSegClosestOnFirst(a, b, st, en);
      push(_Node(ts, ts, j, _len(_sub(st, x)), _len(_sub(x, en)), null, x));
    }
    var bestH = 9999999.0;
    var closest = -1;
    var found = false;
    while (open.isNotEmpty) {
      final node = open.removeAt(0);
      visited.add(node.tri);
      _t[node.tri].flags |= 0x10;
      if (node.h - bestH < 0) bestH = node.h;
      if (found || node.h == bestH) {
        found = true;
        if (node.h == bestH) closest = node.next;
      }
      final u = _t[node.tri].dest[node.edge];
      // The prune tests the unshrunk portals: Minecraft2.exe's build passes 0
      // there
      // whatever the radius (formats/s2/bindings.md, "Pathing and movers").
      if (u == te) return WalkPath(_pull(node, st, en, 0), st, en);
      if (!_usable(u)) continue;
      for (var k = 0; k < 3; k++) {
        final w = _t[u].dest[k];
        if (w < 0 || !_usable(w) || visited.contains(w)) continue;
        final (a, b) = _portal(u, k, r);
        final x = _segSegClosestOnFirst(a, b, node.x, en);
        push(
          _Node(
            u,
            w,
            k,
            node.g + _len(_sub(node.x, x)),
            _len(_sub(x, en)),
            node,
            x,
          ),
        );
      }
    }
    if (closest > -1 && !noFallback) {
      final (ok, p) = closestInTri(closest, en, r);
      if (ok) return path(st, p!, r: r, noFallback: true);
    }
    return null;
  }

  /// The line-of-sight test: 0 none crossed, 1 clear, 2 blocked.
  int _los(Vec from, Vec to, _Node? node, double r, _Node? stop) {
    var dx = to.x - from.x, dz = to.z - from.z;
    final l = math.sqrt(dx * dx + dz * dz);
    if (!(l < 1e-6)) {
      dx /= l;
      dz /= l;
    }
    final nx = -dz, nz = dx;
    var res = 0;
    while (node != null && !identical(node, stop)) {
      final (a, b) = _portal(node.tri, node.edge, r);
      bool side(Vec p) {
        var ax = p.x - from.x, az = p.z - from.z;
        final la = math.sqrt(ax * ax + az * az);
        if (!(1e-6 > la)) {
          ax /= la;
          az /= la;
        }
        return ax * nx + az * nz > 0;
      }

      if (side(a) == side(b)) return 2;
      res = 1;
      node = node.parent;
    }
    return res;
  }

  /// The prune's step: (the next node, the waypoint).
  (_Node?, Vec) _step(Vec from, Vec start, _Node node, double r) {
    var e = node.parent;
    var out = e?.x;
    final hd = math.sqrt(
      (start.x - from.x) * (start.x - from.x) +
          (start.z - from.z) * (start.z - from.z),
    );
    final slope = (hd >= -1e-6 && hd <= 1e-6)
        ? 999999.875
        : ((start.y - from.y) / hd).abs();
    var res = 0;
    if (_slopeMax > slope) {
      if (e == null) return (null, start);
      while (e!.parent != null) {
        final cand = e.parent!;
        res = _los(from, cand.x, node, r, cand);
        if (res != 1) break;
        e = cand;
        out = e.x;
      }
      if (res == 1 && e.parent == null) {
        if (_los(from, start, node, r, null) == 1) return (null, start);
      }
      return (e, out!);
    }
    if (e == null) return (null, start);
    return (e, out!);
  }

  List<(Vec, Vec, int)> _pull(_Node goal, Vec start, Vec end, double r) {
    final segs = <(Vec, Vec, int)>[];
    var (nxt, p) = _step(end, start, goal, r);
    segs.add((p, end, goal.next));
    var node = nxt;
    while (node != null) {
      final from = p;
      final (n2, p2) = _step(from, start, node, r);
      p = n2 == null ? start : p2;
      segs.add((p, node.x, node.tri));
      node = n2;
    }
    return segs.reversed.toList();
  }

  /// WalkBoxesDisableTri (0-based; out of range ignored) and EnableAll.
  void disableTri(int i, [bool on = true]) {
    if (i < 0 || i >= _t.length) return;
    on ? _t[i].flags |= 0x20 : _t[i].flags &= ~0x20;
  }

  void enableAll() {
    for (final t in _t) {
      t.flags &= ~0x20;
    }
  }

  /// WalkBoxesDisableAreaAroundAgent / EnableAreaAroundAgent's sweep: each
  /// tri whose corners, taken into the box's frame (conj(q)·(v − t)),
  /// overlap the box [lo]..[hi] is script-disabled (flag 0x20) or enabled
  /// again.
  void setArea(Vec lo, Vec hi, Quat q, Vec t, {required bool disable}) {
    final inv = q.conj;
    for (final tri in _t) {
      final c = [for (final i in tri.v.take(3)) inv.rotate(_v[i] - t)];
      if (!_triBoxOverlap(c, lo, hi)) continue;
      disable ? tri.flags |= 0x20 : tri.flags &= ~0x20;
    }
  }

  /// WalkBoxesValidatePosition: in a tri that isn't script-disabled.
  bool validate(Vec p) {
    final i = findTri(p);
    return i >= 0 && _t[i].flags & 0x20 == 0;
  }

  bool triBlocked(int i) => !_usable(i);
}

/// Whether triangle [c] (three points) overlaps the box [lo]..[hi]: the
/// separating-axis test over the box faces, the triangle's plane and the
/// nine edge cross products (Akenine-Möller). The exe's test starts from
/// outcodes; the answer is the same but for touching contacts [INF].
bool _triBoxOverlap(List<Vec> c, Vec lo, Vec hi) {
  final centre = Vec((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2);
  final h = [(hi.x - lo.x) / 2, (hi.y - lo.y) / 2, (hi.z - lo.z) / 2];
  final v = [for (final p in c) p - centre];
  List<double> xyz(Vec p) => [p.x, p.y, p.z];
  final pts = [for (final p in v) xyz(p)];
  // The box's face normals.
  for (var k = 0; k < 3; k++) {
    final mn = math.min(pts[0][k], math.min(pts[1][k], pts[2][k]));
    final mx = math.max(pts[0][k], math.max(pts[1][k], pts[2][k]));
    if (mn > h[k] || mx < -h[k]) return false;
  }
  bool separated(List<double> axis) {
    var r = 0.0;
    for (var k = 0; k < 3; k++) {
      r += h[k] * axis[k].abs();
    }
    var mn = double.infinity, mx = -double.infinity;
    for (final p in pts) {
      final d = p[0] * axis[0] + p[1] * axis[1] + p[2] * axis[2];
      mn = math.min(mn, d);
      mx = math.max(mx, d);
    }
    return mn > r || mx < -r;
  }

  final e = [for (var i = 0; i < 3; i++) v[(i + 1) % 3] - v[i]];
  // The triangle's plane.
  final n = e[0].cross(e[1]);
  if (separated(xyz(n))) return false;
  // The edge × box axis products.
  const axes = [Vec(1, 0, 0), Vec(0, 1, 0), Vec(0, 0, 1)];
  for (final ed in e) {
    for (final a in axes) {
      final x = ed.cross(a);
      if (x.x == 0 && x.y == 0 && x.z == 0) continue;
      if (separated(xyz(x))) return false;
    }
  }
  return true;
}
