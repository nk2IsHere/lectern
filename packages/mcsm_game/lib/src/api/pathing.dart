// Walk boxes and pathing (REPORT-api-rest D6, REPORT-freewalk Q1/Q2).

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_math/libm.dart' as libm;

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import '../walk/path_mover.dart';
import '../walk/walk_boxes.dart';
import 'chores.dart' show waitOnController;
import 'math.dart' show luaToVec;
import 'selectable.dart' show selectableBox;

/// A walk-box name as `LuaToHandle<WalkBoxes>` takes a string: `.wbox` set
/// when it has no extension (engine-api.md, `LuaToHandle<T>`).
String wboxFileOf(String name) =>
    name.split('/').last.contains('.') ? name : '$name.wbox';

void bindPathingApi(LuaContext ctx) {
  final s = ctx.session;
  final o = ctx.objects;
  final b = ctx.api.bind;

  /// A walk-box argument (`LuaToHandle<WalkBoxes>`): a handle table, or a
  /// name with `.wbox` set when it has no extension — Ep104's maze dialog
  /// names `WalkBoxesDisableTri("adv_farlandsMazeTop", 69)`.
  WalkBoxes? boxesArg(Object? v) {
    final name = o.handleOf(v)?.file ?? (v is String ? wboxFileOf(v) : null);
    return name == null ? null : s.walkBoxesNamed(name);
  }

  int pushVec(LuaThread L, Vec v) {
    L.push(o.vectors.push(v.x, v.y, v.z));
    return 1;
  }

  // WalkBoxesPosOnWalkBoxes(pos, radius [, wbox [, height = −1]])
  // (0x72e9d0): always a Vector3; with two arguments the bottom scene's
  // boxes; arg 3 counts even when nil; no boxes → (0,0,0).
  b('WalkBoxesPosOnWalkBoxes', (L) {
    final n = L.getTop();
    final pos = luaToVec(o, L.arg(1)) ?? Vec.zero;
    final r = L.toNumber(2) ?? 0;
    final wb = n >= 3
        ? boxesArg(L.arg(3))
        : s.scenes.bottomScene == null
        ? null
        : s.sceneWalkBoxes(s.scenes.bottomScene!);
    final height = n >= 4 ? (L.toNumber(4) ?? -1) : -1.0;
    L.setTop(0);
    return pushVec(L, wb?.position(pos, r, height: height) ?? Vec.zero);
  });
  // WalkBoxesValidatePosition(wb, pos) (0x72ee40).
  b('WalkBoxesValidatePosition', (L) {
    final wb = boxesArg(L.arg(1));
    final pos = luaToVec(o, L.arg(2)) ?? Vec.zero;
    L.setTop(0);
    L.push(wb != null && wb.validate(pos));
    return 1;
  });
  // WalkBoxesDisableTri(wb, i [, disable = true]) (0x72ecc0), 0-based.
  b('WalkBoxesDisableTri', (L) {
    final n = L.getTop();
    final wb = boxesArg(L.arg(1));
    final i = (L.toNumber(2) ?? -1).truncate();
    final on = n < 3 || (L.arg(3) != null && L.arg(3) != false);
    L.setTop(0);
    wb?.disableTri(i, on);
    return 0;
  });
  // WalkBoxesDisableAreaAroundAgent(wb, agent [, pad]) (0x72f130): the
  // tris under the agent's Selectable box, grown on every side by pad (a
  // number for all axes, or a vector per axis), in the agent's world frame
  // (rotation and position), are script-disabled (0x6c12e0, flag 0). No
  // Selectable, no agent or no boxes: nothing.
  // WalkBoxesEnableAreaAroundAgent(wb, agent) (0x72f530): the same sweep
  // over the unpadded box, enabling (flag 1).
  void area(LuaThread L, {required bool disable}) {
    final n = L.getTop();
    final wb = boxesArg(L.arg(1));
    final a = ctx.toAgent(L.arg(2));
    var pad = Vec.zero;
    if (disable && n > 2) {
      final p3 = L.arg(3);
      if (p3 is num) {
        final p = p3.toDouble();
        pad = Vec(p, p, p);
      } else {
        pad = luaToVec(o, p3) ?? Vec.zero;
      }
    }
    L.setTop(0);
    if (wb == null || a == null) return;
    final box = selectableBox(s, a);
    if (box == null) return;
    final (lo, hi) = box;
    final (t, q) = a.world;
    wb.setArea(lo - pad, hi + pad, q, t, disable: disable);
  }

  b('WalkBoxesDisableAreaAroundAgent', (L) {
    area(L, disable: true);
    return 0;
  });
  b('WalkBoxesEnableAreaAroundAgent', (L) {
    area(L, disable: false);
    return 0;
  });
  b('WalkBoxesEnableAll', (L) {
    final wb = boxesArg(L.arg(1));
    L.setTop(0);
    wb?.enableAll();
    return 0;
  });
  // PathAgentGetWalkBoxes(a) (0x727fe0): the handle, or nil.
  b('PathAgentGetWalkBoxes', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final name = a == null ? null : s.walkBoxesNameOf(a);
    L.push(
      name == null ? null : o.handleTable(o.handleRef(symbolOfLua(name), name)),
    );
    return 1;
  });
  // SceneSetWalkBoxes(scene, wbox) (0x73cb70): writes the scene agent's
  // "Walk Boxes" (its key callback sets the scene's boxes).
  b('SceneSetWalkBoxes', (L) {
    final scene = L.arg(1) is String
        ? s.scenes.scene(L.arg(1) as String)
        : ctx.toScene(L.arg(1));
    final bare = L.toStr(2);
    final name =
        o.handleOf(L.arg(2))?.file ?? (bare == null ? null : wboxFileOf(bare));
    L.setTop(0);
    if (scene == null || name == null) return 0;
    s.agentProps(scene.name).setLocal(
      symbolOfLua('Walk Boxes'),
      'Handle<WalkBoxes>',
      {r'$handle': hex64(symbolOfLua(name)), 'file': name},
    );
    return 0;
  });

  PathMover? mover(LuaThread L) {
    final a = ctx.toAgent(L.arg(1));
    return a == null ? null : s.pathMover(a);
  }

  // PathAgentTo(a, pos) (0x7257f0): the path controller's table, or nil.
  b('PathAgentTo', (L) {
    final m = mover(L);
    final pos = luaToVec(o, L.arg(2)) ?? Vec.zero;
    L.setTop(0);
    final c = m?.pathTo(pos);
    L.push(c == null ? null : ctx.controllerTable(c));
    return 1;
  });
  // PathAgentToAndWait (0x725970): waits on the controller's end (arrival,
  // Stop or a new PathTo kill it).
  b('PathAgentToAndWait', (L) {
    final m = mover(L);
    final pos = luaToVec(o, L.arg(2)) ?? Vec.zero;
    L.setTop(0);
    final c = m?.pathTo(pos);
    return c == null ? 0 : waitOnController(ctx, L, c);
  });
  b('PathAgentIsPathing', (L) {
    final m = mover(L);
    L.setTop(0);
    L.push(m?.isPathing ?? false);
    return 1;
  });
  b('PathAgentStop', (L) {
    final m = mover(L);
    L.setTop(0);
    m?.stop();
    return 0;
  });
  // PathAgentSetSpeedScale (0x7276c0): ignored when 0.
  b('PathAgentSetSpeedScale', (L) {
    final m = mover(L);
    final v = L.toNumber(2) ?? 0;
    L.setTop(0);
    if (m != null && v != 0) m.scale = f32(v);
    return 0;
  });
  b('PathAgentGetSpeedScale', (L) {
    final m = mover(L);
    L.setTop(0);
    L.push(m?.scale ?? 0.0);
    return 1;
  });
  // PathAgentSetMaxPathLength (0x727f00): the prop, read at the next PathTo.
  b('PathAgentSetMaxPathLength', (L) {
    final a = ctx.toAgent(L.arg(1));
    final v = L.toNumber(2) ?? 0;
    L.setTop(0);
    if (a != null) {
      s.propsOf(a).set(symbolOfLua('Max Path Length'), f32(v));
    }
    return 0;
  });
  // PathAgentFacePos (0x725c60): instantly, in the agent's horizontal plane.
  b('PathAgentFacePos', (L) {
    final a = ctx.toAgent(L.arg(1));
    final pos = luaToVec(o, L.arg(2)) ?? Vec.zero;
    L.setTop(0);
    if (a == null) return 0;
    final (p, q) = a.world;
    final l = q.conj.rotate(pos - p);
    if (l.x == 0 && l.z == 0) return 0;
    setWorld(a, p, q * yawQuat(libm.atan2(l.x, l.z)));
    return 0;
  });
  // PathAgentGetUsePosition(a, target) (0x727790).
  b('PathAgentGetUsePosition', (L) {
    final a = ctx.toAgent(L.arg(1)), t = ctx.toAgent(L.arg(2));
    L.setTop(0);
    if (a == null || t == null) return pushVec(L, Vec.zero);
    double radius(GameAgent x) =>
        switch (s.propsOf(x).get(symbolOfLua('Walk Radius'))?.value) {
          final num r => r.toDouble(),
          _ => 0,
        };
    final dir = switch (s.propsOf(t).get(symbolOfLua('Use Direction'))?.value) {
      [final num x, final num y, final num z, ...] => Vec(
        x.toDouble(),
        y.toDouble(),
        z.toDouble(),
      ),
      _ => const Vec(0, 0, 1),
    };
    final (tp, tq) = t.world;
    final w = tq.rotate(dir);
    final n = w.length == 0 ? w : w.scale(1 / w.length);
    return pushVec(L, tp + n.scale(f32(radius(a) + radius(t))));
  });
  // PathAgentDoesPathReachDestination (0x728160) and the path queries.
  b('PathAgentDoesPathReachDestination', (L) {
    final m = mover(L);
    L.setTop(0);
    final p = m?.path;
    L.push(p != null && (p.end - p.segments.last.$2).length < 0.01);
    return 1;
  });
  b('PathAgentGetPathDistanceRemaining', (L) {
    final m = mover(L);
    L.setTop(0);
    final p = m?.path;
    L.push(p == null ? 0.0 : f32(p.length - m!.dist));
    return 1;
  });
  b('PathAgentSamplePath', (L) {
    final m = mover(L);
    final d = L.toNumber(2) ?? 0;
    L.setTop(0);
    return pushVec(L, m?.path?.sample(d) ?? Vec.zero);
  });
  b('PathAgentIsBlocked', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final p = a == null ? null : s.pathMovers[a]?.path;
    final wb = a == null ? null : s.walkBoxesOf(a);
    L.push(p != null && wb != null && p.tris.any(wb.triBlocked));
    return 1;
  });

  // --- The WalkAnimator's bindings (REPORT-freewalk Q4) -------------------
  b('AgentGetForwardAnimVelocity', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    L.push(a == null ? 0.0 : (s.walkAnimators[a]?.forwardAnimVelocity ?? 0.0));
    return 1;
  });
  b('AgentGetWalkAnimatorForwardController', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final c = a == null ? null : s.walkAnimators[a]?.forward;
    L.push(c == null ? null : ctx.controllerTable(c));
    return 1;
  });
  b('AgentGetWalkAnimatorIdleController', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final c = a?.baseLayers['Walk Animation - Idle']?.controller;
    L.push(c == null ? null : ctx.controllerTable(c));
    return 1;
  });
  b('AgentSetWalkAnimatorPrevPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    final v = luaToVec(o, L.arg(2)) ?? Vec.zero;
    L.setTop(0);
    final wa = a == null ? null : s.walkAnimators[a];
    if (wa != null) wa.prevPos = v;
    return 0;
  });
}
