part of 'session.dart';

extension GameSessionAgents on GameSession {
  /// A base-layer key's callback: the same animation or chore is left
  /// alone; otherwise the old controller is killed and the new one plays at
  /// the key's priority with no fade (the idle with its random scale and
  /// start, drawn before the anim/chore branch: 0x6dd513). An animation
  /// plays on [a] itself, bound to its scene's time scale (AddAnimation
  /// 0x95fae0 binds an unbound root to the agent's scene, 0x95fb2b).
  void _syncBaseLayer(GameAgent a, String key, Object? value) {
    if (!a.alive) return;
    final file = Runtime.baseLayerFile(value);
    final old = a.baseLayers[key];
    if (old != null && file != null && old.file == file) {
      return;
    }
    old?.kill();
    a.baseLayers.remove(key);
    // A hidden agent's WalkAnimator starts no layer (0x6dd3be: the agent's
    // hidden flag skips the play after the old one is killed); showing it
    // fires the callbacks again ([_showBaseLayers]).
    if (a.hidden && walkAnimators.containsKey(a)) return;
    final h = runtime.startBaseLayer(
      a.name,
      key,
      value,
      priority: walkPrioritiesVer2 ? GameSession._ver2Priorities[key] : null,
      // The WalkAnimator's remap (R7, REPORT-base-layer-remap).
      remap: Runtime.walkAnimatorRemap(
        a.name,
        propsOf(a).get(symbolOfLua('Idle Agent Remap'))?.value,
      ),
    );
    if (h == null) return;
    a.baseLayers[key] = h;
    if (file != null && file == Runtime.baseLayerAnim(value)) {
      h.controller.sceneTimeScale ??= GameSession.sceneScaleOf(a.scene);
    }
    if (key == 'Walk Animation - Idle') _randomiseIdle(a, h.controller);
  }

  /// 0x7deb10's WalkAnimator part for each chore agent of [inst] (at the
  /// play and at a resume): an agent with an absoluteNode mixer marks its
  /// WalkAnimator chore-moved (0x6db490).
  void _markChoreMoved(ChoreInst inst) {
    for (final ai in inst.agents) {
      final a = scenes.findAgent(ai.sceneAgent);
      final wa = a == null ? null : walkAnimators[a];
      if (wa == null) continue;
      final moves = ai.agent.resources.any(
        (ri) =>
            ri >= 0 &&
            ri < inst.data.resources.length &&
            inst.data.resources[ri].controls.values.any(
              (c) => c.name == 'absoluteNode',
            ),
      );
      if (moves) wa.choreMoved = true;
    }
  }

  /// `Scene::PushCamera` (0x49b8c0): onto the front of its scene's layer if
  /// it isn't the top, then the change callbacks.
  void pushCamera(GameAgent cam) {
    final layer = cam.scene.cameraLayer;
    if (layer.isEmpty || !identical(layer.first, cam)) {
      layer.insert(0, cam);
      cameraChanged(cam.scene);
    }
  }

  /// `Scene::PopCamera` (0x49b9e0): out of the layer anywhere; the change
  /// callbacks only if it was the scene's camera.
  void popCamera(GameAgent cam) {
    final scene = cam.scene;
    final wasCurrent = identical(scene.camera, cam);
    scene.cameraLayer.removeWhere((c) => identical(c, cam));
    if (wasCurrent) cameraChanged(scene);
  }

  /// The camera's "Camera Push" key (0x5f8300, the name INFERRED,
  /// REPORT-api-engine): a change to true pushes it, to false pops it.
  void _cameraPush(GameAgent cam) {
    if (!cam.alive) return;
    final on = propsOf(cam).get(GameSession._cameraPushKey)?.value == true;
    if ((_cameraPushed[cam] ?? false) == on) return;
    _cameraPushed[cam] = on;
    on ? pushCamera(cam) : popCamera(cam);
  }

  /// The idle's start (0x6dd513): with "Idle Force Start" < 0 and a real
  /// "Idle Scale Range", a random time scale in it and a random start;
  /// otherwise scale 1 from max(force start, 0).
  void _randomiseIdle(GameAgent a, Controller c) {
    final p = propsOf(a);
    final force = switch (p.get(symbolOfLua('Idle Force Start'))?.value) {
      final num v => v.toDouble(),
      _ => -1.0,
    };
    final (lo, hi) = switch (p.get(symbolOfLua('Idle Scale Range'))?.value) {
      {'min': final num a, 'max': final num b} => (a.toDouble(), b.toDouble()),
      _ => (1.0, 1.0),
    };
    if (force < 0 && lo != hi) {
      final u = rng.next() / 4294967296.0, v = rng.next() / 4294967296.0;
      c.timeScale = f32(lo + (hi - lo) * u);
      c.time = f32(v * c.length);
    } else {
      c.time = f32(math.max(force, 0));
    }
  }

  /// `Agent::SetVisible` (0x4edb90): the hidden flag (and, for a scene
  /// agent, its scene's).
  void setVisible(GameAgent a, bool visible) {
    final changed = a.hidden == visible;
    if (changed) visibilityChanged.add(a.name);
    a.hidden = !visible;
    if (a.nameLower == a.scene.nameLower) {
      a.scene.hidden = !visible;
    }
    // Then the agent's WalkAnimator (0x4edc34 → 0x6dc5c0): hidden, its
    // base layers stop; shown, its key callbacks fire again and the layers
    // play [EXE; ORACLE 2026-10-28: Ep105 adv_newWorld's hidden group_mobs
    // plays no adv_newWorld_mobsFall idle until shown, and stops it when
    // hidden again]. The port played a hidden agent's idles on: group_mobs'
    // idle kept toggling the mobs-falling emitter, a mob-death poof every
    // 1-4 s at full volume through the scene (run 20261027-213511 dumps
    // 36, 38, 42).
    if (changed && a.alive && walkAnimators.containsKey(a)) {
      visible ? _showBaseLayers(a) : _stopBaseLayers(a);
    }
  }

  /// The hide (0x6dc5c0 with hidden true): `PlaybackController::Stop`
  /// (0x5fc310) on each layer. A stop is not a removal: the layers stay
  /// the agent's (`AgentGetWalkAnimatorIdleController` still returns the
  /// idle), keep their time, and their chores stay registered (held
  /// transient keys, style keys) [ORACLE 2026-10-30, Wine oracle, Ep101
  /// Town Fair: Axel's idle controller is the same object through
  /// `AgentHide` true and false, `ControllerIsPlaying` false while hidden
  /// with its time held at 1.6667, true again at the show, still 1.6667
  /// in the show's frame, then advancing].
  void _stopBaseLayers(GameAgent a) {
    for (final k in GameSession._layerOrder) {
      a.baseLayers[k]?.controller.stopNow();
    }
  }

  /// The show (0x6dc632–0x6dc687): the WalkAnimator's key callbacks fire
  /// again (0x42c6a0: the Eye Look-At targets, then each layer; a layer
  /// whose key still names its file is left alone, a changed one is
  /// killed and the new one plays with a new random start, one a hidden
  /// agent had skipped plays now), then `Play` (0x5fc2d0) on each layer:
  /// a stopped one resumes from its time with its chore's attachments
  /// re-applied (0x7deb10), no new play (no Location Info capture,
  /// play-time keys or style registration); a playing one is only made
  /// fresh again.
  void _showBaseLayers(GameAgent a) {
    final props = propsOf(a);
    _generateLookAtTargets(a, props.get(symbolOfLua('Eye Look-At Properties')));
    for (final k in Runtime.baseLayerKeys) {
      _syncBaseLayer(a, k, props.get(symbolOfLua(k))?.value);
    }
    for (final k in GameSession._layerOrder) {
      a.baseLayers[k]?.controller.play();
    }
  }

  /// The WalkAnimator's `Eye Look-At Properties` callback (0x6df620): with
  /// a loaded props value, pref "Project Generates Procedural Look At
  /// Targets" on (0x402620 on [0xdd5de8]) and a global function
  /// `GenerateLookAtTargets` (0x512500), a new main-state thread resumed at
  /// once (0x512b40) runs it with the agent and the props handle
  /// (ProceduralLookAt.lua: `obj_lookAt<Name>` created at the agent's `Eye
  /// Look-At Position` and attached to it, `obj_lookAt<Name>Eyes` to that).
  /// Chores' blocking then moves them; the procedural look-at aims at them.
  void _generateLookAtTargets(GameAgent a, PropValue? value) {
    if (_closed || !a.alive || value == null) return;
    // An empty handle, or one whose props don't load, is skipped
    // (0x6df659–0x6df688): the module default of the sheep and lights.
    final file = switch (value.value) {
      {'file': final String f} when f.isNotEmpty => f,
      _ => null,
    };
    if (file == null || runtime.props.resource(file) == null) return;
    if (prefs.get(GameSession._lookAtTargetsPref)?.value != true) return;
    final fn = lua.vm.globals.get('GenerateLookAtTargets');
    if (fn is! LuaFunction) return;
    lua.sm.start(fn, [
      lua.agentTable(a),
      lua.objects.pushTyped(value.type, value.value),
    ]);
  }

  /// The key callbacks agent setup binds on [a]'s props, by [kind]: 0
  /// "Runtime: Visible" (SetVisible), 1 "Scene: Location Info" (0x4ebfa0),
  /// 2 "Eye Look-At Properties", 3 "Idle Agent Remap", 4 base layer [arg]
  /// (of [Runtime.baseLayerKeys]), 5 "Scene Time Scale", 6 "Camera Push".
  /// Each carries its recipe (snapshots).
  EngineKeyCallback _agentKey(GameAgent a, int kind, [int arg = 0]) {
    final EngineKeyCallback fn = switch (kind) {
      0 => (PropSet set, int key) {
        if (a.alive) setVisible(a, set.get(key)?.value != false);
      },
      1 => (PropSet set, int key) => _locationChanged(a, set, key),
      2 => (PropSet _, int _) => _generateLookAtTargets(
        a,
        propsOf(a).get(symbolOfLua('Eye Look-At Properties')),
      ),
      3 => (PropSet _, int _) {
        final props = propsOf(a);
        for (final k in Runtime.baseLayerKeys) {
          _syncBaseLayer(a, k, props.get(symbolOfLua(k))?.value);
        }
      },
      4 => (PropSet _, int _) {
        final k = Runtime.baseLayerKeys[arg];
        _syncBaseLayer(a, k, propsOf(a).get(symbolOfLua(k))?.value);
      },
      5 => (PropSet _, int _) => _applySceneTimeScale(a),
      _ => (PropSet _, int _) => _cameraPush(a),
    };
    return snapFn(fn, 'game.agentKey', [this, a, kind, arg]);
  }

  /// [_agentKey] for snapshots (the recipe's factory).
  EngineKeyCallback snapAgentKey(GameAgent a, int kind, int arg) =>
      _agentKey(a, kind, arg);

  /// A scene agent's "Scene Time Scale" onto its scene.
  void _applySceneTimeScale(GameAgent a) {
    if (propsOf(a).get(symbolOfLua('Scene Time Scale'))?.value
        case final num v) {
      a.scene.timeScale = f32(v.toDouble());
    }
  }

  /// The Location Info callback (0x4ebfa0): re-parents the node and sets
  /// its local transform. An attachment agent that isn't live detaches the
  /// node to the scene root (0x6d8de0 finds no node; 0x4ebfa0 → 0x6b1fd0)
  /// with the info's transform.
  void _locationChanged(GameAgent a, PropSet set, int key) {
    if (!a.alive) return;
    final v = set.get(key)?.value;
    if (v is! Map) return;
    final to = v['mAttachmentAgent'] as String? ?? '';
    final p = to.isEmpty ? null : scenes.findAgent(to);
    // A target no scene has (an unresolved chore name such as "default")
    // is a data or remap problem worth seeing headless too.
    if (p == null && to.isNotEmpty && _missingAttach.add('${a.name}>$to')) {
      log('${a.name}: Location Info attach target $to not found (detached)');
    }
    final node = switch (p == null ? null : v['mAttachmentNode']) {
      {r'$sym': final String h} when h.length == 16 =>
        int.parse(h.substring(0, 8), radix: 16) << 32 |
            int.parse(h.substring(8), radix: 16),
      _ => 0,
    };
    // A chore's transient attach released (the cut ended) lands here too,
    // with the fallback's value (the stored Location Info, else the scene
    // file's): the node snaps to that placement; no world transform is
    // kept [ORACLE 2026-10-18, 0x4ebfa0].
    final t = v['mInitialLocalTransform'];
    List<double> l(Object? x) => [
      for (final e in (x as List? ?? const [])) (e as num).toDouble(),
    ];
    final r = t is Map ? l(t['mRot']) : const <double>[];
    final tr = t is Map ? l(t['mTrans']) : const <double>[];
    a.attachTo(p, node: node);
    if (tr.length == 3) a.position = tr;
    if (r.length == 4) a.rotation = r;
    // Applied once, here: the runtime world mustn't re-apply it later.
    if (LocationInfo.parse(v) case final li?) {
      runtime.world.noteLocation(a.name, p == null ? li.detached : li);
    }
  }

  void _hook(String name, GameScene s) {
    final fn = lua.vm.globals.get(name);
    if (fn is LuaFunction) lua.sm.start(fn, [lua.sceneTable(s)]);
  }
}
