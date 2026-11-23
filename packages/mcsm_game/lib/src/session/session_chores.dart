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

  /// `PlayAnimation`: a fresh controller of [anm]'s length on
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
    // Into the agent's own AnimationManager, linked with the Mover, as a base
    // layer is, so the clip poses the agent (see formats/telltale/engine-api/
    // saves.md, "PlayAnimation"). In Minecraft2.exe its movers reach the
    // agent no more than a base layer's do (EngineRules.idlesMoveNothing):
    // the in-world QTE arrows keep QTE_UI_Init's AgentSetRot under their
    // two arrowCurved clips (formats/s2/chores.md "Idles move nothing").
    runtime.engine.playClip(
      a.name,
      name,
      c,
      mover: !runtime.engine.rules.idlesMoveNothing,
      scene: a.scene.name,
    );
    return c;
  }

  Controller? playChore(
    String file, {
    required int priority,
    Map<String, String> remap = const {},
  }) {
    // A master cut (ControllerGetChore's answer, GameDialog's cross-fade
    // clone) plays itself, which is what its file plays (a cut's master cut
    // is the cut; see formats/telltale/chore.md, "Master cuts"), so it plays
    // as its file.
    file = slice.masterCutOwner(file) ?? file;
    if (slice.chore(file) == null) {
      // Named once: a chore Lua builds by name that the slice lacks would
      // otherwise play nothing in silence.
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

  /// The scene's "Chore" camera layer: pushed by each playing chore that has
  /// the scene agent (refcounted) and popped at its end; it sits in front of
  /// the Lua camera layer (see formats/telltale/engine-api/scenes.md, "The
  /// Chore camera layer").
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
    // `<name>.scene` to the bottom scene's agent, e.g. Ep102's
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

  /// R's Location Info := R's attachment with the agent's node-local
  /// transform. The attachment is R's own (with its scene-props parent), not
  /// the shown value: an attach another playing chore holds in E isn't kept
  /// (see formats/telltale/engine-api/properties.md, "A transient Location
  /// Info value first captures the agent's placement") [ORACLE ep106
  /// CreepyMansionInterior cam_cutscene].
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

  /// The controllers in the agent [name]'s AnimationManager: each playing
  /// root chore with an agent instance on [name], in play order, then the
  /// clips played on it by their own controllers; nested chores' are not
  /// there [ORACLE ep106 swamp freerun] (order [INF]: the exe's is a set's).
  /// With [agent], only the chores that found that agent when played: an
  /// agent made later under a chore agent's name has none of them.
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
      _checkCamera(sc);
    }
  }

  /// [_checkCameras] for one scene: a camera change since the last check
  /// runs its change callbacks.
  void _checkCamera(GameScene sc) {
    _checkLayerPop(sc);
    final cam = sc.camera;
    final seen = _lastCamera.containsKey(sc);
    // The "Chore" layer's own camera: its change (to none at a chore's
    // removal, back at the next chore's first value) runs the callbacks
    // though the drawn camera stays the same.
    // Minecraft2.exe's rule only ([EngineRules.cameraLayerAtNextFlush]).
    var layerChanged = false;
    if (runtime.engine.rules.cameraLayerAtNextFlush) {
      final layerCam = choreCamera(sc);
      layerChanged =
          _lastLayerCamera.containsKey(sc) &&
          !identical(layerCam, _lastLayerCamera[sc]);
      _lastLayerCamera[sc] = layerCam;
    }
    if (!seen && cam == null) return;
    if (seen && identical(cam, _lastCamera[sc])) {
      // The scene's "Active Camera" key callbacks run on every change of
      // the value, so a camera the change callbacks last heard about from
      // a layer add at a chore's play is followed by the callbacks for the
      // camera the chore's first value brings back, though the drawn
      // camera is the same [ORACLE ep105 cs_theInn_17].

      // So does the layer's camera going and coming back on the same drawn
      // camera (the hub's cut to `cs_noOffense_12`: cleared at the old
      // chore's removal, set a frame later by the new chore's first value),
      // while one chore's value giving way to another's on the same camera
      // runs nothing [ORACLE2 ep202 Wonderland Hub, formats/telltale/
      // engine-api/scenes.md "The Chore camera layer"].
      final called = _lastCalledCamera[sc];
      if (cam != null &&
          _lastCalledCamera.containsKey(sc) &&
          (!identical(cam, called) || layerChanged)) {
        _cameraCallbacks(sc);
      }
      return;
    }
    cameraChanged(sc);
  }

  /// A popped "Chore" layer that held the current camera: the render of
  /// this frame is skipped (the skip counter = max(1, …)). The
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

  /// `Scene_OnCameraChanged`: the cache is recomputed; with a camera, the
  /// scene's change callbacks run as main pcalls with its name (resolved at
  /// fire time; empty names skipped).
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
  /// instances, as the render object's update does: a texture value mixed at
  /// weight ≥ 0.5 that names another texture swaps it in; a visibility value
  /// at weight ≥ 0.5 sets the hidden flag to its negation. Nothing restores
  /// them when the chore ends, so PAMA's screen keeps its last face (see
  /// formats/telltale/visual/materials.md, "T3Texture chore resources").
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
            t.overrideTexture(v.texture, to);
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

  bool _posedNodeInto(GameAgent a, int node, Float64List out) {
    // Through kept scratch, the same float32 steps as a translation and a
    // normalised rotation made from the matrix (perf: a matrix, its parts,
    // a name and the values per ask).
    final m = runtime.world.jointLocal(
      a.name,
      _nodeNames[node] ??= hex64(node),
      into: _nodeMatrix,
    );
    if (m == null) return false;
    final s = m.storage;
    m.copyRotation(_nodeRotation);
    final q = _nodeQuat
      ..setFromRotation(_nodeRotation)
      ..normalize();
    out
      ..[0] = s[12]
      ..[1] = s[13]
      ..[2] = s[14]
      ..[3] = q.x
      ..[4] = q.y
      ..[5] = q.z
      ..[6] = q.w;
    return true;
  }

  /// The "Chore" layer's camera: what the scene agent's "Active Camera"
  /// (`<chore>:<camera>`) names, the text after ':', while the layer exists;
  /// an empty value or an unknown camera clears it, and the Lua layer shows.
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

/// [GameSessionChores._posedNodeInto]'s scratch and joint names.
final _nodeNames = <int, String>{};
final _nodeMatrix = Matrix4.zero();
final _nodeRotation = Matrix3.zero();
final _nodeQuat = Quaternion.identity();
