// Walk boxes and pathing (REPORT-api-rest D6, REPORT-freewalk Q1/Q2).
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../math3d.dart';
import '../session.dart';
import '../walk_boxes.dart';
import 'math.dart' show luaToVec;

void bindPathingApi(LuaContext ctx) {
  final s = ctx.session;
  final o = ctx.objects;
  final b = ctx.api.bind;

  /// A walk-box argument: a handle table or a name.
  WalkBoxes? boxesArg(Object? v) {
    final name = o.handleOf(v)?.file ?? (v is String ? v : null);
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
    final name = o.handleOf(L.arg(2))?.file ?? L.toStr(2);
    L.setTop(0);
    if (scene == null || name == null) return 0;
    s.agentProps(scene.name).setLocal(
      symbolOfLua('Walk Boxes'),
      'Handle<WalkBoxes>',
      {r'$handle': hex64(symbolOfLua(name)), 'file': name},
    );
    return 0;
  });
}
