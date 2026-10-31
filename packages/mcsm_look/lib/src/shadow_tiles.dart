import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

/// S1's screen-tile cull of the shadow apply passes [EXE 0x682f20, 0x98bf00,
/// 0x989dc0, 0x680890, 0x989bc0, 0x989540, 0x989910, 0x6845c0, 0x989e00,
/// 0x680c50 → 0x680820 → 0x989f50, 0x9f4af0, 0x9f71c0/0x9f59f0, 0x989190,
/// 0x988f10, 0x6804e0; docs/formats/visual.md "Type 9", "The apply's screen
/// tiles"].
///
/// The view is cut into [columns] × [rows] frustum columns (20 × 10 at any
/// render size, 0x98bf00). Each shadow light's receivers (visible render
/// objects with Receive Shadows in the light's group) are rasterised into a
/// receiver grid by their bounding spheres ([ReceiverGrid]). Each caster's
/// box, swept along the light to where it leaves the view, then marks the
/// cells where its shadow can reach a receiver ([LightGrid.markCaster]): a
/// sub-rectangle of the cell and the depth range of the receivers' slab
/// inside the sweep. A map's apply pass draws one quad per marked cell whose
/// range meets the map's [a, b] (type 9: the cascade's splits; type 3: the
/// camera's near and far), over the cell's sub-rectangle, at the depth
/// max(cell min, a) with ZFUNC LESSEQUAL ([LightGrid.covers]). So a cascade
/// never shades pixels nearer than its own near split, and a cell whose
/// shadowed receivers all lie past b gets nothing from it.
///
/// View space here is the exe's (ctx+0x70 = world → view × scale(1, 1, −1)):
/// x right, y up, z the depth along the view (positive in front).
const int tileColumns = 20, tileRows = 10;

/// The camera as the grid sees it.
class TileCamera {
  TileCamera({
    required this.view,
    required this.near,
    required this.far,
    required this.tanHalfFovY,
    required this.aspect,
  }) : _planes = _frustumPlanes(near, far, tanHalfFovY, aspect);

  /// World (Telltale frame) → view: x right, y up, z depth.
  final Matrix4 view;
  final double near, far, tanHalfFovY, aspect;

  /// The six frustum planes in view space, inside where n·p + d ≥ 0.
  final List<(Vector3, double)> _planes;

  double halfH(double z) => tanHalfFovY * z;
  double halfW(double z) => aspect * tanHalfFovY * z;

  Vector3 toView(Vector3 world) => view.transformed3(world);

  /// The direction [world] (a vector) in view space.
  Vector3 dirToView(Vector3 world) => view.getRotation().transformed(world);

  static List<(Vector3, double)> _frustumPlanes(
    double near,
    double far,
    double t,
    double aspect,
  ) {
    final tx = aspect * t;
    Vector3 n(double x, double y, double z) => Vector3(x, y, z)..normalize();
    return [
      (Vector3(0, 0, 1), -near), // near: z ≥ near
      (Vector3(0, 0, -1), far), // far: z ≤ far
      (n(1, 0, tx), 0), // left: x ≥ −tx·z
      (n(-1, 0, tx), 0), // right: x ≤ tx·z
      (n(0, 1, t), 0), // bottom: y ≥ −t·z
      (n(0, -1, t), 0), // top: y ≤ t·z
    ];
  }
}

/// A cell range (inclusive) and the clamped depth range of a view box
/// (0x989540); null when the box is past the far plane or before the near
/// one.
({int x0, int x1, int y0, int y1, double z0, double z1})? tileRange(
  TileCamera cam,
  Vector3 mn,
  Vector3 mx,
) {
  if (cam.near > mx.z || mn.z > cam.far) return null;
  final z0 = mn.z - cam.near >= 0 ? mn.z : cam.near;
  final z1 = mx.z - cam.far >= 0 ? cam.far : mx.z;
  final hw0 = cam.halfW(z0), hw1 = cam.halfW(z1);
  final hh0 = cam.halfH(z0), hh1 = cam.halfH(z1);
  final cw0 = 2 * hw0 / tileColumns, cw1 = 2 * hw1 / tileColumns;
  final ch0 = 2 * hh0 / tileRows, ch1 = 2 * hh1 / tileRows;
  // cvttss2si for the low edges, the CRT ceil + _ftol2 for the high ones.
  final xa = ((mn.x + hw0) / cw0).truncate();
  final xb = ((mn.x + hw1) / cw1).truncate();
  final xc = ((mx.x + hw0) / cw0).ceil();
  final xd = ((mx.x + hw1) / cw1).ceil();
  final ya = ((mn.y + hh0) / ch0).truncate();
  final yb = ((mn.y + hh1) / ch1).truncate();
  final yc = ((mx.y + hh0) / ch0).ceil();
  final yd = ((mx.y + hh1) / ch1).ceil();
  return (
    x0: math.max(0, math.min(xa, xb)),
    x1: math.min(math.max(xc, xd), tileColumns - 1),
    y0: math.max(0, math.min(ya, yb)),
    y1: math.min(math.max(yc, yd), tileRows - 1),
    z0: z0,
    z1: z1,
  );
}

/// One light's receivers, rasterised by their bounding spheres (0x989bc0;
/// 104-byte cells: the depth range, then the slab corners, 0x989910).
class ReceiverGrid {
  ReceiverGrid(this.camera);
  final TileCamera camera;

  final min = Float64List(tileColumns * tileRows)
    ..fillRange(0, tileColumns * tileRows, double.maxFinite);
  final max = Float64List(tileColumns * tileRows)
    ..fillRange(0, tileColumns * tileRows, -double.maxFinite);

  /// A receiver's world sphere (0x69dd00: centre q·c + T, radius as stored).
  void addSphere(Vector3 centre, double radius) {
    final v = camera.toView(centre);
    final r = Vector3.all(radius);
    final t = tileRange(camera, v - r, v + r);
    if (t == null) return;
    for (var y = t.y0; y <= t.y1; y++) {
      for (var x = t.x0; x <= t.x1; x++) {
        final i = y * tileColumns + x;
        if (t.z0 < min[i]) min[i] = t.z0;
        if (t.z1 > max[i]) max[i] = t.z1;
      }
    }
  }

  /// A receiver with no known bounds: every cell over the whole view depth
  /// (no cull for it).
  void addEverywhere() {
    for (var i = 0; i < tileColumns * tileRows; i++) {
      if (camera.near < min[i]) min[i] = camera.near;
      if (camera.far > max[i]) max[i] = camera.far;
    }
  }

  bool occupied(int i) => max[i] >= 0;

  /// Cell [i]'s slab: its frustum column between its min and max depth, 8
  /// corners (x0, y0), (x1, y0), (x1, y1), (x0, y1) at min, then at max.
  List<Vector3> slab(int i) => _slabs[i] ??= _slab(i);

  /// The occupied cells' slabs, made once per grid (each caster reads them).
  final _slabs = List<List<Vector3>?>.filled(tileColumns * tileRows, null);

  List<Vector3> _slab(int i) {
    final cx = i % tileColumns, cy = i ~/ tileColumns;
    Vector3 c(double z, int dx, int dy) {
      final hw = camera.halfW(z), hh = camera.halfH(z);
      final cw = 2 * hw / tileColumns, ch = 2 * hh / tileRows;
      return Vector3((cx + dx) * cw - hw, (cy + dy) * ch - hh, z);
    }

    final a = min[i], b = max[i];
    return [
      c(a, 0, 0),
      c(a, 1, 0),
      c(a, 1, 1),
      c(a, 0, 1),
      c(b, 0, 0),
      c(b, 1, 0),
      c(b, 1, 1),
      c(b, 0, 1),
    ];
  }
}

/// The box faces (table 0xda7e20: corner indices; corners in 0x6a8910's
/// order, 0 (−, −, −), 1 (−, −, +), 2 (−, +, +), 3 (−, +, −), 4..7 the same
/// with +x).
const _boxFaces = [
  [7, 3, 2, 6],
  [4, 5, 1, 0],
  [0, 1, 2, 3],
  [4, 7, 6, 5],
  [0, 3, 7, 4],
  [1, 5, 6, 2],
];

/// The box edges (table 0xda7cd0): corners a, b, the mask of their two faces
/// and the face whose being lit alone swaps a and b.
const _boxEdges = [
  (0, 1, 6, 4),
  (1, 2, 36, 4),
  (2, 3, 5, 4),
  (3, 0, 20, 4),
  (5, 4, 10, 8),
  (4, 7, 24, 8),
  (7, 6, 9, 8),
  (6, 5, 40, 8),
  (0, 4, 18, 2),
  (5, 1, 34, 2),
  (2, 6, 33, 1),
  (7, 3, 17, 1),
];

/// The slab's faces (its corner order, [ReceiverGrid.slab]).
const _slabFaces = [
  [0, 1, 2, 3],
  [4, 5, 6, 7],
  [0, 1, 5, 4],
  [1, 2, 6, 5],
  [2, 3, 7, 6],
  [3, 0, 4, 7],
];

/// One light's (type 9) or one caster's (type 3) marked cells (24-byte
/// cells, 0x98b940: a cell-local rectangle, empty (1, 1, −1, −1), and a
/// depth range, min +max float, max −1).
class LightGrid {
  LightGrid(this.receivers, Vector3 lightTravelWorld)
    : _lv = _unit(receivers.camera.dirToView(lightTravelWorld));
  final ReceiverGrid receivers;
  final Vector3 _lv;

  static Vector3 _unit(Vector3 v) {
    // 0x989e00: not normalised when |v|² < 1e-20.
    final l2 = v.length2;
    return l2 - 1e-20 >= 0 ? v / math.sqrt(l2) : v;
  }

  static const _n = tileColumns * tileRows;
  final rect = Float64List(4 * _n)
    ..setAll(0, [
      for (var i = 0; i < _n; i++) ...[1.0, 1.0, -1.0, -1.0],
    ]);
  final min = Float64List(_n)..fillRange(0, _n, double.maxFinite);
  final max = Float64List(_n)..fillRange(0, _n, -1);

  /// Marks the cells a caster's shadow can reach (0x989f50): [centre] and
  /// [corners] are its world box (0x6a8910; corners in that order).
  void markCaster(Vector3 centre, List<Vector3> corners) {
    final cam = receivers.camera;
    final lv = _lv;
    final pv = cam.toView(centre);
    final hd = (corners[0] - centre).length;
    // How far along the light the sweep runs: to where it leaves the view.
    var tExit = double.maxFinite;
    var any = false;
    for (final (n, d) in cam._planes) {
      final dn = n.dot(lv);
      final dist = n.dot(pv) + d;
      if (dn < 0 && dist >= 0) {
        final t = (-1 / dn) * dist;
        if (t >= 0) {
          any = true;
          if (t < tExit) tExit = t;
        }
      }
    }
    if (!any) return;
    final ext = 2 * hd + tExit;
    final vc = [for (final c in corners) cam.toView(c)];
    final sweep = lv * ext;
    final mn = pv.clone(), mx = pv.clone();
    for (final c in vc) {
      Vector3.min(mn, c, mn);
      Vector3.max(mx, c, mx);
      final e = c + sweep;
      Vector3.min(mn, e, mn);
      Vector3.max(mx, e, mx);
    }
    final range = tileRange(cam, mn, mx);
    if (range == null) return;
    final planes = sweepPlanes(vc, lv, ext);
    for (var y = range.y0; y <= range.y1; y++) {
      for (var x = range.x0; x <= range.x1; x++) {
        final i = y * tileColumns + x;
        if (!receivers.occupied(i)) continue;
        final box = _clippedBox(receivers.slab(i), planes);
        if (box == null) continue;
        _mark(i, x, y, box.$1, box.$2);
      }
    }
  }

  /// The swept box's side planes (0x9f4af0): one per silhouette edge, the
  /// edge and the light direction, inside where n·p + d ≥ 0 (no caps: the
  /// prism is unbounded along the light).
  ///
  /// As the exe makes them, with no orientation fix-up: each face's normal
  /// is (P[q1] − P[q0]) × (P[q3] − P[q0]) of its corners in view space, in
  /// the table's winding (outward in a right-handed frame, so inward in the
  /// mirrored view), and the face is in the set when n·L > −1e-6 (the lit
  /// and edge-on faces). An edge joining a face in the set to one outside
  /// gives a plane through it along L; it runs a → b, or b → a when the face
  /// in the set is the edge's swap face, and that direction makes every
  /// plane face the prism's inside. Normals with |n|² under 1e-20 aren't
  /// scaled (0xc2d460). [ORACLE 2026-10-31, Wine gdb at 0x98a8c0, Ep106
  /// swamp: a caster's 6 planes, these values to float precision.]
  static List<(Vector3, double)> sweepPlanes(
    List<Vector3> vc,
    Vector3 lv,
    double ext,
  ) {
    void unit(Vector3 n) {
      final l2 = n.length2;
      if (l2 - 1e-20 >= 0) n.scale(1 / math.sqrt(l2));
    }

    var bits = 0;
    for (var f = 0; f < 6; f++) {
      final q = _boxFaces[f];
      final n = (vc[q[1]] - vc[q[0]]).cross(vc[q[3]] - vc[q[0]]);
      unit(n);
      // 0xc42c90: −9.99999997e-7.
      if (n.dot(lv) > -9.99999997e-7) bits |= 1 << f;
    }
    final out = <(Vector3, double)>[];
    for (final (a0, b0, mask, swap) in _boxEdges) {
      final m = mask & bits;
      if (m == 0 || m == mask) continue;
      var a = a0, b = b0;
      if (m == swap) (a, b) = (b, a);
      final pa = vc[a], pb = vc[b];
      // The sweep as (Pa + L·ext) − Pa (0x9f4cbc–0x9f4cf1).
      final u = (pa + lv * ext) - pa;
      final n = (pb - pa).cross(u);
      unit(n);
      out.add((n, -n.dot(pa)));
    }
    return out;
  }

  /// The view box of what of the slab lies inside every plane (0x9f71c0 →
  /// 0x9f59f0), null when nothing does.
  static (Vector3, Vector3)? _clippedBox(
    List<Vector3> slab,
    List<(Vector3, double)> planes,
  ) {
    // Fast paths (perf; the same box): every corner outside one plane: no
    // part survives; inside every plane: the slab's own box.
    var allIn = true;
    for (final (n, d) in planes) {
      var inside = 0;
      for (final p in slab) {
        if (n.x * p.x + n.y * p.y + n.z * p.z + d >= 0) inside++;
      }
      if (inside == 0) return null;
      if (inside < slab.length) allIn = false;
    }
    if (allIn) {
      final lo = slab.first.clone(), hi = slab.first.clone();
      for (final p in slab) {
        Vector3.min(lo, p, lo);
        Vector3.max(hi, p, hi);
      }
      return (lo, hi);
    }
    // Sutherland–Hodgman on each face in flat buffers (perf: no vectors).
    var lx = double.infinity, ly = double.infinity, lz = double.infinity;
    var hx = double.negativeInfinity,
        hy = double.negativeInfinity,
        hz = double.negativeInfinity;
    var any = false;
    final a = _clipA, b = _clipB;
    for (final f in _slabFaces) {
      var n = 4;
      for (var k = 0; k < 4; k++) {
        final p = slab[f[k]];
        a[3 * k] = p.x;
        a[3 * k + 1] = p.y;
        a[3 * k + 2] = p.z;
      }
      var src = a, dst = b;
      for (final (pn, pd) in planes) {
        if (n == 0) break;
        final nx = pn.x, ny = pn.y, nz = pn.z;
        var m = 0;
        for (var i = 0; i < n; i++) {
          final j = i + 1 == n ? 0 : i + 1;
          final px = src[3 * i], py = src[3 * i + 1], pz = src[3 * i + 2];
          final qx = src[3 * j], qy = src[3 * j + 1], qz = src[3 * j + 2];
          final dp = nx * px + ny * py + nz * pz + pd;
          final dq = nx * qx + ny * qy + nz * qz + pd;
          if (dp >= 0) {
            dst[3 * m] = px;
            dst[3 * m + 1] = py;
            dst[3 * m + 2] = pz;
            m++;
          }
          if ((dp >= 0) != (dq >= 0)) {
            final t = dp / (dp - dq);
            dst[3 * m] = px + (qx - px) * t;
            dst[3 * m + 1] = py + (qy - py) * t;
            dst[3 * m + 2] = pz + (qz - pz) * t;
            m++;
          }
        }
        n = m;
        final tmp = src;
        src = dst;
        dst = tmp;
      }
      for (var i = 0; i < n; i++) {
        any = true;
        final x = src[3 * i], y = src[3 * i + 1], z = src[3 * i + 2];
        if (x < lx) lx = x;
        if (y < ly) ly = y;
        if (z < lz) lz = z;
        if (x > hx) hx = x;
        if (y > hy) hy = y;
        if (z > hz) hz = z;
      }
    }
    return any ? (Vector3(lx, ly, lz), Vector3(hx, hy, hz)) : null;
  }

  static final _clipA = Float64List(3 * 32), _clipB = Float64List(3 * 32);

  /// 0x989190: the box in cell-local coordinates at its two depths, joined
  /// into the cell's rectangle; its depth range joins the cell's.
  void _mark(int i, int cx, int cy, Vector3 mn, Vector3 mx) {
    final cam = receivers.camera;
    double u(double x, double z) {
      final hw = cam.halfW(z), cw = 2 * hw / tileColumns;
      return (x - (cx * cw - hw)) / cw;
    }

    double v(double y, double z) {
      final hh = cam.halfH(z), ch = 2 * hh / tileRows;
      return (y - (cy * ch - hh)) / ch;
    }

    double sat(double s) => s < 0 ? 0 : (s > 1 ? 1 : s);
    final u0 = sat(math.min(u(mn.x, mn.z), u(mn.x, mx.z)));
    final v0 = sat(math.min(v(mn.y, mn.z), v(mn.y, mx.z)));
    final u1 = sat(math.max(u(mx.x, mn.z), u(mx.x, mx.z)));
    final v1 = sat(math.max(v(mx.y, mn.z), v(mx.y, mx.z)));
    final r = 4 * i;
    if (u0 < rect[r]) rect[r] = u0;
    if (v0 < rect[r + 1]) rect[r + 1] = v0;
    if (u1 > rect[r + 2]) rect[r + 2] = u1;
    if (v1 > rect[r + 3]) rect[r + 3] = v1;
    if (mn.z < min[i]) min[i] = mn.z;
    if (mx.z > max[i]) max[i] = mx.z;
  }

  /// Whether the apply of a map with depth range [a, b] has cell [i]
  /// (0x6804e0: max ≥ a and b > min).
  bool cellOn(int i, double a, double b) => max[i] >= a && b > min[i];

  /// Whether a map with range [a, b] writes the pixel at cell-local
  /// ([u], [v]) of cell [i] whose view depth is [depth]: inside the cell's
  /// rectangle and not nearer than max(cell min, a) (the quad's depth under
  /// LESSEQUAL).
  bool covers(int i, double u, double v, double depth, double a, double b) {
    if (!cellOn(i, a, b)) return false;
    final r = 4 * i;
    if (u < rect[r] || u > rect[r + 2] || v < rect[r + 1] || v > rect[r + 3]) {
      return false;
    }
    return depth >= math.max(min[i], a);
  }

  /// The shader's texels for a map with range [a, b]: per cell (u0, v0, u1,
  /// v1) then (max(min, a), 0, 0, 0), a cell off for this map being empty
  /// (u0 > u1). Into [out] at [offset], 8 floats per cell.
  void writeRow(Float32List out, int offset, double a, double b) {
    for (var i = 0; i < _n; i++) {
      final o = offset + 8 * i;
      if (cellOn(i, a, b)) {
        out[o] = rect[4 * i];
        out[o + 1] = rect[4 * i + 1];
        out[o + 2] = rect[4 * i + 2];
        out[o + 3] = rect[4 * i + 3];
        out[o + 4] = math.max(min[i], a);
      } else {
        out[o] = 1;
        out[o + 1] = 1;
        out[o + 2] = -1;
        out[o + 3] = -1;
        out[o + 4] = 1e30;
      }
      out[o + 5] = 0;
      out[o + 6] = 0;
      out[o + 7] = 0;
    }
  }
}
