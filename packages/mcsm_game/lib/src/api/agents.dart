// Agent and camera bindings (REPORT-api-engine §A, §B, §D).
import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../lua/objects.dart';
import '../math3d.dart';
import 'math.dart';
import '../scenes.dart';
import '../session.dart';

final _visible = symbolOfLua('Runtime: Visible');
final _location = symbolOfLua('Scene: Location Info');
final _selectable = symbolOfLua('Game Selectable');

/// The agent bindings: existence, position, properties, visibility,
/// restore, selection; the scene camera layer.
void bindAgentApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;
  bool truthy(Object? v) => v != null && v != false;

  b('AgentExists', (L) {
    final v = L.arg(1);
    L.push(v is String || v is double ? ctx.toAgent(v) != null : false);
    return 1;
  });
  b('AgentGetPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    final node = L.toStr(2) ?? '';
    if (a == null) {
      L.push(null);
      return 1;
    }
    if (node.isNotEmpty) {
      final sk = a.data.skeleton == null
          ? null
          : s.slice.skeleton(a.data.skeleton!);
      final i = sk?.indexOf(node);
      final t = i == null ? null : sk!.joints[i].rest.translation;
      L.push(t == null ? null : ctx.objects.vectors.push(t.x, t.y, t.z));
      return 1;
    }
    final p = a.position;
    L.push(ctx.objects.vectors.push(p[0], p[1], p[2]));
    return 1;
  });
  b('AgentSetPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    if (a != null) {
      final v = luaToVec(ctx.objects, L.arg(2)) ?? Vec.zero;
      a.position = [v.x, v.y, v.z];
    }
    return 0;
  });
  b('AgentGetProperties', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.push(
      a == null ? null : ctx.objects.handleTable(ctx.agentPropsRef(a.name)),
    );
    return 1;
  });
  b('AgentGetRuntimeProperties', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.push(
      a == null ? null : ctx.objects.handleTable(ctx.runtimePropsRef(a.name)),
    );
    return 1;
  });
  // The agent chain (REPORT-api-rest A): S = the scene file's AgentInfo
  // props, its direct parents the class props, E = the transient props.
  b('AgentGetSceneProperties', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    L.push(
      a == null
          ? null
          : ctx.propSetTable(s.runtime.agentSceneSet(a.name, entry: a.data)),
    );
    return 1;
  });
  b('AgentSetSceneProperty', (L) {
    final a = ctx.toAgent(L.arg(1));
    if (a != null) {
      ctx.writeProp(
        s.runtime.agentSceneSet(a.name, entry: a.data),
        ctx.objects.symbols.luaToSymbol(L.arg(2)),
        L.arg(3),
      );
    }
    L.setTop(0);
    return 0;
  });
  b('AgentGetClassProperties', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    if (a == null) {
      L.push(null);
      return 1;
    }
    final classes = [
      for (final p in s.runtime.agentSceneSet(a.name, entry: a.data).parents)
        if (p.flags & 0x10000 == 0) p,
    ];
    for (final p in classes) {
      L.push(ctx.propSetTable(p));
    }
    return classes.length;
  });
  b('AgentGetTransientProperties', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    L.push(
      a == null
          ? null
          : ctx.propSetTable(
              s.runtime.agentTransientSet(a.name, entry: a.data),
            ),
    );
    return 1;
  });
  b('AgentGetProperty', (L) {
    final a = ctx.toAgent(L.arg(1));
    final v = a == null
        ? null
        : s.propsOf(a).get(ctx.objects.symbols.luaToSymbol(L.arg(2)));
    L.push(v == null ? null : ctx.objects.pushTyped(v.type, v.value));
    return 1;
  });
  b('AgentSetProperty', (L) {
    final a = ctx.toAgent(L.arg(1));
    if (a != null) {
      ctx.objects.properties?.set(
        ctx.agentPropsRef(a.name),
        L.arg(2),
        L.arg(3),
      );
    }
    return 0;
  });
  b('AgentHasProperty', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.push(
      a != null && s.propsOf(a).has(ctx.objects.symbols.luaToSymbol(L.arg(2))),
    );
    return 1;
  });
  b('AgentIsParentProperty', (L) {
    final a = ctx.toAgent(L.arg(1));
    final name = L.toStr(2);
    final target = name == null
        ? null
        : s.runtime.props.resource(
            name.toLowerCase().endsWith('.prop') ? name : '$name.prop',
          );
    var found = false;
    if (a != null && target != null) {
      final seen = <PropSet>{};
      bool walk(PropSet p) {
        if (identical(p, target)) return true;
        if (!seen.add(p)) return false;
        return p.parents.any(walk);
      }

      found = walk(s.propsOf(a));
    }
    L.push(found);
    return 1;
  });
  b('AgentSetSelectable', (L) {
    final a = ctx.toAgent(L.arg(1));
    if (a != null) {
      ctx.objects.properties?.set(
        ctx.agentPropsRef(a.name),
        ctx.objects.symbols.push(_selectable),
        L.arg(2),
      );
    }
    return 0;
  });

  void hide(GameAgent a, bool h, bool recursive) {
    if (a.hidden != h) {
      a.hidden = h;
      s.visibilityChanged.add(a.name);
      if (a.name.toLowerCase() == a.scene.name.toLowerCase()) {
        a.scene.hidden = h;
      }
      s.runtime
          .agentRuntimeSet(a.name, entry: a.data)
          .setLocal(_visible, 'bool', !h);
    }
    if (recursive) {
      for (final c in s.scenes.attachedTo(a)) {
        hide(c, h, true);
      }
    }
  }

  b('AgentHide', (L) {
    final a = ctx.toAgent(L.arg(1));
    final h = truthy(L.arg(2));
    final recursive = L.getTop() >= 3 && truthy(L.arg(3));
    if (a != null) hide(a, h, recursive);
    return 0;
  });
  b('AgentIsHidden', (L) {
    L.push(ctx.toAgent(L.arg(1))?.hidden);
    return 1;
  });

  /// `Scene::RestoreAgent` (0x49ca00): mask bit 1 the scene's Location Info
  /// and transform, bit 2 its start visibility.
  void restore(GameAgent a, int mask) {
    final rt = s.runtime.agentRuntimeSet(a.name, entry: a.data);
    if (mask & 1 != 0) {
      final info = s.slice.agentValue(a.name, 'Scene: Location Info');
      if (info != null) rt.setLocal(_location, 'LocationInfo', info);
      a
        ..position = GameAgent(a.data, a.scene).position
        ..rotation = GameAgent(a.data, a.scene).rotation;
      s.runtime.props.flushTree(rt, s.runKeyCallback);
    }
    if (mask & 2 != 0) {
      rt.setLocal(_visible, 'bool', a.data.json['startVisible'] != false);
    }
  }

  b('AgentRestore', (L) {
    final a = ctx.toAgent(L.arg(1));
    final n = L.getTop() >= 2 ? (L.toNumber(2) ?? 0).truncate() : null;
    final mask = n == null ? 0x0fffffff : (n <= 1 ? 1 : 2);
    if (a != null) restore(a, mask);
    return 0;
  });
  // `Scene::RestoreAllAgents(0x0fffffff)` (0x73b000 → 0x49ccd0): every agent
  // of the scene, as AgentRestore with no mask (REPORT-sp4f-montage Q3).
  b('SceneRestoreAllAgents', (L) {
    final sc = ctx.toScene(L.arg(1));
    L.setTop(0);
    if (sc == null) return 0;
    for (final a in [...sc.agents]) {
      if (a.alive) restore(a, 0x0fffffff);
    }
    return 0;
  });

  // --- The scene camera layer (0x49b8c0, 0x49b9e0, 0x49be60) -------------

  GameAgent? camera(Object? v) {
    final a = ctx.toAgent(v);
    return a != null && a.isCamera ? a : null;
  }

  b('CameraPush', (L) {
    final cam = camera(L.arg(1));
    if (cam != null) s.pushCamera(cam);
    return 0;
  });
  b('CameraPop', (L) {
    final cam = camera(L.arg(1));
    if (cam != null) s.popCamera(cam);
    return 0;
  });
  b('CameraActivate', (L) {
    final cam = camera(L.arg(1));
    if (cam == null) return 0;
    // The binding raises the render-skip counter to 1 (0x7724bb).
    if (s.renderDelay < 1) s.renderDelay = 1;
    final layer = cam.scene.cameraLayer;
    if (layer.length == 1 && identical(layer.first, cam)) return 0;
    layer
      ..clear()
      ..add(cam);
    s.cameraChanged(cam.scene);
    return 0;
  });
  b('SceneGetCamera', (L) {
    final cam = ctx.toScene(L.arg(1))?.camera;
    L.push(cam == null ? null : ctx.agentTable(cam));
    return 1;
  });
}
