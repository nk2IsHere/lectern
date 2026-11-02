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

  /// The player's copy of the game (perf plan C2) made a property view
  /// (`view`) or layered an agent's sets (`set`) on a read: the game makes
  /// them too, as one isolate's read would have. Which agents have views
  /// decides what the attachment scan reads, so the input recorder keeps
  /// each touch with its frame.
  void touch(String kind, String agent, int? entry) {
    final e = entry == null ? null : slice.agentAt(entry);
    kind == 'view'
        ? runtime.properties(agent, entry: e)
        : runtime.agentSet(agent, entry: e);
    onHostChange?.call(HostChange.touch(kind, agent, entry));
  }

  PathMover pathMover(GameAgent a) =>
      pathMovers.putIfAbsent(a, () => PathMover(this, a));

  /// The speed of [a]'s walk clip (its forward `relativeNode` z), or null
  /// without a WalkAnimator (the PathMover then moves at 1.0).
  double? walkForwardSpeed(GameAgent a) => walkAnimators[a]?.clipSpeed;

  /// The string [a] shows: its dialog text, else "Text String".
  String textOf(GameAgent a) =>
      texts[a]?.text ??
      switch (propsOf(a).get(symbolOfLua('Text String'))?.value) {
        final String t => t,
        _ => '',
      };

  /// [a]'s ShaderOverride*/ShaderHideTexture state (created on first use).
  TextureOverrides textureOverrides(GameAgent a) =>
      _textureOverrides[a] ??= TextureOverrides();

  /// [a]'s state if any call touched it.
  TextureOverrides? textureOverridesOf(GameAgent a) => _textureOverrides[a];

  /// The overlay model as of now (the player's widgets read it).
  OverlayModel overlay() => overlayOf(this);

  /// The pick (0x654f10): the frontmost selectable box under (x, y).
  GameAgent? pick(
    double x,
    double y, {
    bool selectableOnly = true,
    GameScene? scene,
  }) => pickAt(this, x, y, selectableOnly, scene);

  /// `ActorToAgent` (0x7c8d20): the first entry whose actor matches
  /// case-insensitively, else null.
  String? actorToAgent(String actor) {
    final a = actor.toLowerCase();
    for (final (act, name) in agentMap) {
      if (act.toLowerCase() == a) return name;
    }
    return null;
  }

  /// An agent's property set: created from the slice's data on first use,
  /// kept for the session (INFERRED: the props resource outlives the agent).
  PropSet agentProps(String name) => runtime.agentSet(name);

  /// [a]'s props X, from its own entry (two live agents can share a name;
  /// an agent being set up isn't found by name yet).
  PropSet propsOf(GameAgent a) => runtime.agentSet(a.name, entry: a.data);

  /// Binds [fn] on [a]'s props for [crc], for as long as [a] lives.
  void onKey(GameAgent a, int crc, Object fn) {
    if (propsOf(a).addKeyCallback(crc, fn)) a.keyCallbacks.add((crc, fn));
  }

  void _initAgent(GameAgent a) {
    propsOf(a);
    // "Runtime: Visible" from "Scene: Start Visibility" (0x4ec500), only
    // when the runtime set lacks it (0x4ec54c): a revisited or loaded
    // agent keeps its value, and its node follows it (INFERRED).
    final r = runtime.agentRuntimeSet(a.name, entry: a.data);
    final visible = r.get(symbolOfLua('Runtime: Visible'));
    if (visible == null) {
      r.put(symbolOfLua('Runtime: Visible'), PropValue('bool', !a.hidden));
      // The exe's agent starts visible (+0xb0 clear) and the setup flush
      // runs SetVisible (0x4edb90) with this value, so a scene agent that
      // starts hidden hides its scene too (0x4edc50 → 0x4941d0): logic.scene
      // ("Scene: Start Visibility" false) is hidden from its first
      // activation [ORACLE 2026-10-29, Ep106 recap: logic.scene hidden,
      // SceneGetBottomScene the recap copy]. Ours started with the agent
      // hidden and never told the scene, so a new game's first logic.scene
      // stayed visible and, activated before the recap copies, was the
      // bottom scene: their cutscenes' `adv_<scene>.scene` chore agents
      // bound to it and the "Active Camera" never reached the copy.
      if (a.hidden && a.nameLower == a.scene.nameLower) a.scene.hidden = true;
    } else {
      setVisible(a, visible.value != false);
    }
  }

  void _setUpAgent(GameAgent a) {
    // Agent setup registers SetVisible as the "Runtime: Visible" key
    // callback (0x4ee612–0x4ee683).
    onKey(a, symbolOfLua('Runtime: Visible'), _agentKey(a, 0));
    // ... and the Location Info callback (0x4ebfa0): a write (a clip's or a
    // chore's persistent track, the dragon costume's attach to Reuben)
    // re-parents the node and sets its local transform ([_agentKey] 1).
    onKey(a, symbolOfLua('Scene: Location Info'), _agentKey(a, 1));
    // AgentModules_Setup (0x56e950): the module components, before the Lua
    // setup callbacks. Footsteps2 (0x805810, 0x56ea89) comes just before the
    // WalkAnimator; a Periodic, prepended to the list (newest first).
    final fs2 = runtime.props.resource('module_footsteps2.prop');
    if (fs2 != null && propsOf(a).isOrInherits(fs2)) {
      final f = Footsteps2(this, a);
      periodics.insert(0, snapFn(f.update, 'game.footsteps', [f]));
    }
    final wam = runtime.props.resource('module_walk_animator.prop');
    if (wam != null && propsOf(a).isOrInherits(wam)) {
      walkAnimators[a] ??= WalkAnimator(this, a);
      // SetAgent (0x6dfca0, right after the ctor at 0x6e0ca4): the idle/
      // face/eyes layers — each key's callback runs with the current
      // value, and again whenever it changes (Idle 0x6dd2d0, Idle Face
      // 0x6dd780, Eyes 0x6de120; the push-ups set Jesse's idle:
      // REPORT-montage-bugs bug 2). Every agent with a WalkAnimator has
      // them (0x6e0bd0 tests only that the props inherit the module: fire
      // and water flipbooks, torch flicker, the pig herd's group idle), in
      // the setup pass, so an idle chore finds the scene's later agents.
      final props = propsOf(a);
      // `Eye Look-At Properties` (0x6df620, registered at 0x6dfeeb before
      // the remap and fired with the others by 0x42c6a0): the agent's
      // procedural look-at targets (REPORT-lookat §1.1).
      final eyeProps = symbolOfLua('Eye Look-At Properties');
      _generateLookAtTargets(a, props.get(eyeProps));
      onKey(a, eyeProps, _agentKey(a, 2));
      // `Idle Agent Remap` (0x6dcde0) is registered before the base-layer
      // keys: a change re-fires them (0x6dcf5a); running layers stay
      // (0x6dd390), later plays take the new map.
      onKey(a, symbolOfLua('Idle Agent Remap'), _agentKey(a, 3));
      for (final (i, k) in Runtime.baseLayerKeys.indexed) {
        final crc = symbolOfLua(k);
        _syncBaseLayer(a, k, props.get(crc)?.value);
        onKey(a, crc, _agentKey(a, 4, i));
      }
    }
    final trig = runtime.props.resource('module_trigger.prop');
    if (trig != null && propsOf(a).isOrInherits(trig)) {
      triggers.add(Trigger(this, a));
    }
    final nav = runtime.props.resource('module_nav_cam.prop');
    final cam = runtime.props.resource('module_camera.prop');
    if (nav != null &&
        cam != null &&
        propsOf(a).isOrInherits(nav) &&
        propsOf(a).isOrInherits(cam)) {
      navCams[a] ??= NavCam(this, a);
    }
    style.setUpAgent(a);
    final text2 = runtime.props.resource('module_text2.prop');
    if (text2 != null && propsOf(a).isOrInherits(text2)) {
      texts[a] ??= AgentText(this, a);
    }
    // A scene agent's "Scene Time Scale" (Lua's SceneSetTimeScale) reaches
    // its scene at the property flush (0x494be0).
    if (a.nameLower == a.scene.nameLower) {
      _applySceneTimeScale(a);
      onKey(a, symbolOfLua('Scene Time Scale'), _agentKey(a, 5));
    }
    if (a.isCamera) {
      _cameraPush(a);
      onKey(a, GameSession._cameraPushKey, _agentKey(a, 6));
    }
    for (final fn in [...lua.agentSetupCallbacks]) {
      lua.sm.pcallMain(fn, [lua.agentTable(a)]);
    }
  }

  bool _sceneExcluded(GameScene scene) {
    final lower = scene.name.toLowerCase();
    final agent = scene.agents
        .where((a) => a.alive && a.nameLower == lower)
        .firstOrNull;
    return agent != null &&
        propsOf(agent).get(symbolOfLua('Exclude From Save Games'))?.value ==
            true;
  }

  /// 0x497100 (research/2026-10-14/overlay-fade): a transient agent's, or an
  /// "Exclude From Save Games" scene's agent's, runtime props R lose their
  /// keys and key callbacks [EXE 0x49712a, 0x4971f6–0x497205, 0x49737b], so
  /// the agent re-created later starts from its scene data (ui_overlay's
  /// fade-out clears at a scene change). The transient props E die with the
  /// agent [EXE 0x4eca40]. R's third clear case (one own key, "Runtime:
  /// Visible" equal to "Scene: Start Visibility" with the parents already
  /// gone) can't hold here and is left out.
  void _releaseRuntimeProps(GameAgent a, {required bool excluded}) {
    final e = runtime.agentTransientSet(a.name, entry: a.data);
    if (e.ownKeys.isNotEmpty) e.clearLocal();
    final transient =
        propsOf(a).get(symbolOfLua('Scene: Transient'))?.value == true;
    if (!excluded && !transient) return;
    final r = runtime.agentRuntimeSet(a.name, entry: a.data);
    r.clearKeyCallbacks();
    if (r.ownKeys.isNotEmpty) r.clearLocal();
  }

  void _destroyAgent(GameAgent a) {
    // 0x6d74c0: out of every trigger's list, with no Exit; its own trigger
    // goes.
    triggers.removeWhere((t) => t.agent == a);
    // Agent destruction kills its controllers (0x95f260): the path's waiter
    // resumes; the Style's idles and callbacks go with it.
    pathMovers.remove(a)?.stop();
    style.agents.remove(a)?.dispose();
    runtime.engine.forgetAgent(a.name);
    runtime.world.forget(a.name);
    for (final (crc, fn) in a.keyCallbacks) {
      propsOf(a).removeKeyCallback(crc, fn);
    }
    a.keyCallbacks.clear();
    texts.remove(a);
    for (final t in triggers) {
      t.inside.remove(a);
    }
    // Each destroy callback is a new thread with the still-live table; the
    // agent's refs to them go with it, as does its ShaderOverride state (a
    // dead agent kept as a key elsewhere must not hold a Lua state's
    // functions past that state's close).
    final onDestroy = [...a.destroyCallbacks];
    a.destroyCallbacks.clear();
    for (final fn in onDestroy) {
      lua.sm.start(fn, [lua.agentTable(a)]);
    }
    _textureOverrides.remove(a);
    for (final h in a.baseLayers.values) {
      h.kill();
    }
    a.baseLayers.clear();
    // The agent's AnimationManager goes with it (0x95f260 → 0x95ebf0):
    // each controller in it is stopped (0x5fc310) and killed (0x5fd710).
    // Chore::Play put every playing chore's own controller there for each
    // of its agents, so a chore dies with any agent it plays on — a paused
    // one included (AspectRatio.lua's ui_menu_aspectRatio.chore on each
    // pause menu's ui_menuPause stayed for good, one more per pause). A
    // nested chore's controller isn't in any manager, so an agent only a
    // nested chore names ends nothing [ORACLE 2026-10-31]. Only
    // the chores that found this agent at their play: Ep101's petraStruggle
    // cutscene names ui_struggle agents the struggle's UI scene adds after
    // it, and closing that scene must not end the cutscene.
    for (final c in agentControllers(a.name, a, false)) {
      if (c.finished) continue;
      c.stop();
      c.kill();
    }
    // The WalkAnimator goes with its agent, and its forward controller
    // (0x95f260): left to step 20's alive test, the forward chore played
    // one more frame on an agent no scene holds (the Ep102 recap's scene
    // switch: Reuben's walkAlt chore as skeleton-less prop clips).
    walkAnimators.remove(a)?.dispose();
    lua.objects.cache.kill(a);
  }
}
