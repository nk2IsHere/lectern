// Agent creation, destruction and liveness (REPORT-api-rest A).
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../math3d.dart';
import '../session.dart';

void bindLifecycleApi(LuaContext ctx) {
  final s = ctx.session;
  final o = ctx.objects;
  final b = ctx.api.bind;
  bool truthy(Object? v) => v != null && v != false;

  b('IsScriptObject', (L) {
    final v = L.arg(1);
    L.setTop(0);
    L.push(v is LuaTable && v.get('__ScriptObject') is LuaUserdata);
    return 1;
  });
  b('AgentIsValid', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    L.push(a == null ? null : true);
    return 1;
  });
  b('AgentGetScene', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    L.push(a == null ? null : ctx.sceneTable(a.scene));
    return 1;
  });
  b('SceneGetAgentNames', (L) {
    final v = L.arg(1);
    final scene = v is String ? s.scenes.scene(v) : ctx.toScene(v);
    L.setTop(0);
    if (scene == null) return 0;
    final names = {for (final d in scene.agentData) d.name}.toList()..sort();
    final t = LuaTable();
    for (var i = 0; i < names.length; i++) {
      t.setInt(i + 1, luaString(names[i]));
    }
    L.push(t);
    return 1;
  });
  b('AgentAddOnDestroyCallback', (L) {
    final a = ctx.toAgent(L.arg(1));
    final fn = L.arg(2);
    L.setTop(0);
    if (fn is! LuaFunction) {
      s.log('ScriptError: AgentAddOnDestroyCallback needs a function');
    } else {
      a?.destroyCallbacks.add(fn);
    }
    return 0;
  });
  b('AgentDestroy', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    if (a != null) s.scenes.queueDestroy(a);
    return 0;
  });

  // AgentCreate (0x77b740): optionals by position (3..7 arguments), pos and
  // rot only from Vector3 userdata (rot in degrees), the bottom scene by
  // default, transient by default; setup runs before it returns.
  b('AgentCreate', (L) {
    final n = L.getTop();
    final name = L.toStr(1) ?? '';
    final prop = ctx.toPropSet(L.arg(2));
    final opt = n >= 3 && n <= 7;
    final pv = opt ? o.vectors.of(L.arg(3)) : null;
    final rv = opt && n >= 4 ? o.vectors.of(L.arg(4)) : null;
    final explicitScene = opt && n >= 5 ? ctx.toScene(L.arg(5)) : null;
    final hidden = opt && n >= 6 && truthy(L.arg(6));
    final transient = opt && n >= 7 ? truthy(L.arg(7)) : true;
    L.setTop(0);
    final scene = explicitScene ?? s.scenes.bottomScene;
    if (scene == null || prop == null || name.isEmpty) {
      s.log('ScriptError: AgentCreate($name) failed');
      L.push(null);
      return 1;
    }
    final pos = pv == null ? Vec.zero : Vec(pv[0], pv[1], pv[2]);
    final rot = rv == null
        ? Quat.identity
        : Quat.fromEuler(
            f32(rv[0] * degToRad),
            f32(rv[1] * degToRad),
            f32(rv[2] * degToRad),
          );
    final camProps = s.runtime.props.resource('module_camera.prop');
    final isCamera = camProps != null && prop.isOrInherits(camProps);
    final lower = name.toLowerCase();
    final info = scene.agentData
        .where((d) => d.name.toLowerCase() == lower)
        .firstOrNull;
    final live = scene.agents
        .where((a) => a.alive && a.name.toLowerCase() == lower)
        .firstOrNull;
    if (live != null) {
      L.push(ctx.agentTable(live));
      return 1;
    }
    final data =
        info ??
        s.slice.addRuntimeAgent(name, {
          // AgentModules_Setup gives props inheriting module_camera a Camera.
          'kind': isCamera ? 'camera' : 'other',
          'skeleton': null,
          'attachAgent': null,
          'translation': [pos.x, pos.y, pos.z],
          'rotation': [rot.x, rot.y, rot.z, rot.w],
          'startVisible': !hidden,
          'transient': transient,
          // The prop as parent, or its own parents when its flags have 0x2.
          'parents': prop.flags & 0x2 != 0
              ? [for (final p in prop.parents) p.name]
              : [prop.name],
        });
    if (info == null) {
      scene.agentData.add(data);
      final sceneProps = s.runtime.agentSceneSet(name);
      sceneProps
        ..setLocal(symbolOfLua('Scene: Transient'), 'bool', transient)
        ..setLocal(symbolOfLua('Scene: Start Visibility'), 'bool', !hidden);
    }
    if (!scene.active) {
      // The exe returns the pending agent; ours appears at activation.
      s.log('ScriptError: AgentCreate($name) in an inactive scene');
      L.push(null);
      return 1;
    }
    final a = s.scenes.createAgent(scene, data);
    s.scenes.setUp([a]);
    L.push(ctx.agentTable(a));
    return 1;
  });
}
