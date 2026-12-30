part of 'session.dart';

extension GameSessionFrame on GameSession {
  /// The trigger update (frame step 18, after the NavCams; see formats/
  /// telltale/engine-api/frame.md, "The frame").
  void updateTriggers() {
    placeStamp++;
    final c = _walkCopy, base = c.length;
    c.addAll(triggers);
    final end = c.length;
    try {
      for (var i = base; i < end; i++) {
        final t = c[i]! as Trigger;
        if (t.agent.alive) t.update();
      }
    } finally {
      c.length = base;
    }
  }

  /// Every PathMover in creation order; a dead agent's is dropped.
  void _updatePathMovers() {
    final c = _walkCopy, base = c.length;
    pathMovers.forEach(_copyValue);
    final end = c.length;
    try {
      for (var i = base; i < end; i++) {
        final pm = c[i]! as PathMover;
        if (!pm.agent.alive) {
          pathMovers.remove(pm.agent)?.stop();
          continue;
        }
        pm.update(dt);
      }
    } finally {
      c.length = base;
    }
  }

  /// NavCam::UpdateAll (frame step 18): an active NavCam (the
  /// scene camera, or "Always Active") updates; an inactive one pauses and,
  /// with "Reset on Activate", snaps when it next updates.
  void updateNavCams() {
    final c = _walkCopy, base = c.length;
    navCams.forEach(_copyValue);
    final end = c.length;
    try {
      for (var i = base; i < end; i++) {
        final nc = c[i]! as NavCam;
        final a = nc.agent;
        if (!a.alive) {
          navCams.remove(a);
          continue;
        }
        if (!a.isCamera) continue;
        if (!nc.alwaysActive && a.scene.camera != a) {
          nc.controller?.pause();
          if (nc.resetOnActivate) nc.reset = true;
          continue;
        }
        nc.update(dt);
        nc.reset = false;
      }
    } finally {
      c.length = base;
    }
  }

  /// The preloader's dialog lookahead: every instance whose leaf node
  /// changed since the last frame walks the branches ahead of it.
  void _lookAhead(Preloader p) {
    if (_lookedAt.isNotEmpty) {
      final live = dlg.instanceIds.toSet();
      for (final id in [..._lookedAt.keys]) {
        if (live.contains(id)) continue;
        _lookedAt.remove(id);
        p.endLookAhead(id);
      }
    }
    for (final id in dlg.instanceIds) {
      final node = dlg.currentNode(id);
      final doc = dlg.currentDialog(id);
      if (node == null || doc == null) continue;
      if (identical(_lookedAt[id], node)) continue;
      _lookedAt[id] = node;
      p.lookAhead(id, doc, node);
    }
  }

  /// The session is going: the pool closes (queued jobs fail, running ones
  /// are dropped when they finish) and the slice stops preloading.
  void stopPreloading() {
    slice.jobs?.close();
    slice
      ..jobs = null
      ..onPrefetched = null;
    preloader = null;
  }

  /// Ends the session: it stops preloading and frees the native memory that
  /// an isolate's end does not free, its Enlighten solvers with their worker
  /// threads. The session must not tick again.
  void dispose() {
    extensions.dispose();
    stopPreloading();
    disposeEnlighten(this);
    unawaited(runtime.engine.closePoses());
  }

  LuaContext _newLua() {
    final ctx = LuaContext(this);
    onNewLua?.call(ctx);
    return ctx;
  }

  void _step(String p) {
    phase = p;
    onPhase?.call(p);
  }

  /// One frame (see formats/telltale/engine-api/frame.md, "The frame").
  /// [step] replaces the frame's dt.
  void tick([double? step]) {
    // The workers' garbage stops the tick at the group's collections: few
    // jobs start while it runs.
    final jobs = slice.jobs?..beginStep();
    try {
      _tick(step);
    } finally {
      jobs?.endStep();
    }
  }

  void _tick(double? step) {
    if (step != null) dt = step;
    onTick?.call(dt);
    onTickStart?.call();
    final before = scenes.bottomScene;
    render.begun(dt);
    // Last frame's footsteps went to the sound system after that frame.
    runtime.footsteps.clear();
    runtime.luaSounds.clear();
    frame++;
    // Past the boot frames, a synchronous load is a hitch (a frame waited).
    if (frame == 3) {
      slice
        ..readClipFolders()
        ..warm = true;
    }
    clock = f32(clock + dt);
    extensions.tickStarted(this);
    final left = dt - toNextCut(dt);
    final seconds = render.shown(
      dt,
      toCut: left >= 0 && left < afterCut,
      usual: averageFrameTime,
    );
    if (seconds > 0) {
      _frameTimes.add(seconds);
      if (_frameTimes.length > 64) _frameTimes.removeAt(0);
    }
    _step('controllers');
    runtime.advanceControllers(dt);
    if (dt > 0) {
      // Over a copy in kept scratch: a finished one leaves the list (perf: a
      // copy a frame).
      final anims = _animsScratch..clear();
      for (var i = 0; i < animations.length; i++) {
        anims.add(animations[i]);
      }
      for (var i = 0; i < anims.length; i++) {
        final c = anims[i];
        c.advance(dt, runtime.engine.rules.floatControllerClock);
        if (c.finished) animations.remove(c);
      }
      anims.clear();
      lua.reapControllers();
    }
    if (dt <= 0) {
      phase = '';
      return;
    }
    _step('flush1');
    flush();
    if (godMode || _godWasOn) _applyGodMode();
    _step('input');
    dispatchInput(this);
    extensions.deliverInput(this);
    _step('flush2');
    flush();
    _step('scenes');
    final shown = scenes.bottomScene;
    scenes.process(dt);
    // Another scene shown (opened, or added over the last): its first
    // frames go before any background read (the reads ahead its open began
    // included), whose garbage would stop them at the group's collections.
    // When the reads run, not what they read.
    if (!identical(scenes.bottomScene, shown)) {
      slice.jobs?.holdBackground(const Duration(milliseconds: 1500));
    }
    // Within a long shown scene the clips and chores not asked for since
    // the let-go before go as at a close (SliceIndex.loosenClips: one a
    // running chore holds comes back as itself); the prefetches stay to the
    // close, as an ended dialog often runs again.
    if (GameSession.free &&
        slice.isEpisode &&
        clock - _loosenedAt >= GameSession.loosenEvery) {
      _loosenedAt = clock;
      slice.loosenClips();
      preloader?.forgetCollected();
    }
    openAhead();
    _step('agentSetup');
    // Step 9's agent setup: agents still queued, i.e. made while the last
    // queued agent of an activation's pass was set up; returns at once on an
    // empty queue (agents made outside a pass are set up inside AgentCreate;
    // see formats/telltale/engine-api/scenes.md, "Agent setup order").
    scenes.runSetup();
    _step('saveLoad');
    _processResetGame();
    // Listed PathMovers ([EngineRules.listedPathMovers]) update before the
    // script step; the place each gives reaches its walker at the Movers below, so
    // the triggers see it in this frame (formats/s2/bindings.md, "Pathing
    // and movers").
    if (runtime.engine.rules.listedPathMovers) _updatePathMovers();
    _step('scripts');
    scriptManagerStep();
    _step('flush3');
    flush();
    _step('flush4');
    flush();
    _step('chores');
    runtime.updateChoreValues();
    _step('apply');
    runtime.applyChoreProperties(order: _creationRank_);
    _applyChoreTextures();
    _step('flush5');
    flush();
    _checkCameras();
    // A chore camera cut's change callbacks are the scene's "Active Camera"
    // key callbacks of flush #5, and that flush runs until its queue is
    // empty: the keys they write (a pan camera's NavCams, made and set up in
    // ReticleCameraControl's callback) reach their callbacks before the
    // NavCams update (formats/telltale/engine-api/walking.md, "In
    // Minecraft2.exe") [ORACLE2 Cave Wonders first chored walk]
    // ([EngineRules.cameraCutKeyFlush]).
    if (runtime.engine.rules.cameraCutKeyFlush) {
      runtime.props.flush(keyCallbackRunner, count: false);
    }
    _step('navcams');
    updateNavCams();
    // Mover::UpdateAll between the NavCams and the triggers:
    // the nodes hold this frame's chore placement for everything after
    // (triggers, dialogs, WalkAnimators, EnginePostUpdate's cut detector).
    _step('movers');
    if (runtime.engine.rules.blendGraphWalkers) {
      // The walk animators' pre-pass (the blend-graph walker steers and drives its
      // blend graphs), then the Movers: its root motion moves the player
      // (formats/s2/walk-animator.md "The frame").
      // In kept scratch (perf: two lists and a closure a frame).
      final walkers = _walkersScratch..clear();
      walkAnimators.forEach(_addWalker);
      // The pre-pass and the Movers take the frame time in float, times
      // the scene's time scale.
      final fdt = f32(dt);
      for (var i = 0; i < walkers.length; i++) {
        final wa = walkers[i];
        wa.loco?.prePass(f32(fdt * wa.agent.scene.timeScale));
      }
      for (var i = 0; i < walkers.length; i++) {
        final wa = walkers[i];
        wa.loco?.move(f32(fdt * wa.agent.scene.timeScale));
      }
      walkers.clear();
    }
    runtime.updateMovers(dt: dt);
    // Listed PathMovers' places reach their agents' nodes here, so the script
    // step, the chores and the NavCams of the frame read where the walker
    // stood after the last frame [ORACLE2 BeaconTown free walk]; they come
    // after the chores' placement, so an attack's root motion doesn't move a
    // walker on a path (formats/s2/bindings.md "Pathing and movers").
    if (runtime.engine.rules.blendGraphWalkers) {
      final movers = _moversScratch..clear();
      pathMovers.forEach(_addMover);
      for (var i = 0; i < movers.length; i++) {
        movers[i].place();
      }
      movers.clear();
    }
    // The skeleton poses (and the look-ats in them) as the exe's lazy
    // SkeletonInstance update mixes them at their first use in the frame,
    // which comes after the Movers: the Footsteps2 periodic's foot nodes
    // (step 19) for walking characters, else the render. Under
    // [EngineRules.skeletonsMixWhenDrawn] a skeleton that did not draw last
    // frame mixes only joint 0 here; the render step mixes it if the
    // frame's view test takes it.
    if (drawnAgents != null) {
      final e = runtime.engine;
      e.mixesFirst ??= skeletonMixesFirst;
      e.holdsRoot = render.held;
      // alloc: once a session (the engine keeps the tear-off)
      e.attachedParent ??= skeletonParent;
      // alloc: once a session (the engine keeps the tear-off)
      e.onParentPosed ??= parentPosed;
    }
    runtime.updatePoses();
    _step('triggers');
    updateTriggers();
    _step('periodics');
    _runPeriodics();
    // A listed agent's finished physics mover leaves before the next
    // frame's scripts (formats/telltale/engine-api/combat.md, "The moving
    // list and StopMovingAgent").
    if (physicsWorld case final PhysicsWorld w) w.sweep();
    // The style idle guides' transitions (none without them).
    if (snapStyle case final st? when st.transitions.isNotEmpty) {
      st.updateTransitions();
    }
    subtitles.update();
    // Unlisted PathMovers are Periodics (step 19), ahead of the DlgManager.
    if (!runtime.engine.rules.listedPathMovers) _updatePathMovers();
    dlg.update();
    if (preloader case final p?) _lookAhead(p);
    runtime.idle.step(dt);
    // WalkAnimator::UpdateAll (step 20).
    _updateWalkAnimators();
    _step('postUpdate');
    if (postUpdate) {
      final fn = lua.vm.globals.get('EnginePostUpdate');
      if (fn is LuaFunction) lua.sm.pcallMain(fn, const []);
    }
    _step('flush6');
    flush();
    _step('render');
    render.lengthen();
    runtime.finishWorld();
    // With [EngineRules.skeletonsMixWhenDrawn] a held frame skips the whole
    // render step: the view test, the
    // skeletons' mixing, the draws and the Enlighten update
    // (formats/s2/frame.md "Held frames").
    if (render.held && runtime.engine.rules.skeletonsMixWhenDrawn) {
      drawnAgents?.skip();
    } else if (drawnAgents case final drawn?) {
      drawn.update();
      runtime.mixHeldPoses(drawn.skeletonInViewNow);
      final mixed = runtime.engine.heldMixed;
      for (var i = 0; i < mixed.length; i++) {
        scenes.findAgent(mixed[i])?.footsteps?.repend();
      }
      onRender?.call();
    } else {
      onRender?.call();
    }
    // The layout of drawn texts resolves pending dialog text (the per-frame
    // caller is [INF]): shown agents of shown UI scenes.
    _resolveTexts();
    render.ended(same: identical(scenes.bottomScene, before));
    // The overlays' render update, then the main thread's after the frame's
    // render (formats/s2/overlays.md "The manager").
    screenOverlays
      ..render(dt)
      ..afterRender(rendered: render.drawn);
    render.passed(dt);
    idlePins?.afterTick(this);
    // Scene preloads' end callbacks run here, the frame they were asked in
    // (the reference's ruling: the exe's end follows its load speed).
    final preloaded = preloadCallbacks;
    while (preloaded.isNotEmpty && !_closed) {
      lua.sm.pcallMain(preloaded.removeAt(0), const []);
    }
    if (!_closed) drive?.afterTick(this);
    _flushCameraLayerAdds();
    phase = '';
    onTickEnd?.call();
  }

  void _runPeriodics() {
    final c = _walkCopy, base = c.length;
    c.addAll(periodics);
    final end = c.length;
    try {
      for (var i = base; i < end; i++) {
        final p = c[i]! as bool Function();
        if (!p()) periodics.remove(p);
      }
    } finally {
      c.length = base;
    }
  }

  void _updateWalkAnimators() {
    final c = _walkCopy, base = c.length;
    walkAnimators.forEach(_copyValue);
    final end = c.length;
    try {
      for (var i = base; i < end; i++) {
        final wa = c[i]! as WalkAnimator;
        if (!wa.agent.alive) {
          walkAnimators.remove(wa.agent)?.dispose();
          continue;
        }
        wa.update(dt);
      }
    } finally {
      c.length = base;
    }
  }

  void _resolveTexts() {
    final c = _walkCopy, base = c.length;
    texts.forEach(_copyValue);
    final end = c.length;
    try {
      for (var i = base; i < end; i++) {
        final t = c[i]! as AgentText;
        final a = t.agent;
        if (t.dirty &&
            a.alive &&
            !a.hidden &&
            !a.scene.hidden &&
            a.scene.active) {
          t.resolve();
        }
      }
    } finally {
      c.length = base;
    }
  }

  /// An agent's creation rank for the chore-value apply (agents that
  /// aren't live go last, in the chores' order: the sort is stable).
  int _creationRank(String agent) =>
      scenes.findAgent(agent)?.serial ?? 0x7fffffff;

  /// A property-callback flush: Lua callbacks run as new threads
  /// with the key Symbol and the value re-read now.
  void flush() {
    _flushCameraLayerAdds();
    runtime.props.flush(keyCallbackRunner);
  }

  /// The "Chore" camera layer adds since the last flush
  /// ([EngineRules.cameraLayerAtNextFlush]): each scene's
  /// camera-change callbacks once; a callback's own chore play waits for
  /// the next flush.
  void _flushCameraLayerAdds() {
    // A chore's removal changes the scene's "Active Camera" at once, and its
    // key callbacks run at this flush, before a chore played after it adds
    // the layer again: the hub's cut from `cs_icyCavern_19` to `_14`, its
    // old chore killed late in the frame, runs the callbacks for the camera
    // the removal brings, then for the new layer [ORACLE2 ep202 Wonderland
    // Hub, `data/evidence/ep202x/oracle/hubrd5`].
    if (_cameraRemovals.isNotEmpty) {
      final gone = [..._cameraRemovals];
      _cameraRemovals.clear();
      for (final sc in gone) {
        if (_closed) return;
        if (sc.active) _checkCamera(sc);
      }
    }
    if (_cameraLayerAdds.isEmpty) return;
    final due = [..._cameraLayerAdds];
    _cameraLayerAdds.clear();
    for (final sc in due) {
      if (_closed) return;
      if (sc.active) _cameraCallbacks(sc);
    }
  }

  /// One key callback: an engine one is called; a Lua one runs as a new
  /// thread with the key Symbol and the value re-read from [set] now.
  void runKeyCallback(PropSet set, int key, Object fn) {
    if (fn is EngineKeyCallback) return fn(set, key);
    final v = set.get(key);
    // The start pushes the arguments onto the thread's stack before any Lua
    // runs, which leaves the list free for a callback that the thread runs.
    final args = _keyCallbackArgs
      ..[0] = lua.objects.symbols.push(key)
      ..[1] = v == null ? null : lua.objects.pushTyped(v.type, v.value);
    lua.sm.start(fn, args);
    args
      ..[0] = null
      ..[1] = null;
  }
}

/// [GameSessionFrame.tick]'s scratch, one tick at a time (a library's, as
/// an extension's tear-off would make a closure per use).
final _animsScratch = KeptList<Controller>();
final _walkersScratch = KeptList<WalkAnimator>();
final _moversScratch = KeptList<PathMover>();
final _keyCallbackArgs = List<Object?>.filled(2, null);

/// Copies of the values of the lists and maps that the tick's walks change.
/// Each walk takes the room above the copies of the walks that run it and
/// gives it back at its end.
final _walkCopy = KeptList<Object?>();

void _copyValue(Object? _, Object? value) => _walkCopy.add(value);

void _addWalker(GameAgent _, WalkAnimator wa) {
  if (wa.agent.alive) _walkersScratch.add(wa..syncLoco());
}

void _addMover(GameAgent _, PathMover pm) => _moversScratch.add(pm);
