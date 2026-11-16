// The cursor queries on an agent, traced in Minecraft2.exe
// (formats/s2/bindings.md "The cursor on an agent"): where the cursor's ray meets the agent's Selectable box, which
// Build.lua's GetSideFromAgent turns into the face a block goes on.
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';
import '../util/math3d.dart';
import 'math.dart' show pushVec;
import 'rest.dart' show screenFocal;
import 'selectable.dart' show selectableBox;

final _gameSelectable = symbolOfLua('Game Selectable');

// alloc-setup: binds once; its closures are what the scripts call.
void bindCursorApi(LuaContext ctx) {
  final s = ctx.session;
  // CursorGetPointOnAgent(agent): the world point where the ray from the
  // agent's scene camera through the cursor, 10000 units long, enters the
  // agent's Selectable box; (0, 0, 0) without an agent, camera or
  // selectable box, or when the ray misses it. [formats/s2/bindings.md
  // "The cursor on an agent"]
  ctx.api.bind('CursorGetPointOnAgent', tracedIn: GameExe.minecraft2, (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final p = a == null ? null : _pointOnAgent(s, a);
    L.push(pushVec(ctx.objects, p ?? Vec.zero));
    return 1;
  });
}

Vec? _pointOnAgent(GameSession s, GameAgent a) {
  final cam = a.scene.camera;
  final box = selectableBox(s, a);
  if (cam == null || box == null) return null;
  if (s.propsOf(a).get(_gameSelectable)?.value != true) return null;
  final w = s.display.renderWidth, h = s.display.renderHeight;
  // The cursor in whole pixels of the render area, as the exe reads it.
  final px = (s.controls.cursor.x * w).truncateToDouble();
  final py = (s.controls.cursor.y * h).truncateToDouble();
  final f = screenFocal(s, cam);
  final (cp, cq) = cam.world;
  final d = cq.rotate(Vec(f32((w / 2 - px) / f), f32((h / 2 - py) / f), 1));
  final len = Vec(d.x, d.y, d.z).length;
  double r(double v) => f32(v);
  final end = Vec(
    r(cp.x + r(r(d.x / len) * 10000)),
    r(cp.y + r(r(d.y / len) * 10000)),
    r(cp.z + r(r(d.z / len) * 10000)),
  );
  final (ap, aq) = a.world;
  Vec local(Vec v) =>
      aq.conj.rotate(Vec(r(v.x - ap.x), r(v.y - ap.y), r(v.z - ap.z)));
  final start = local(cp), stop = local(end);
  final (lo, hi) = box;
  final c0 = _outcode(start, lo, hi), c1 = _outcode(stop, lo, hi);
  Vec? hit;
  // Either end inside keeps the ray's start (both branches store it).
  if (c0 == 0 || c1 == 0) {
    hit = start;
  } else if (c0 & c1 == 0) {
    hit = _clip(start, stop, c0 ^ c1, lo, hi);
  }
  if (hit == null) return null;
  final wv = aq.rotate(hit);
  return Vec(r(ap.x + wv.x), r(ap.y + wv.y), r(ap.z + wv.z));
}

/// The box outcode: x below 4, above 8; y below 2, above 1; z below 0x10,
/// above 0x20.
int _outcode(Vec p, Vec lo, Vec hi) {
  var c = p.x < lo.x ? 4 : (p.x > hi.x ? 8 : 0);
  c |= p.y < lo.y ? 2 : (p.y > hi.y ? 1 : 0);
  c |= p.z < lo.z ? 0x10 : (p.z > hi.z ? 0x20 : 0);
  return c;
}

/// The segment's crossing of the box faces [mask] names with the least
/// parameter below 2 whose other two coordinates lie on the face; null
/// when none does (the same section).
Vec? _clip(Vec a, Vec b, int mask, Vec lo, Vec hi) {
  double r(double v) => f32(v);
  final d = [r(b.x - a.x), r(b.y - a.y), r(b.z - a.z)];
  final o = [a.x, a.y, a.z], mn = [lo.x, lo.y, lo.z], mx = [hi.x, hi.y, hi.z];
  var best = 2.0;
  Vec? out;
  // Per axis: its bits (below, above), in the exe's order x, y, z.
  for (final (axis, below, above) in const [
    (0, 4, 8),
    (1, 2, 1),
    (2, 16, 32),
  ]) {
    if (mask & (below | above) == 0) continue;
    final inv = r(1 / d[axis]);
    for (final (bit, plane) in [(below, mn[axis]), (above, mx[axis])]) {
      if (mask & bit == 0) continue;
      final t = r(r(plane - o[axis]) * inv);
      final p = [0.0, 0.0, 0.0];
      var inside = true;
      for (var i = 0; i < 3; i++) {
        if (i == axis) continue;
        p[i] = r(r(t * d[i]) + o[i]);
        if (p[i] < mn[i] || p[i] > mx[i]) inside = false;
      }
      if (!inside || t >= best) continue;
      best = t;
      p[axis] = r(r(t * d[axis]) + o[axis]);
      out = Vec(p[0], p[1], p[2]);
    }
  }
  return out;
}
