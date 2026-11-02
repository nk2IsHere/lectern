part of 'session.dart';

extension GameSessionChores on GameSession {
  /// The name of the chore [file] plays: its master cut's (an embedded
  /// chore, [SliceIndex.masterCutOwner]) when it has one, else [file].
  String masterCutName(String file) {
    final d = slice.chore(file);
    if (d == null) return file;
    final cut = d.masterCut.$1;
    return !identical(cut, d) && cut.name.startsWith('(') ? cut.name : file;
  }

  /// `PlayAnimation` (0x77a8c0): a fresh controller of [anm]'s length on
  /// [a]'s AnimationManager — the skeleton's clip, else the prop clip; null
  /// when the slice has neither. The clip poses the agent (a clip layer).
  Controller? playAnimation(
    GameAgent a,
    String anm, {
    required int priority,
    required bool loop,
  }) {
    final name = anm.contains('.') ? anm : '$anm.anm';
    final skl = a.data.skeleton;
    final clip =
        (skl == null
            ? null
            : slice.clip(skl.replaceAll(RegExp(r'\.[^.]*$'), ''), name)) ??
        slice.propClip(name);
    if (clip == null) return null;
    final c = Controller(length: clip.length, priority: priority, looping: loop)
      ..play();
    animations.add(c);
    // Into the agent's own AnimationManager (0x61f790 on agent+0x50), linked
    // with the Mover (0x95fae0, flags −1), as a base layer is: the clip
    // poses the agent (it only ran a clock: QuickTimeEvent_UI's paused
    // arrow curve stayed straight).
    runtime.engine.playClip(a.name, name, c, mover: true);
    return c;
  }

  Controller? playChore(
    String file, {
    required int priority,
    Map<String, String> remap = const {},
  }) {
    // A master cut (ControllerGetChore's answer, GameDialog's cross-fade
    // clone) plays itself, which is what its file plays (0x6ec000: a cut's
    // master cut is the cut), so it plays as its file.
    file = slice.masterCutOwner(file) ?? file;
    if (slice.chore(file) == null) {
      // Named once: a chore Lua builds by name that the slice lacks played
      // nothing in silence (Ep104's crafting slot chores, built by
      // string.format, until the 2026-10-24 reslice).
      if (_missingChores.add(file.toLowerCase())) {
        runtime.log.add(runtime.time, 'warning', {
          'what': 'chore $file not in the slice',
        });
      }
      return null;
    }
    final c = runtime
        .playChore(file, priority: priority, remap: remap)
        .controller;
    choreOf[c] = file;
    return c;
  }

  /// The scene's "Chore" camera layer (REPORT-property-restore Q7): pushed
  /// by each playing chore that has the scene agent (`ChoreAgentInst::Init`
  /// 0x7df780 → 0x49b2e0, refcounted) and popped at its end (0x7de9d0 →
  /// 0x49b5c0); it sits in front of the Lua camera layer.
  bool choreLayer(GameScene s) {
    // Cached until a chore starts or stops (the chores' data is fixed).
    final e = runtime.engine;
    final hit = _choreLayers[s];
    if (hit != null && identical(hit.$1, e) && hit.$2 == e.playingVersion) {
      return hit.$3;
    }
    final scene = s.name.toLowerCase();
    // The chore agent instanced on the scene agent pushes the layer, also
    // when it names another scene: CreateAgents binds an unknown
    // `<name>.scene` to the bottom scene's agent (0x7dd88c), e.g. Ep102's
    // magnusVillage/magnusCourtyard netherAxel chores played in
    // adv_theNetherTransition, which name `adv_magnusCourtyard.scene`.
    final on = e.playing.any(
      (i) =>
          i.data.hasAgentNamed(scene, maxDepth: 8) ||
          GameSession._bindsAgent(i, scene, 0),
    );
    _choreLayers[s] = (e, e.playingVersion, on);
    return on;
  }

  /// 0x960164–0x96026f: R's Location Info := R's attachment with the
  /// agent's node-local transform. The attachment is R's own (with its
  /// scene-props parent: 0x4d6b80 on agent +0xac), not the shown value: an
  /// attach another playing chore holds in E isn't kept, though the node's
  /// local transform is relative to it then [ORACLE 2026-10-30, Wine oracle:
  /// Ep106 CreepyMansionInterior, cam_cutscene; the port took E's attach to
  /// Jesse into R and the dialog shots' absolute camera keys played
  /// relative to Jesse for the rest of the scene].
  void _captureLocation(String name) {
    final a = scenes.findAgent(name);
    if (a == null || !a.alive) return;
    propsOf(a); // R's parents (the scene props) are set up with X
    final r = runtime.agentRuntimeSet(a.name, entry: a.data);
    final cur = r.get(GameSession._locationKeyCrc)?.value;
    final p = a.localPos, q = a.localQuat;
    r.setLocal(GameSession._locationKeyCrc, 'LocationInfo', {
      r'$type': 'LocationInfo',
      'mAttachmentAgent': cur is Map ? cur['mAttachmentAgent'] ?? '' : '',
      'mAttachmentNode': cur is Map
          ? cur['mAttachmentNode'] ?? {r'$sym': '0000000000000000'}
          : {r'$sym': '0000000000000000'},
      'mInitialLocalTransform': {
        r'$type': 'Transform',
        'mRot': [q.x, q.y, q.z, q.w],
        'mTrans': [p.x, p.y, p.z],
      },
    });
  }

  /// The controllers in the agent [name]'s AnimationManager. `Chore::Play`
  /// adds the chore's own (root) controller to each agent of the chore it
  /// plays (the master cut), a resource-less agent's too [ORACLE
  /// 2026-10-27, AgentGetControllers]; nested chores' controllers are not
  /// added, and the clips played on the agent by their own controllers
  /// (PlayAnimation, a WalkAnimator's forward clip, an animation base
  /// layer) are [ORACLE 2026-10-31, Wine oracle: Ep106 swamp freerun and
  /// Ep101 treehouse montage — Jesse, the rig group, the camera and the
  /// zombies list the freerun's one controller and no nested chore's; the
  /// −549 forward clips, controllers with no chore, are there]. Ours: the
  /// playing root chores with an agent instance on [name], in play order,
  /// then its clips [INFERRED order; the exe's is a std::set's]. With
  /// [agent], only the chores that found that agent when they were played:
  /// CreateAgents binds the agents that exist then (0x7df780), so an agent
  /// made later under a chore agent's name (a UI scene a struggle adds
  /// during its cutscene) has no controller of that chore in its manager.
  /// [clips]: false leaves the clips out (they go by agent name only, and
  /// an agent's destruction ends its base layers and WalkAnimator itself).
  List<Controller> agentControllers(
    String name, [
    GameAgent? agent,
    bool clips = true,
  ]) {
    final lower = name.toLowerCase();
    final out = <Controller>[];
    for (final i in runtime.engine.playing) {
      if (i.agents.any((ai) => ai.sceneAgent.toLowerCase() == lower) &&
          (agent == null ||
              (_playedOn[i.controller]?.any((b) => identical(b, agent)) ??
                  true))) {
        out.add(i.controller);
      }
    }
    if (clips) {
      for (final l in runtime.engine.clipLayers) {
        if (l.agent.toLowerCase() == lower) out.add(l.controller);
      }
    }
    return out;
  }

  /// After the chores' values land (flush #5): a scene whose camera changed
  /// without a layer call (a chore camera cut) runs its change callbacks.
  void _checkCameras() {
    for (final sc in [...scenes.active]) {
      _checkLayerPop(sc);
      final cam = sc.camera;
      final seen = _lastCamera.containsKey(sc);
      if (!seen && cam == null) continue;
      if (seen && identical(cam, _lastCamera[sc])) {
        // The scene's "Active Camera" key callbacks run on every change of
        // the value (0x49b52c–0x49b583), so a camera the change callbacks
        // last heard about from a layer add at a chore's play (the killed
        // chore's key gone from E, the new one's E key still R's) is
        // followed by the callbacks for the camera the chore's first value
        // brings back, though the drawn camera is the same as before
        // [ORACLE 2026-10-30, Wine oracle: Ep105 cs_theInn_16 killed and
        // cs_theInn_17 played, the lens is applied and the FOV is 28.558
        // five frames later].
        final called = _lastCalledCamera[sc];
        if (cam != null &&
            _lastCalledCamera.containsKey(sc) &&
            !identical(cam, called)) {
          _cameraCallbacks(sc);
        }
        continue;
      }
      cameraChanged(sc);
    }
  }

  /// A popped "Chore" layer that held the current camera: the render of
  /// this frame is skipped (0x49b7c3: the skip counter = max(1, …)). The
  /// pop comes with the chore's +0x90 removal, so a chore killed late in
  /// the frame (a dialog node ending its move chore at step 19) skips the
  /// same frame's render: [_checkLayerPops] runs again before the draw.
  void _checkLayerPop(GameScene sc) {
    final held = _layerHeld[sc] ?? false;
    final chore = choreCamera(sc);
    if (held && chore == null && !choreLayer(sc)) render.hold(1);
    _layerHeld[sc] = chore != null;
  }

  /// [_checkLayerPop] for every active scene, after the frame's late steps.
  void _checkLayerPops() {
    for (final sc in [...scenes.active]) {
      _checkLayerPop(sc);
    }
  }

  /// `Scene_OnCameraChanged` (0x49adb0): the cache is recomputed; with a
  /// camera, the scene's change callbacks run as main pcalls with its name
  /// (resolved at fire time; empty names skipped).
  /// The scene's camera-change callbacks with its current camera (the
  /// "Active Camera" key callbacks a "Chore" layer add fires).
  void _cameraCallbacks(GameScene scene) {
    scene.clearCameraCache();
    final cam = scene.camera;
    if (cam == null) return;
    _lastCalledCamera[scene] = cam;
    for (final name in [...scene.cameraCallbacks]) {
      if (name.isEmpty) continue;
      final fn = lua.vm.globals.get(name);
      if (fn is LuaFunction) lua.sm.pcallMain(fn, [luaString(cam.name)]);
    }
  }

  void cameraChanged(GameScene scene) {
    scene.clearCameraCache();
    final cam = scene.camera;
    _lastCamera[scene] = cam;
    if (cam != null) _lastCalledCamera[scene] = cam;
    // The event log's camera: what the game scene renders.
    if (cam != null &&
        scene.name.toLowerCase() == slice.sceneName?.toLowerCase()) {
      runtime.log.add(runtime.time, 'camera', {'name': cam.name});
    }
    if (cam == null) return;
    for (final name in [...scene.cameraCallbacks]) {
      if (name.isEmpty) continue;
      final fn = lua.vm.globals.get(name);
      if (fn is LuaFunction) lua.sm.pcallMain(fn, [luaString(cam.name)]);
    }
  }

  /// The chores' texture-instance values onto the agents' texture
  /// instances, as the render object's update 0x6a7c00 does in the same
  /// AnimationManager pass (0x95f49c, 0x96066b): a texture value (kind
  /// 0x16, slot +0x34) mixed at weight ≥ 0.5 (0x6af7c0) that names a
  /// texture other than the instance's current one loads it by name and
  /// swaps it in (0x6a8298–0x6a8387: 0x536150, 0x6a0870, the swap
  /// ShaderOverrideTexture and `<stem> - Texture` end in); a visibility
  /// value (0x17, +0x38) at weight ≥ 0.5 sets the hidden byte +0x24 to its
  /// negation (0x6a83e7–0x6a8441). Nothing restores them when the chore
  /// ends (a mix of weight 0 leaves the instance as it is): PAMA's screen
  /// keeps its last face. Ep107/108 PAMA's faces, the account-linking
  /// pointer.
  void _applyChoreTextures() {
    final values = runtime.engine.textureValues;
    if (values.isEmpty) return;
    values.forEach((agent, list) {
      final a = scenes.findAgent(agent);
      if (a == null || !a.alive) return;
      for (final v in list) {
        if (!(v.coverage >= 0.5)) continue;
        switch (v.kind) {
          case textureKindTexture:
            final to = v.value;
            if (to is! String || to.isEmpty) continue;
            final t = textureOverrides(a);
            final want = TextureOverrides.stemOf(to);
            if (t.textureFor(v.texture).toLowerCase() == want.toLowerCase()) {
              continue;
            }
            t.override(v.texture, to);
            textureOverrideVersion++;
          case textureKindVisible:
            final show = v.value;
            if (show is! bool) continue;
            final t = textureOverrides(a);
            if (t.hidden(v.texture) != show) continue;
            t.hide(v.texture, !show);
            textureOverrideVersion++;
        }
      }
    });
  }

  /// The "Chore" layer's camera: what the scene agent's "Active Camera"
  /// (`<chore>:<camera>`) names (0x49fb20, the text after ':'), while the
  /// layer exists; an empty value or an unknown camera clears it, and the
  /// Lua layer shows.
  (Vec, Quat)? _posedNode(GameAgent a, int node) {
    final m = runtime.world.jointLocal(a.name, hex64(node));
    if (m == null) return null;
    final t = m.getTranslation();
    final q = Quaternion.fromRotation(m.getRotation())..normalize();
    return (Vec(t.x, t.y, t.z), Quat(q.x, q.y, q.z, q.w));
  }

  GameAgent? _choreCamera(GameScene s) {
    if (!choreLayer(s)) return null;
    // Memoized while the scene's agents (made or destroyed: liveVersion)
    // and the scene agent's Active Camera value (a write replaces the
    // PropValue) are the same: the look-at asks once per look-at a frame,
    // and each answer scanned the scene's agents twice (perf).
    final live = scenes.liveVersion;
    final memo = _choreCameraMemo[s];
    final GameAgent? sceneAgent;
    if (memo != null && memo.live == live) {
      sceneAgent = memo.sceneAgent;
    } else {
      final scene = s.name.toLowerCase();
      sceneAgent = s.agents
          .where((a) => a.alive && a.nameLower == scene)
          .firstOrNull;
    }
    if (sceneAgent == null) {
      _choreCameraMemo[s] = (
        live: live,
        sceneAgent: null,
        value: null,
        camera: null,
      );
      return null;
    }
    final value = propsOf(sceneAgent).get(GameSession._activeCameraKey);
    if (memo != null &&
        memo.live == live &&
        identical(memo.sceneAgent, sceneAgent) &&
        identical(memo.value, value)) {
      return memo.camera;
    }
    final name = cameraAgentName(value?.value);
    GameAgent? camera;
    if (name != null) {
      final lower = name.toLowerCase();
      camera = s.agents
          .where((a) => a.alive && a.isCamera && a.nameLower == lower)
          .firstOrNull;
    }
    _choreCameraMemo[s] = (
      live: live,
      sceneAgent: sceneAgent,
      value: value,
      camera: camera,
    );
    return camera;
  }
}
