part of 'session.dart';

extension GameSessionAgents on GameSession {
  /// A base-layer key's callback: the same animation or chore is left
  /// alone; otherwise the old controller is killed and the new one plays at
  /// the key's priority with no fade, the idle with its random scale and
  /// start. An animation plays on [a] itself, bound to its scene's time
  /// scale (see formats/telltale/engine-api/walking.md, "Base layers").
  void _syncBaseLayer(GameAgent a, String key, Object? value) {
    if (!a.alive) return;
    final file = Runtime.baseLayerFile(value);
    final old = a.baseLayers[key];
    if (old != null && file != null && old.file == file) {
      return;
    }
    old?.kill();
    a.baseLayers.remove(key);
    // A hidden agent's WalkAnimator starts no layer: the hidden flag skips
    // the play after the old one is killed; showing it fires the callbacks
    // again ([_showBaseLayers]).
    if (a.hidden && walkAnimators.containsKey(a)) return;
    final h = runtime.startBaseLayer(
      a.name,
      key,
      value,
      priority: walkPrioritiesVer2 ? GameSession._ver2Priorities[key] : null,
      // The WalkAnimator's remap (see formats/telltale/chore.md, "Animations
      // owned by props").
      remap: Runtime.walkAnimatorRemap(
        a.name,
        propsOf(a).get(symbolOfLua('Idle Agent Remap'))?.value,
      ),
      scene: a.scene.name,
    );
    if (h == null) return;
    a.baseLayers[key] = h;
    if (file != null && file == Runtime.baseLayerAnim(value)) {
      h.controller.sceneClock ??= a.scene;
    }
    if (key == 'Walk Animation - Idle') _randomiseIdle(a, h.controller);
  }

  /// The chore agent instance's WalkAnimator part for each chore agent of
  /// [inst], at the play and at a resume: an agent with an absoluteNode
  /// mixer marks its WalkAnimator chore-moved.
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

  /// `Scene::PushCamera`: onto the front of its scene's layer if it isn't
  /// the top, then the change callbacks (see formats/telltale/engine-api/
  /// scenes.md, "Cameras").
  void pushCamera(GameAgent cam) {
    final layer = cam.scene.cameraLayer;
    if (layer.isEmpty || !identical(layer.first, cam)) {
      layer.insert(0, cam);
      cameraChanged(cam.scene);
    }
  }

  /// `Scene::PopCamera`: out of the layer anywhere; the change callbacks
  /// only if it was the scene's camera.
  void popCamera(GameAgent cam) {
    final scene = cam.scene;
    final wasCurrent = identical(scene.camera, cam);
    scene.cameraLayer.removeWhere((c) => identical(c, cam));
    if (wasCurrent) cameraChanged(scene);
  }

  /// The camera's "Camera Push" key (the name [INF]; see formats/telltale/
  /// engine-api/dialog.md, "UI cameras"): true pushes it, false pops it.
  void _cameraPush(GameAgent cam) {
    if (!cam.alive) return;
    final on = propsOf(cam).get(GameSession._cameraPushKey)?.value == true;
    if ((_cameraPushed[cam] ?? false) == on) return;
    _cameraPushed[cam] = on;
    on ? pushCamera(cam) : popCamera(cam);
  }

  /// The idle's start: with "Idle Force Start" < 0 and a real "Idle Scale
  /// Range", a random time scale in it and a random start; otherwise scale
  /// 1 from max(force start, 0).
  void _randomiseIdle(GameAgent a, Controller c) {
    if (!idleStartsRandom(a)) {
      c.time = f32(math.max(_idleForceStart(a), 0));
      return;
    }
    final (lo, hi) = _idleScaleRange(a);
    final u = engineRng.next() / 4294967296.0;
    final v = engineRng.next() / 4294967296.0;
    c.timeScale = f32(lo + (hi - lo) * u);
    c.time = f32(v * c.length);
  }

  /// Whether [a]'s idle starts at a random time and speed: "Idle Force
  /// Start" < 0 and a real "Idle Scale Range".
  bool idleStartsRandom(GameAgent a) {
    final (lo, hi) = _idleScaleRange(a);
    return _idleForceStart(a) < 0 && lo != hi;
  }

  double _idleForceStart(GameAgent a) =>
      switch (propsOf(a).get(symbolOfLua('Idle Force Start'))?.value) {
        final num v => v.toDouble(),
        _ => -1.0,
      };

  (double, double) _idleScaleRange(GameAgent a) => switch (propsOf(
    a,
  ).get(symbolOfLua('Idle Scale Range'))?.value) {
    {'min': final num a, 'max': final num b} => (a.toDouble(), b.toDouble()),
    _ => (1.0, 1.0),
  };

  /// `Agent::SetVisible`: the hidden flag (and, for a scene agent, its
  /// scene's).
  void setVisible(GameAgent a, bool visible) {
    final changed = a.hidden == visible;
    if (changed) visibilityChanged.add(a.name);
    a.hidden = !visible;
    if (a.nameLower == a.scene.nameLower) {
      a.scene.hidden = !visible;
    }
    // Then the agent's WalkAnimator: hidden, its base layers stop; shown,
    // its key callbacks fire again and the layers play (see formats/
    // telltale/engine-api/walking.md, "Hidden agents") [ORACLE ep105 New
    // World].
    if (changed && a.alive && walkAnimators.containsKey(a)) {
      visible ? _showBaseLayers(a) : _stopBaseLayers(a);
    }
  }

  /// The hide: `PlaybackController::Stop` on each layer. A stop is not a
  /// removal: the layers stay the agent's, keep their time, and their
  /// chores stay registered (held transient keys, style keys); see
  /// formats/telltale/engine-api/walking.md, "The hide is a stop, the show
  /// a resume" [ORACLE ep101 Town Fair Axel hidden].
  void _stopBaseLayers(GameAgent a) {
    for (final k in GameSession._layerOrder) {
      a.baseLayers[k]?.controller.stopNow();
    }
  }

  /// The show: the WalkAnimator's key callbacks fire again (the Eye
  /// Look-At targets, then each layer: an unchanged one is left alone, a
  /// changed or skipped one plays with a new random start), then `Play` on
  /// each layer. A stopped one resumes from its time with its attachments
  /// re-applied, with no new play; a playing one is only made fresh again.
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

  /// The WalkAnimator's `Eye Look-At Properties` callback: with a loaded
  /// props value, the pref "Project Generates Procedural Look At Targets" on
  /// and a global `GenerateLookAtTargets`, a new main-state thread resumed at
  /// once runs it with the agent and the props handle (see formats/telltale/
  /// chore-mixing.md, "Targets"). Chores' blocking then moves the targets.
  void _generateLookAtTargets(GameAgent a, PropValue? value) {
    if (_closed || !a.alive || value == null) return;
    // An empty handle, or one whose props don't load, is skipped: the
    // module default of the sheep and lights.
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
  /// "Runtime: Visible" (SetVisible), 1 "Scene: Location Info",
  /// 2 "Eye Look-At Properties", 3 "Idle Agent Remap", 4 base layer [arg]
  /// (of [Runtime.baseLayerKeys]), 5 "Scene Time Scale", 6 "Camera Push",
  /// 7 "Scene Render Priority".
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
      7 => (PropSet _, int _) => _applySceneRenderPriority(a),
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

  /// A scene agent's "Scene Render Priority" onto its scene's draw order:
  /// the treasure room intro's dialog rule raises ui_subtitle's to 215,
  /// over ui_overlay's 210, and the exe draws the recap's lines over its
  /// fades to black. [LOCAL env_orderHallTreasureRoom_intro.dlog] [ORACLE2
  /// ep201 recap]
  void _applySceneRenderPriority(GameAgent a) {
    if (propsOf(a).get(symbolOfLua('Scene Render Priority'))?.value
        case final num v) {
      a.scene.renderPriority = v.toInt();
    }
  }

  /// The Location Info callback: re-parents the node and sets its local
  /// transform. An attachment agent that isn't live detaches the node to the
  /// scene root with the info's transform (see formats/telltale/engine-api/
  /// properties.md, "Engine key callbacks from agent setup").
  void _locationChanged(GameAgent a, PropSet set, int key) {
    if (!a.alive) return;
    final v = set.get(key)?.value;
    if (v is! Map) return;
    final to = v['mAttachmentAgent'] as String? ?? '';
    final p = to.isEmpty ? null : scenes.attachTarget(a, to);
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
    // kept (see formats/telltale/engine-api/agents.md, "A released transient
    // attach snaps to the fallback's placement").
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

  /// The player's copy of the game made a property view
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

  /// The string [a] shows, as Lua bytes: its dialog text, else "Text
  /// String".
  String textOf(GameAgent a) {
    if (texts[a]?.text case final text?) return text;
    final v = propsOf(a).get(_textStringKey)?.value;
    if (v is! String) return '';
    // The Lua bytes of the same String are the same: the UI reads each
    // text agent's text every frame.
    final m = _textMemo[a] ??= _TextMemo(); // alloc: an agent's first text
    if (!identical(m.of, v)) {
      m
        ..of = v
        ..bytes = luaString(v);
    }
    return m.bytes;
  }

  /// [a]'s ShaderOverride*/ShaderHideTexture state (created on first use).
  TextureOverrides textureOverrides(GameAgent a) =>
      _textureOverrides[a] ??= TextureOverrides();

  /// [a]'s state if any call touched it.
  TextureOverrides? textureOverridesOf(GameAgent a) => _textureOverrides[a];

  /// The overlay model as of now (the player's widgets read it).
  OverlayModel overlay() => overlayOf(this);

  /// The pick: the frontmost selectable box under (x, y) (see formats/
  /// telltale/engine-api/agents.md, "Picking").
  GameAgent? pick(
    double x,
    double y, {
    bool selectableOnly = true,
    GameScene? scene,
  }) => pickAt(this, x, y, selectableOnly, scene);

  /// `ActorToAgent`: the first entry whose actor matches
  /// case-insensitively, else null.
  String? actorToAgent(String actor) {
    final a = actor.toLowerCase();
    for (final (act, name) in agentMap) {
      if (act.toLowerCase() == a) return name;
    }
    return null;
  }

  /// An agent's property set: created from the slice's data on first use,
  /// kept for the session ([INF]: the props resource outlives the agent).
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
    // "Runtime: Visible" from "Scene: Start Visibility", only when the
    // runtime set lacks it: a revisited or loaded agent keeps its value,
    // and its node follows it ([INF]).
    final r = runtime.agentRuntimeSet(a.name, entry: a.data);
    final visible = r.get(symbolOfLua('Runtime: Visible'));
    if (visible == null) {
      r.put(symbolOfLua('Runtime: Visible'), PropValue('bool', !a.hidden));
      // The exe's agent starts visible and the setup flush runs SetVisible
      // with this value, so a scene agent that starts hidden hides its scene
      // too: logic.scene is hidden from its first activation and is never
      // the bottom scene (see formats/telltale/engine-api/scenes.md, "A
      // scene whose scene agent starts hidden is hidden from its
      // activation") [ORACLE ep106 PreviouslyOn].
      if (a.hidden && a.nameLower == a.scene.nameLower) a.scene.hidden = true;
    } else {
      setVisible(a, visible.value != false);
    }
  }

  void _setUpAgent(GameAgent a) {
    // With T3 materials, the mesh render object's setup gives the agent its materials'
    // runtime sets as parents, before the Lua setup callbacks look for the
    // keys (formats/s2/materials.md "Runtime properties").
    materialRuntime?.attach(a.data, propsOf(a));
    // Agent setup registers SetVisible as the "Runtime: Visible" key
    // callback (see formats/telltale/engine-api/properties.md, "Engine key
    // callbacks from agent setup").
    onKey(a, symbolOfLua('Runtime: Visible'), _agentKey(a, 0));
    // ... and the Location Info callback: a write (a clip's or a
    // chore's persistent track, the dragon costume's attach to Reuben)
    // re-parents the node and sets its local transform ([_agentKey] 1).
    onKey(a, symbolOfLua('Scene: Location Info'), _agentKey(a, 1));
    // AgentModules_Setup: the module components, before the Lua setup
    // callbacks (see formats/telltale/engine-api/scenes.md, "Agent setup
    // order"). Footsteps2 comes just before the WalkAnimator; a Periodic,
    // prepended to the list (newest first).
    final fs2 = runtime.props.resource('module_footsteps2.prop');
    if (fs2 != null && propsOf(a).isOrInherits(fs2)) {
      final f = Footsteps2(this, a);
      periodics.insert(0, snapFn(f.update, 'game.footsteps', [f]));
    }
    final wam = runtime.props.resource('module_walk_animator.prop');
    if (wam != null && propsOf(a).isOrInherits(wam)) {
      walkAnimators[a] ??= WalkAnimator(this, a);
      // SetAgent, right after the WalkAnimator is made: the idle, face and
      // eyes layers, each key's callback run with the current value and
      // again on every change (see formats/telltale/engine-api/walking.md,
      // "Base layers"). Every agent whose props inherit the module has
      // them (fire and water flipbooks, torch flicker, a herd's group
      // idle), in the setup pass, so an idle chore finds later agents.
      final props = propsOf(a);
      // `Eye Look-At Properties`, registered before the remap and fired
      // with the others: the agent's procedural look-at targets (see
      // formats/telltale/chore-mixing.md, "Targets").
      final eyeProps = symbolOfLua('Eye Look-At Properties');
      _generateLookAtTargets(a, props.get(eyeProps));
      onKey(a, eyeProps, _agentKey(a, 2));
      // `Idle Agent Remap` is registered before the base-layer keys: a
      // change re-fires them; running layers stay, later plays take the new
      // map (see formats/telltale/engine-api/walking.md, "Base layers").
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
    // its scene at the property flush (see formats/telltale/engine-api/
    // scenes.md, "Scene time scale").
    if (a.nameLower == a.scene.nameLower) {
      _applySceneTimeScale(a);
      onKey(a, symbolOfLua('Scene Time Scale'), _agentKey(a, 5));
      _applySceneRenderPriority(a);
      onKey(a, symbolOfLua('Scene Render Priority'), _agentKey(a, 7));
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

  /// At a scene change a transient agent's, or an "Exclude From Save Games"
  /// scene's agent's, runtime props R lose their keys and key callbacks, so
  /// the agent re-created later starts from its scene data (ui_overlay's
  /// fade-out clears); the transient props E die with the agent. R's third
  /// clear case can't hold here and is left out (see formats/telltale/
  /// engine-api/scenes.md, "Open, add and remove").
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
    // Out of every trigger's list, with no Exit; its own trigger goes (see
    // formats/telltale/engine-api/walking.md, "Triggers").
    triggers.removeWhere((t) => t.agent == a);
    // Agent destruction kills its controllers: the path's waiter
    // resumes; the Style's idles and callbacks go with it.
    pathMovers.remove(a)?.stop();
    disabledMovers.remove(a.nameLower);
    style.agents.remove(a)?.dispose();
    runtime.engine.forgetAgent(a.name);
    runtime.world.forget(a.name);
    for (final (crc, fn) in a.keyCallbacks) {
      propsOf(a).removeKeyCallback(crc, fn);
    }
    a.keyCallbacks.clear();
    // Lua's own callbacks on its props go too, as both exes drop them
    // (formats/s2/bindings.md "Scene swaps") [ORACLE ep101
    // adv_forestTreehouse, ui_notification removed and added again].
    propsOf(a).clearKeyCallbacks();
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
    // The agent's AnimationManager goes with it, each controller stopped
    // and killed: a chore dies with any agent it plays on, a paused one
    // included, but not with an agent only a nested chore names (see
    // formats/telltale/engine-api/combat.md, "A chore dies with any agent it
    // plays on"). Only the chores that found this agent at their play: a
    // cutscene naming UI agents added after it must survive their scene.
    for (final c in agentControllers(a.name, a, false)) {
      if (c.finished) continue;
      c.stop();
      c.kill();
    }
    // Its PlayAnimation clips die with it too: they go by name, and a later
    // agent of the name took them over (QTE_UI_Init makes the in-world QTE
    // arrows anew at each scene's init, and each new one gained another
    // pair of arrowCurved clips at time 0 over its own).
    final layers = runtime.engine.clipLayers;
    for (var i = layers.length - 1; i >= 0; i--) {
      if (i >= layers.length) continue;
      final l = layers[i];
      // alloc: once per clip layer of a destroyed agent
      if (l.agent.toLowerCase() != a.nameLower) continue;
      if (l.scene != null && l.scene != a.scene.name) continue;
      if (!animations.contains(l.controller) || l.controller.finished) {
        continue;
      }
      l.controller.stop();
      l.controller.kill();
    }
    // The WalkAnimator goes with its agent, and its forward controller, so
    // the forward chore plays no frame on an agent no scene holds.
    walkAnimators.remove(a)?.dispose();
    lua.objects.cache.kill(a);
  }
}

final _textStringKey = symbolOfLua('Text String');

/// An agent's "Text String" and its Lua bytes ([GameSessionAgents.textOf]).
final class _TextMemo {
  String? of;
  String bytes = '';
}

final _textMemo = Expando<_TextMemo>();
