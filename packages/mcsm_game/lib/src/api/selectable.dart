// The Selectable box and the queries built on it (see formats/telltale/
// engine-api/agents.md, "Screen, picking and the Selectable box"):
// selection centre and corners, on-screen, pixel scale, screen distance,
// box collision and containment, and picking.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show PropSet;
import 'package:prismarine_math/libm.dart' as libm;

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'math.dart' show luaToVec;
import 'rest.dart'
    show cameraFov, screenFocal, worldToScreen, worldToScreenInto;
import 'verb_gaps.dart';

// Key symbols, hashed once (the triggers ask every agent each frame).
final _extentsMin = symbolOfLua('Extents Min');
final _extentsMax = symbolOfLua('Extents Max');

/// An agent's Selectable box (local min, max). The component comes with
/// module_selectable, whose keys "Extents Min" / "Extents Max" feed it; an
/// agent whose chain has neither key has no Selectable.
(Vec, Vec)? selectableBox(GameSession s, GameAgent a) {
  final p = s.propsOf(a);
  // The answer holds while nothing in the agent's property chain changed
  // (its deep version): the triggers ask about every agent of their scene
  // each frame, and most have no Selectable (perf: Ep102's recap loads
  // whole Ep101 scenes, 10+ ms a frame of misses walking the chains).
  final version = p.deepVersion;
  if (identical(a.selectableSet, p)) {
    if (a.selectableVersion == version) return a.selectableBoxKept;
    // The chain changed (a key a chore drives, each frame): the box read
    // again in scratch, the kept one again while it reads the same (perf:
    // a memo record, two vectors and closures per animated agent a frame).
    final v = _boxScratch;
    final has = _readBoxInto(p, v);
    final had = a.selectableBoxKept;
    a.selectableVersion = version;
    if (!has) return a.selectableBoxKept = null;
    if (had != null && _sameBox(had, v)) return had;
    return a.selectableBoxKept = (Vec(v[0], v[1], v[2]), Vec(v[3], v[4], v[5]));
  }
  final v = _boxScratch;
  final box = _readBoxInto(p, v)
      ? (Vec(v[0], v[1], v[2]), Vec(v[3], v[4], v[5]))
      : null;
  a
    ..selectableSet = p
    ..selectableVersion = version
    ..selectableBoxKept = box;
  return box;
}

final _boxScratch = Float64List(6);

bool _sameBox((Vec, Vec) b, Float64List v) {
  final (lo, hi) = b;
  return _sameD(lo.x, v[0]) &&
      _sameD(lo.y, v[1]) &&
      _sameD(lo.z, v[2]) &&
      _sameD(hi.x, v[3]) &&
      _sameD(hi.y, v[4]) &&
      _sameD(hi.z, v[5]);
}

bool _sameD(double a, double b) =>
    (a == b && a.isNegative == b.isNegative) || (a.isNaN && b.isNaN);

/// The box's min and max into [out] (0..2, 3..5); false without either
/// key (no Selectable).
bool _readBoxInto(PropSet p, Float64List out) {
  final lo = _readKeyInto(p, _extentsMin, out, 0);
  final hi = _readKeyInto(p, _extentsMax, out, 3);
  if (!lo && !hi) return false;
  if (!lo) out.fillRange(0, 3, 0);
  if (!hi) out.fillRange(3, 6, 0);
  // Setup keeps the box non-flat: max = max(max, min + 0.001) per axis.
  for (var i = 0; i < 3; i++) {
    out[3 + i] = math.max(out[3 + i], f32(out[i] + 0.001));
  }
  return true;
}

bool _readKeyInto(PropSet p, int k, Float64List out, int at) {
  final v = p.get(k)?.value;
  if (v is! List || v.length < 3) return false;
  for (var i = 0; i < 3; i++) {
    out[at + i] = f32((v[i] as num).toDouble());
  }
  return true;
}

/// Corner [n] of a box: bit 0 picks min.x (else max.x), bit 1 y, bit 2 z.
Vec boxCorner((Vec, Vec) box, int n) {
  final (lo, hi) = box;
  return Vec(
    n & 1 != 0 ? lo.x : hi.x,
    n & 2 != 0 ? lo.y : hi.y,
    n & 4 != 0 ? lo.z : hi.z,
  );
}

/// The box centre `(max + min) · 0.5`, in the exe's order.
Vec boxCentre((Vec, Vec) box) => (box.$2 + box.$1).scale(0.5);

/// The 8 corners placed in the agent's world transform (rotation +
/// translation, no scale).
List<Vec> worldCorners(GameAgent a, (Vec, Vec) box) {
  final (p, q) = a.world;
  return [for (var n = 0; n < 8; n++) p + q.rotate(boxCorner(box, n))];
}

/// A camera-space point (the WorldToScreen frame: +z ahead).
Vec _toCamera(GameAgent cam, Vec p) {
  final (cp, cq) = cam.world;
  return cq.conj.rotate(p - cp);
}

/// Frustum test of [a]'s [box] placed in its world (rotation and
/// translation, no scale): off screen when every corner is outside the same
/// plane (behind the eye, or past one screen edge). The corners are placed
/// and taken into the camera's frame in scratch, with the vectors' float32
/// steps (perf: 24 vectors, two lists and five closures per ask; scripts ask
/// per selectable a frame).
bool boxOnScreenOf(GameSession s, GameAgent cam, GameAgent a, (Vec, Vec) box) {
  final aw = _onScreenWorlds, cw = _onScreenWorlds;
  a.worldInto(aw, 0);
  cam.worldInto(cw, 7);
  final (lo, hi) = box;
  final w = _corners, v = _camCorners;
  for (var n = 0; n < 8; n++) {
    Quat.placeOf(
      aw[3],
      aw[4],
      aw[5],
      aw[6],
      aw[0],
      aw[1],
      aw[2],
      n & 1 != 0 ? lo.x : hi.x,
      n & 2 != 0 ? lo.y : hi.y,
      n & 4 != 0 ? lo.z : hi.z,
      w,
      n * 3,
    );
    Quat.toLocalOf(
      cw[10],
      cw[11],
      cw[12],
      cw[13],
      cw[7],
      cw[8],
      cw[9],
      w[n * 3],
      w[n * 3 + 1],
      w[n * 3 + 2],
      v,
      n * 3,
    );
  }
  final f = screenFocal(s, cam);
  final hw = s.display.renderWidth / 2, hh = s.display.renderHeight / 2;
  // Every plane must have a corner inside.
  for (var plane = 0; plane < 5; plane++) {
    var any = false;
    for (var n = 0; n < 8 && !any; n++) {
      final x = v[n * 3], y = v[n * 3 + 1], z = v[n * 3 + 2];
      any = switch (plane) {
        0 => z > 0,
        1 => x * f <= hw * z,
        2 => -x * f <= hw * z,
        3 => y * f <= hh * z,
        _ => -y * f <= hh * z,
      };
    }
    if (!any) return false;
  }
  return true;
}

final _corners = Float64List(24), _camCorners = Float64List(24);

/// [boxOnScreenOf]'s agent's world (0..6) and camera's (7..13).
final _onScreenWorlds = Float64List(14);

/// [p]'s oriented box in world space into [PlacedBox.obb]: centre (its
/// placed centre), half extents, axes (the rotated unit axes), in kept
/// doubles (perf: a record, vectors and a list per placement).
void _obbInto(PlacedBox p, (Vec, Vec) box) {
  final (lo, hi) = box;
  final o = p.obb, w = p.world;
  final x = w[3], y = w[4], z = w[5], qw = w[6];
  o
    ..[0] = p.cx
    ..[1] = p.cy
    ..[2] = p.cz
    ..[3] = (hi.x - lo.x) / 2
    ..[4] = (hi.y - lo.y) / 2
    ..[5] = (hi.z - lo.z) / 2;
  Quat.rotateOf(x, y, z, qw, 1, 0, 0, o, 6);
  Quat.rotateOf(x, y, z, qw, 0, 1, 0, o, 9);
  Quat.rotateOf(x, y, z, qw, 0, 0, 1, o, 12);
  p.obbMade = true;
}

/// Separating-axis test of two oriented boxes (face axes of both, then the
/// nine edge cross products), over their kept doubles.
bool _obbOverlap(Float64List a, Float64List b) {
  final dx = b[0] - a[0], dy = b[1] - a[1], dz = b[2] - a[2];
  for (var i = 0; i < 3; i++) {
    final k = 6 + i * 3;
    if (_separates(a, b, dx, dy, dz, a[k], a[k + 1], a[k + 2])) return false;
  }
  for (var i = 0; i < 3; i++) {
    final k = 6 + i * 3;
    if (_separates(a, b, dx, dy, dz, b[k], b[k + 1], b[k + 2])) return false;
  }
  for (var i = 0; i < 3; i++) {
    final u = 6 + i * 3;
    final ux = a[u], uy = a[u + 1], uz = a[u + 2];
    for (var j = 0; j < 3; j++) {
      final v = 6 + j * 3;
      final vx = b[v], vy = b[v + 1], vz = b[v + 2];
      if (_separates(
        a,
        b,
        dx,
        dy,
        dz,
        uy * vz - uz * vy,
        uz * vx - ux * vz,
        ux * vy - uy * vx,
      )) {
        return false;
      }
    }
  }
  return true;
}

/// Whether axis (x, y, z) separates [a] and [b], [d] apart.
bool _separates(
  Float64List a,
  Float64List b,
  double dx,
  double dy,
  double dz,
  double x,
  double y,
  double z,
) {
  if (x * x + y * y + z * z < 1e-12) return false;
  return (dx * x + dy * y + dz * z).abs() >
      _obbRadius(a, x, y, z) + _obbRadius(b, x, y, z);
}

double _obbRadius(Float64List o, double x, double y, double z) {
  var r = 0.0;
  for (var i = 0; i < 3; i++) {
    final k = 6 + i * 3;
    r += o[3 + i].abs() * (o[k] * x + o[k + 1] * y + o[k + 2] * z).abs();
  }
  return r;
}

/// Whether [a]'s box [ba] and [c]'s box [bc] overlap in their world
/// transforms: a sphere reject, then the separating axes (see formats/
/// telltale/engine-api/walking.md, "Triggers").
/// [stamp]: the caller's placement epoch (the triggers' step, bumped
/// whenever Lua ran): an agent's placed box is computed once per stamp.
bool boxesOverlap(
  GameAgent a,
  (Vec, Vec) ba,
  GameAgent c,
  (Vec, Vec) bc, {
  int? stamp,
}) {
  final pa = _place(a, ba, stamp, _looseA), pc = _place(c, bc, stamp, _looseB);
  // The sphere reject (perf: the triggers test every Selectable of their
  // scene each frame): only pairs apart by more than a margin over the
  // float rounding of the separating-axis test are rejected, so the answer
  // is always the one that test gives.
  final dx = pc.cx - pa.cx, dy = pc.cy - pa.cy, dz = pc.cz - pa.cz;
  final d = math.sqrt(dx * dx + dy * dy + dz * dz);
  final r = pa.radius + pc.radius;
  if (d > r + 1e-2 + 1e-4 * (pa.scale + pc.scale + r)) return false;
  // Each placed box's oriented box made once per stamp: a trigger tests
  // every Selectable of its scene each frame, and a recap has several
  // scenes' agents.
  if (!pa.obbMade) _obbInto(pa, ba);
  if (!pc.obbMade) _obbInto(pc, bc);
  return _obbOverlap(pa.obb, pc.obb);
}

/// An agent's Selectable box placed in the world: its transform, and the
/// bounding sphere (centre, half diagonal; a non-unit rotation scales by
/// |q|²) with the magnitude of its centre.
final class PlacedBox {
  int stamp = -1;
  (Vec, Vec)? box;

  /// The agent's world (GameAgent.worldInto) at placement.
  final world = Float64List(7);
  double cx = 0, cy = 0, cz = 0, radius = 0, scale = 0;

  /// [box] at [world] as an oriented box ([boxesOverlap]; made when first
  /// needed after each placement, [obbMade]).
  final obb = Float64List(15);
  bool obbMade = false;
}

/// [boxesOverlap]'s placements without a stamp, kept (they are used only
/// within the call).
final _looseA = PlacedBox(), _looseB = PlacedBox();

PlacedBox _place(GameAgent a, (Vec, Vec) box, int? stamp, PlacedBox loose) {
  final cached = a.placedBox;
  if (stamp != null &&
      cached != null &&
      cached.stamp == stamp &&
      identical(cached.box, box)) {
    return cached;
  }
  final p = stamp == null ? loose : (cached ?? PlacedBox());
  final w = p.world;
  a.worldInto(w, 0);
  final (lo, hi) = box;
  // The centre placed in scratch, the vectors' float32 steps (perf: four
  // vectors per placement; triggers place every Selectable each frame).
  final c = _centre;
  Vec.centreInto(lo, hi, c, 0);
  Quat.placeOf(
    w[3],
    w[4],
    w[5],
    w[6],
    w[0],
    w[1],
    w[2],
    c[0],
    c[1],
    c[2],
    c,
    3,
  );
  final cx = c[3], cy = c[4], cz = c[5];
  final qx = w[3], qy = w[4], qz = w[5], qw = w[6];
  final x = hi.x - lo.x, y = hi.y - lo.y, z = hi.z - lo.z;
  p
    ..stamp = stamp ?? -1
    ..box = box
    ..obbMade = false
    ..cx = cx
    ..cy = cy
    ..cz = cz
    ..radius =
        0.5 *
        math.sqrt(x * x + y * y + z * z) *
        math.max(1.0, qx * qx + qy * qy + qz * qz + qw * qw)
    ..scale = cx.abs() + cy.abs() + cz.abs();
  if (stamp != null) a.placedBox = p;
  return p;
}

/// Ray against a box in the agent's frame: the entry distance (0 when the
/// origin is inside), or null on a miss.
double? rayBox(GameAgent a, (Vec, Vec) box, Vec origin, Vec dir) {
  final (p, q) = a.world;
  // The ray in the box's frame, in scratch (perf: two quaternions and three
  // vectors per test; a pick tests every selectable).
  final r = _ray;
  q
    ..conjRotateInto(origin.x - p.x, origin.y - p.y, origin.z - p.z, r, 0)
    ..conjRotateInto(dir.x, dir.y, dir.z, r, 3);
  final (lo, hi) = box;
  // Per axis in turn, the span in a kept pair (perf: three records of
  // boxed doubles and their list per test).
  final t = _span
    ..[0] = 0.0
    ..[1] = double.infinity;
  if (!_slab(t, r[0], r[3], lo.x, hi.x) ||
      !_slab(t, r[1], r[4], lo.y, hi.y) ||
      !_slab(t, r[2], r[5], lo.z, hi.z)) {
    return null;
  }
  return t[0];
}

final _span = Float64List(2), _ray = Float64List(6), _centre = Float64List(6);

/// One axis of [rayBox]'s slab test on the span [t] (t0, t1): false when
/// the ray misses.
bool _slab(Float64List t, double oi, double di, double l, double h) {
  if (di.abs() < 1e-12) return !(oi < l || oi > h);
  var a0 = (l - oi) / di, a1 = (h - oi) / di;
  if (a0 > a1) {
    final x = a0;
    a0 = a1;
    a1 = x;
  }
  t[0] = math.max(t[0], a0);
  t[1] = math.min(t[1], a1);
  return !(t[0] > t[1]);
}

/// Distance from [p] to the segment [a]–[b] in the screen plane.
double _segmentDistanceOf(
  double px,
  double py,
  double ax,
  double ay,
  double bx,
  double by,
) {
  final ex = bx - ax, ey = by - ay;
  final len2 = ex * ex + ey * ey;
  var t = len2 == 0 ? 0.0 : ((px - ax) * ex + (py - ay) * ey) / len2;
  t = t.clamp(0.0, 1.0);
  final dx = px - (ax + ex * t), dy = py - (ay + ey * t);
  return math.sqrt(dx * dx + dy * dy);
}

/// AgentDistanceToScreenPos's corners, placed and then projected, and one
/// corner's projection.
final _screenCorners = Float64List(24), _screenAt = Float64List(3);

// alloc-setup: binds once; its closures are what the scripts call.
void bindSelectableApi(LuaContext ctx) {
  final s = ctx.session;
  final o = ctx.objects;
  final b = ctx.api.bind;
  bool truthy(Object? v) => v != null && v != false;
  int pushVec(LuaThread L, Vec? v) {
    L.push(v == null ? null : o.vectors.push(v.x, v.y, v.z));
    return 1;
  }

  b('AgentGetSelectionCenter', (L) {
    final world = L.getTop() == 2 && truthy(L.arg(2));
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final box = a == null ? null : selectableBox(s, a);
    if (a == null || box == null) return pushVec(L, null);
    final c = boxCentre(box);
    if (!world) return pushVec(L, c);
    final (p, q) = a.world;
    return pushVec(L, p + q.rotate(c));
  });
  b('AgentGetCorner', (L) {
    final a = ctx.toAgent(L.arg(1));
    final n = (L.toNumber(2) ?? 0).truncate();
    L.setTop(0);
    final box = a == null ? null : selectableBox(s, a);
    return pushVec(L, box == null ? Vec.zero : boxCorner(box, n));
  });
  b('AgentGetSelectionScreenPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    if (a == null) return pushVec(L, null);
    final box = selectableBox(s, a);
    final (p, q) = a.world;
    final at = box == null ? p : p + q.rotate(boxCentre(box));
    return pushVec(L, worldToScreen(s, a.scene.camera, at) ?? Vec.zero);
  });
  b('AgentIsOnScreen', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final cam = a?.scene.camera;
    final box = a == null ? null : selectableBox(s, a);
    L.push(
      a != null && cam != null && box != null && boxOnScreenOf(s, cam, a, box),
    );
    return 1;
  });

  // AgentGetPixelScale: 0.2 · z · tan(½ · FOV ·
  // 0.75π/180 · aspect), z the agent's camera-space depth; aspect is the
  // camera's "Aspect Ratio" when > 0, else W/H. 1 without agent or camera.
  b('AgentGetPixelScale', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final cam = a?.scene.camera;
    if (a == null || cam == null) {
      L.push(1.0);
      return 1;
    }
    final z = _toCamera(cam, a.world.$1).z;
    final ar = s.propsOf(cam).get(symbolOfLua('Aspect Ratio'))?.value;
    final aspect = ar is num && ar > 0
        ? ar.toDouble()
        : s.display.renderWidth / s.display.renderHeight;
    final angle = cameraFov(s, cam) * 0.013089969754219055 * aspect * 0.5;
    L.push(f32(libm.tan(angle) * z * 0.20000000298023224));
    return 1;
  });

  // AgentDistanceToScreenPos: the least 2D distance from pos to
  // the 12 projected box edges; +inf with no agent, camera or Selectable.
  b('AgentDistanceToScreenPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    final pos = luaToVec(o, L.arg(2)) ?? Vec.zero;
    L.setTop(0);
    final cam = a?.scene.camera;
    final box = a == null ? null : selectableBox(s, a);
    if (a == null || cam == null || box == null) {
      L.push(double.infinity);
      return 1;
    }
    // A scene camera without a Camera projects no point, which fails the
    // binding.
    if (!cam.isCamera) worldToScreen(s, cam, Vec.zero)!;
    // The corners placed and projected in kept storage.
    final (p, q) = a.world;
    final (lo, hi) = box;
    final pts = _screenCorners, at = _screenAt;
    for (var n = 0; n < 8; n++) {
      q.placeInto(
        p,
        n & 1 != 0 ? lo.x : hi.x,
        n & 2 != 0 ? lo.y : hi.y,
        n & 4 != 0 ? lo.z : hi.z,
        pts,
        3 * n,
      );
      worldToScreenInto(s, cam, pts[3 * n], pts[3 * n + 1], pts[3 * n + 2], at);
      pts
        ..[3 * n] = at[0]
        ..[3 * n + 1] = at[1];
    }
    var best = double.infinity;
    for (var i = 0; i < 8; i++) {
      for (var bit = 1; bit <= 4; bit <<= 1) {
        if (i & bit == 0) {
          final j = i | bit;
          best = math.min(
            best,
            _segmentDistanceOf(
              pos.x,
              pos.y,
              pts[3 * i],
              pts[3 * i + 1],
              pts[3 * j],
              pts[3 * j + 1],
            ),
          );
        }
      }
    }
    L.push(f32(best));
    return 1;
  });

  // AgentCollide / AgentContaining: both boxes in
  // their world transforms; false when either agent or box is missing.
  bool boxes(
    LuaThread L,
    bool Function(GameAgent, (Vec, Vec), GameAgent, (Vec, Vec)) test,
  ) {
    final a = ctx.toAgent(L.arg(1)), c = ctx.toAgent(L.arg(2));
    L.setTop(0);
    final ba = a == null ? null : selectableBox(s, a);
    final bc = c == null ? null : selectableBox(s, c);
    return a != null &&
        c != null &&
        ba != null &&
        bc != null &&
        test(a, ba, c, bc);
  }

  b('AgentCollide', (L) {
    L.push(boxes(L, boxesOverlap));
    return 1;
  });
  b('AgentContaining', (L) {
    L.push(
      boxes(L, (a, ba, c, bc) {
        final (p, q) = a.world;
        const eps = 1e-5;
        return worldCorners(c, bc).every((w) {
          final l = q.conj.rotate(Vec(w.x - p.x, w.y - p.y, w.z - p.z));
          final (lo, hi) = ba;
          return l.x >= lo.x - eps &&
              l.x <= hi.x + eps &&
              l.y >= lo.y - eps &&
              l.y <= hi.y + eps &&
              l.z >= lo.z - eps &&
              l.z <= hi.z + eps;
        });
      }),
    );
    return 1;
  });

  (double, double) vector2(Object? v) {
    final u = o.vectors.of(v);
    if (u != null) return (u[0].toDouble(), u[1].toDouble());
    if (v is LuaTable) {
      double g(String k) => switch (v.get(k)) {
        final double d => d,
        final String s => stringToNumber(s) ?? 0,
        _ => 0,
      };
      return (g('x'), g('y'));
    }
    return (0, 0);
  }

  void bindPick(String name, {required bool pixels}) => b(name, (L) {
    final n = L.getTop();
    final (x, y) = vector2(L.arg(1));
    final sel = n < 2 || truthy(L.arg(2));
    final sceneArg = n >= 3 ? L.arg(3) : null;
    final only = sceneArg == null
        ? null
        : sceneArg is String
        ? s.scenes.scene(sceneArg)
        : ctx.toScene(sceneArg);
    L.setTop(0);
    final w = s.display.renderWidth, h = s.display.renderHeight;
    final a = pixels
        ? s.pick(
            (w * x).truncate() / w,
            (h * y).truncate() / h,
            selectableOnly: sel,
            scene: only,
          )
        : s.pick(x, y, selectableOnly: sel, scene: only);
    L.push(a == null ? null : ctx.agentTable(a));
    return 1;
  });
  bindPick('AgentAtScreenPos', pixels: true);
  bindPick('AgentAtLogicalScreenPos', pixels: false);

  // The selectable agents of a scene: "Game Selectable" ones, newest first
  // (the Selectable list's order); in camera also
  // visible and in the frustum, none without a camera.
  bool selectable(GameAgent a) =>
      selectableBox(s, a) != null &&
      s.propsOf(a).get(symbolOfLua('Game Selectable'))?.value == true;
  List<GameAgent> selectables(GameScene sc) => [
    for (final a in sc.agents.reversed)
      if (a.alive && selectable(a)) a,
  ];
  int pushList(LuaThread L, List<GameAgent> as) {
    final t = LuaTable();
    for (var i = 0; i < as.length; i++) {
      t.setInt(i + 1, ctx.agentTable(as[i]));
    }
    L.push(t);
    return 1;
  }

  GameScene? sceneArg(LuaThread L) => L.arg(1) is String
      ? s.scenes.scene(L.arg(1) as String)
      : ctx.toScene(L.arg(1));
  b('SceneGetSelectableAgents', (L) {
    final sc = sceneArg(L);
    L.setTop(0);
    return pushList(L, sc == null ? const [] : selectables(sc));
  });
  b('SceneGetSelectableAgentsInCamera', (L) {
    final sc = sceneArg(L);
    L.setTop(0);
    final cam = sc?.camera;
    if (sc == null || cam == null) return pushList(L, const []);
    return pushList(L, [
      for (final a in selectables(sc))
        if (!a.hidden && boxOnScreenOf(s, cam, a, selectableBox(s, a)!)) a,
    ]);
  });
  // IsAgentAtLogicalScreenPos(agent, pos): the agent's own hit
  // test at pos through its scene's camera.
  b('IsAgentAtLogicalScreenPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    final (x, y) = vector2(L.arg(2));
    L.setTop(0);
    final cam = a?.scene.camera;
    var box = a == null ? null : selectableBox(s, a);
    if (a == null || cam == null || box == null) {
      L.push(false);
      return 1;
    }
    if (isVerbIcon(a) && keepVerbGaps(s)) box = verbGapBox(s, a, box);
    final f = screenFocal(s, cam);
    final (cp, cq) = cam.world;
    final dir = cq.rotate(
      Vec(
        (s.display.renderWidth / 2 - x * s.display.renderWidth) / f,
        (s.display.renderHeight / 2 - y * s.display.renderHeight) / f,
        1,
      ),
    );
    L.push(rayBox(a, box, cp, dir) != null);
    return 1;
  });
  // RulesAddAgentSelectionFilter: a no-op in retail (see formats/telltale/
  // engine-api/agents.md, "Picking").
  b('RulesAddAgentSelectionFilter', (L) {
    L.setTop(0);
    return 0;
  });
}

// --- Picking (D3): a ray from each scene's camera through the point,
// against the Selectable boxes of visible agents in shown scenes; the
// highest scene priority wins, then the nearest hit.
final _gameSelectable = symbolOfLua('Game Selectable');

GameAgent? pickAt(
  GameSession s,
  double sx,
  double sy,
  bool selectableOnly,
  GameScene? only,
) {
  GameAgent? best;
  var bestPriority = -10000, bestT = double.infinity;
  final gaps = keepVerbGaps(s);
  for (final scene in s.scenes.active) {
    if (scene.hidden || (only != null && scene != only)) continue;
    if (scene.renderPriority < bestPriority) continue;
    final cam = scene.camera;
    if (cam == null) continue;
    final f = screenFocal(s, cam);
    final (cp, cq) = cam.world;
    final dir = cq.rotate(
      Vec(
        (s.display.renderWidth / 2 - sx * s.display.renderWidth) / f,
        (s.display.renderHeight / 2 - sy * s.display.renderHeight) / f,
        1,
      ),
    );
    for (final a in scene.agents) {
      // The camera's own agent is never picked.
      if (!a.alive || a.hidden || identical(a, cam)) continue;
      var box = selectableBox(s, a);
      if (box == null) continue;
      if (selectableOnly && s.propsOf(a).get(_gameSelectable)?.value != true) {
        continue;
      }
      if (gaps && isVerbIcon(a)) box = verbGapBox(s, a, box);
      final t = rayBox(a, box, cp, dir);
      if (t == null) continue;
      if (scene.renderPriority > bestPriority || t < bestT) {
        best = a;
        bestPriority = scene.renderPriority;
        bestT = t;
      }
    }
  }
  return best;
}
