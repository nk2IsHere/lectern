// Agent and camera bindings.

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'math.dart';

final _visible = symbolOfLua('Runtime: Visible');
final _location = symbolOfLua('Scene: Location Info');
final _selectable = symbolOfLua('Game Selectable');

/// The agent bindings: existence, position, properties, visibility,
/// restore, selection; the scene camera layer.
// alloc-setup: binds once; its closures are what the scripts call.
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
    // Read typed (the position view boxes each read).
    final t = a.localTransform;
    L.push(ctx.objects.vectors.push(t[0], t[1], t[2]));
    return 1;
  });
  b('AgentSetPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    if (a != null) {
      final v = luaToVec(ctx.objects, L.arg(2)) ?? Vec.zero;
      a.localPos = v;
    }
    return 0;
  });
  b('AgentGetProperties', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.push(a == null ? null : ctx.objects.handleTable(ctx.agentPropsRef(a)));
    return 1;
  });
  b('AgentGetRuntimeProperties', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.push(
      a == null ? null : ctx.objects.handleTable(ctx.runtimePropsRef(a.name)),
    );
    return 1;
  });
  // The agent chain (see formats/telltale/engine-api/properties.md, "The
  // agent chain"): S = the scene file's AgentInfo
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
      ctx.objects.properties?.set(ctx.agentPropsRef(a), L.arg(2), L.arg(3));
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
    L.push(a != null && target != null && s.propsOf(a).isOrInherits(target));
    return 1;
  });
  b('AgentSetSelectable', (L) {
    final a = ctx.toAgent(L.arg(1));
    if (a != null) {
      ctx.objects.properties?.set(
        ctx.agentPropsRef(a),
        ctx.objects.symbols.push(_selectable),
        L.arg(2),
      );
    }
    return 0;
  });

  void hide(GameAgent a, bool h, bool recursive) {
    if (a.hidden != h) {
      // Agent::SetVisible at once, with its WalkAnimator's base
      // layers (GameSession.setVisible), then "Runtime: Visible" into R.
      s.setVisible(a, !h);
      s.runtime
          .agentRuntimeSet(a.name, entry: a.data)
          .setLocal(_visible, 'bool', !h);
    }
    // The third argument walks the agent's live node children, so an
    // agent attached at run time (Crafting.lua's highlight outline under
    // its preview mesh) hides with it, and one detached does not.
    // (formats/telltale/engine-api/properties.md "The agent chain")
    // [ORACLE2 Cave Wonders crafting]
    if (recursive) {
      for (final c in [...a.children]) {
        if (c.alive) hide(c, h, true);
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

  Map<String, Object?> createdLocation(GameAgent a) => {
    r'$type': 'LocationInfo',
    'mAttachmentAgent': '',
    'mAttachmentNode': {r'$sym': '0000000000000000'},
    'mInitialLocalTransform': {
      r'$type': 'Transform',
      'mRot': a.data.json['rotation'] ?? const [0.0, 0.0, 0.0, 1.0],
      'mTrans': a.data.json['translation'] ?? const [0.0, 0.0, 0.0],
    },
  };

  /// `Scene::RestoreAgent`: mask bit 1 the scene's Location Info and
  /// transform, bit 2 its start visibility (see formats/telltale/engine-api/
  /// combat.md, "Struggles, QTEs and the end of a slice").
  /// An agent Lua made has the Location Info its creation gave it (its
  /// entry's transform, no attachment) unless Lua captured another
  /// (SceneCaptureAgentInfo), so a restore drops what Lua attached it to
  /// since, as Minecraft2.exe's does: BeaconTownTwisted.lua's scene init
  /// restores every agent, the light composer's look dummies too.
  void restore(GameAgent a, int mask) {
    final rt = s.runtime.agentRuntimeSet(a.name, entry: a.data);
    if (mask & 1 != 0) {
      final fromSlice = s.slice.agentValue(a.name, 'Scene: Location Info');
      final captured = fromSlice == null && s.slice.isRuntimeAgent(a.name)
          ? s.runtime.agentSceneSet(a.name, entry: a.data).get(_location)?.value
          : null;
      final info =
          fromSlice ??
          captured ??
          (s.slice.isRuntimeAgent(a.name) ? createdLocation(a) : null);
      if (info != null) rt.setLocal(_location, 'LocationInfo', info);
      a.restoreLocal();
      // A Lua-made agent goes back to the transform SceneCaptureAgentInfo
      // captured: QTE_UI_Init runs once per QTE agent, so its second run
      // captures the in-world arrows' turns (Right (0, 90, 0)) and each
      // show's AgentRestore keeps them, where they went back to their
      // creation's identity and the right arrow drew edge-on (Ep203 #54);
      // an agent captured before its AgentSetRot goes back to the captured
      // rotation [ORACLE2 ep203 Prison Maze - Return, AgentRestore from Lua].
      if (captured case {
        'mInitialLocalTransform': {
          'mRot': [final num x, final num y, final num z, final num w],
          'mTrans': [final num px, final num py, final num pz],
        },
      }) {
        final qx = x.toDouble(), qy = y.toDouble();
        final qz = z.toDouble(), qw = w.toDouble();
        // alloc: the captured rotation, once per Lua AgentRestore
        a.localQuat = Quat(qx, qy, qz, qw);
        // alloc: the captured place, once per Lua AgentRestore
        a.localPos = Vec(px.toDouble(), py.toDouble(), pz.toDouble());
      }
      s.runtime.props.flushTree(rt, s.keyCallbackRunner);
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
  // `Scene::RestoreAllAgents(0x0fffffff)`: every agent of the scene, as
  // AgentRestore with no mask.
  b('SceneRestoreAllAgents', (L) {
    final sc = ctx.toScene(L.arg(1));
    L.setTop(0);
    if (sc == null) return 0;
    for (final a in [...sc.agents]) {
      if (a.alive) restore(a, 0x0fffffff);
    }
    return 0;
  });

  // --- The scene camera layer (see formats/telltale/engine-api/scenes.md,
  // "Cameras") ---------------------------------------------------------------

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
    // The binding raises the render-skip counter to 1 (see formats/telltale/
    // engine-api/scenes.md, "Cameras").
    s.render.hold(1);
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
