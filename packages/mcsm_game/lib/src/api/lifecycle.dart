// Agent creation, destruction and liveness.
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show LocationInfo;
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'properties.dart';

// alloc-setup: binds once; its closures are what the scripts call.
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

  // AgentCreate: optionals by position (3..7 arguments), pos and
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
    // AgentModules_Setup gives props inheriting module_light a Light
    // (ReticleSelection.lua's light_ui_dots from ui_dotLight.prop): the look
    // takes `light` agents into its light list, as the slicer kinds them.
    final lightProps = s.runtime.props.resource('module_light.prop');
    final isLight =
        !isCamera && lightProps != null && prop.isOrInherits(lightProps);
    final lower = name.toLowerCase();
    final info = scene.agentData.where((d) => d.nameLower == lower).firstOrNull;
    final live = scene.agents
        .where((a) => a.alive && a.nameLower == lower)
        .firstOrNull;
    if (live != null) {
      L.push(ctx.agentTable(live));
      return 1;
    }
    final data =
        info ??
        s.slice.addRuntimeAgent(name, {
          // AgentModules_Setup gives props inheriting module_camera a Camera.
          'kind': isCamera
              ? 'camera'
              : isLight
              ? 'light'
              : 'other',
          // The prop's skeleton poses its skinned meshes: the in-world QTE
          // arrows (ui_quicktimeEvent_arrowCurved.prop, QuickTimeEvent_UI
          // .lua's QTE_UI_Init) are bent by clips on it and drew nothing
          // without one.
          'skeleton': switch (prop.get(symbolOfLua('Skeleton File'))?.value) {
            {'file': final String f} => f,
            final String f when f.isNotEmpty => f,
            _ => null,
          },
          // Its creating scene keys its property sets (`<agent>:<scene>`);
          // a single-scene slice's main scene leaves agents untagged.
          'scene':
              s.slice.isEpisode ||
                  scene.name.toLowerCase() != s.slice.sceneName?.toLowerCase()
              ? scene.name
              : null,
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
      final sceneProps = s.runtime.agentSceneSet(name, entry: data);
      sceneProps
        ..setLocal(symbolOfLua('Scene: Transient'), 'bool', transient)
        ..setLocal(symbolOfLua('Scene: Start Visibility'), 'bool', !hidden);
    }
    if (!scene.active && !s.scenes.isRemoving(scene)) {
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

  // AgentDuplicate(newName, src [, b3 children, b4 keep parent, b5 scene
  // keys, b6 all class props, b7 template [, scene [, renamer]]])
  // (see formats/telltale/engine-api/agents.md, "AgentDuplicate").
  b('AgentDuplicate', (L) {
    final n = L.getTop();
    final name = L.toStr(1) ?? '';
    final src = ctx.toAgent(L.arg(2));
    bool flag(int i) => n >= i && truthy(L.arg(i));
    final (b3, b4, b5, b6) = (flag(3), flag(4), flag(5), flag(6));
    final scene = (n >= 8 ? ctx.toScene(L.arg(8)) : null) ?? src?.scene;
    final renamer = n >= 9 ? L.arg(9) : null;
    if (src == null || scene == null || !scene.active) {
      L.setTop(0);
      s.log(
        'ScriptError: AgentDuplicate($name): '
        '${src == null
            ? 'no source'
            : scene == null
            ? 'no scene'
            : 'scene ${scene.name} inactive'}',
      );
      L.push(null);
      return 1;
    }
    // b4 keeps src's parent (same scene only): its local transform.
    final keepParent = b4 && identical(scene, src.scene) ? src.parent : null;
    final copy = _duplicate(
      ctx,
      src,
      name: name,
      baseName: name,
      scene: scene,
      parent: keepParent,
      parentNode: keepParent == null ? 0 : src.parentNode,
      children: b3,
      sceneKeys: b5,
      allProps: b6,
      renamer: renamer,
    );
    L.setTop(0);
    if (copy == null) s.log('ScriptError: AgentDuplicate($name) failed');
    L.push(copy == null ? null : ctx.agentTable(copy));
    return 1;
  });
}

final _nodeScratch = Float64List(7);

/// One agent of Scene::DuplicateAgent, then its root-attached children,
/// newest first, under the copy's root.
GameAgent? _duplicate(
  LuaContext ctx,
  GameAgent src, {
  required String name,
  required String baseName,
  required GameScene scene,
  required GameAgent? parent,
  required int parentNode,
  required bool children,
  required bool sceneKeys,
  required bool allProps,
  required Object? renamer,
}) {
  final s = ctx.session;
  bool live(String n) => s.scenes.findAgent(n)?.alive ?? false;
  // The name: as given; else the renamer's (not made unique); else
  // "<base>_<src>", then numbered.
  var newName = name;
  if (newName.isEmpty && renamer != null) {
    final r = s.lua.sm.pcallMain(renamer, [src.name]);
    final v = r.isEmpty ? null : r.first;
    newName = v is String ? v : s.lua.sm.tolstring(v);
  } else if (newName.isEmpty) {
    final base = '${baseName}_${src.name}';
    newName = base;
    for (var i = 1; live(newName); i++) {
      newName = '$base$i';
    }
  }
  if (newName.isEmpty || live(newName)) {
    s.log('ScriptError: AgentDuplicate: the name "$newName" is taken');
    return null;
  }
  // The class props: src's scene-prop parents minus flag 0x10000, by
  // unsigned Symbol; the first, else all with b6.
  s.propsOf(src);
  final sceneSet = s.runtime.agentSceneSet(src.name, entry: src.data);
  int unsigned(int x) => x ^ (1 << 63);
  final classes =
      [
        for (final p in sceneSet.parents)
          if (p.flags & 0x10000 == 0) p,
      ]..sort(
        (a, b) => unsigned(
          symbolOfLua(a.name),
        ).compareTo(unsigned(symbolOfLua(b.name))),
      );
  if (classes.isEmpty) {
    s.log('ScriptError: AgentDuplicate(${src.name}): no class props');
    return null;
  }
  final primary = classes.first;
  final parents = [
    ...(primary.flags & 0x2 != 0
        ? [for (final p in primary.parents) p.name]
        : [primary.name]),
    if (allProps)
      for (final p in classes.skip(1)) p.name,
  ];
  // The transform: src's local under a kept parent, else its world; with
  // the scene keys, the scene file's placement.
  var (pos, quat) = parent != null ? (src.localPos, src.localQuat) : src.world;
  final keys = <String, Object?>{};
  var startVisible = true;
  if (sceneKeys) {
    for (final k in sceneSet.ownKeys) {
      final v = sceneSet.own(k)!;
      // The scripts change containers in place, thus the copy has its own.
      keys[hex64(k)] = {'type': v.type, 'value': copyPropValue(v.value)};
    }
    List<double>? nums(Object? v) =>
        v is List ? [for (final x in v) (x as num).toDouble()] : null;
    if (nums(src.data.json['translation']) case [final x, final y, final z]) {
      pos = Vec(x, y, z);
    }
    if (nums(src.data.json['rotation']) case [
      final x,
      final y,
      final z,
      final w,
    ]) {
      quat = Quat(x, y, z, w);
    }
    final sv = sceneSet.own(symbolOfLua('Scene: Start Visibility'))?.value;
    startVisible = sv is bool ? sv : src.data.json['startVisible'] != false;
  }
  keys[hex64(symbolOfLua('Scene: Transient'))] = {
    'type': 'bool',
    'value': true,
  };
  keys[hex64(symbolOfLua('Scene: Start Visibility'))] = {
    'type': 'bool',
    'value': startVisible,
  };
  // The Location Info is read back and its attachment rewritten — with a
  // parent node, its owner (the new parent) and the node's Symbol (a root's:
  // the agent name's, [INF]); without,
  // unattached — the transform kept. A copied child of S1's menu clones
  // hangs under the copy, not under the template's parent.
  final location = <String, Object?>{
    r'$type': 'LocationInfo',
    'mAttachmentAgent': parent?.name ?? '',
    'mAttachmentNode': {
      r'$sym': hex64(
        parent == null
            ? 0
            : parentNode != 0
            ? parentNode
            : symbolOfLua(parent.name),
      ),
    },
    'mInitialLocalTransform': {
      r'$type': 'Transform',
      'mRot': [quat.x, quat.y, quat.z, quat.w],
      'mTrans': [pos.x, pos.y, pos.z],
    },
  };
  keys[hex64(symbolOfLua('Scene: Location Info'))] = {
    'type': 'LocationInfo',
    'value': location,
  };
  final data = s.slice.addRuntimeAgent(newName, {
    for (final MapEntry(:key, :value) in src.data.json.entries)
      if (!const {
        'name',
        'scene',
        'translation',
        'rotation',
        'attachAgent',
        'attachNode',
        'startVisible',
        'transient',
        'keys',
        'localKeys',
        'parents',
        'props',
      }.contains(key))
        key: value,
    'scene':
        s.slice.isEpisode ||
            scene.name.toLowerCase() != s.slice.sceneName?.toLowerCase()
        ? scene.name
        : null,
    'attachAgent': parent?.name,
    'translation': [pos.x, pos.y, pos.z],
    'rotation': [quat.x, quat.y, quat.z, quat.w],
    'startVisible': startVisible,
    'transient': true,
    'localKeys': keys,
    'parents': parents,
  });
  scene.agentData.add(data);
  final a = s.scenes.createAgent(scene, data);
  s.scenes.setUp([a]);
  if (parent != null && parentNode != 0) a.attachTo(parent, node: parentNode);
  // The copy's node is at its Location Info from its creation, as the key's
  // callback places it in the exe. Recorded now, the world's next scan sees
  // no change and keeps a place that Lua sets before that scan, such as the
  // handle that Slider:Update moves to its value right after Clone
  // [LOCAL S1 UI_ListSlider.lua, S2 UI_Slider.lua].
  if (LocationInfo.parse(location) case final li?) {
    s.runtime.world.noteLocation(newName, li);
  }
  if (children) {
    for (final c in [...src.children]) {
      // A child on a node its parent does not have hangs at the parent's
      // root (S1's tooltip label names `ui_listButton_reference`'s node on
      // `ui_tooltipDisplay_reference`), and comes along with the root's.
      // [INF the exe's Menu_AV shows its tooltip, which needs the label]
      if (!c.alive ||
          identical(c, src) ||
          (c.parentNode != 0 &&
              (src.scene.nodeInto?.call(src, c.parentNode, _nodeScratch) ??
                  false))) {
        continue;
      }
      _duplicate(
        ctx,
        c,
        name: '',
        baseName: baseName,
        scene: scene,
        parent: a,
        parentNode: 0,
        children: true,
        sceneKeys: sceneKeys,
        allProps: allProps,
        renamer: renamer,
      );
    }
  }
  return a;
}
