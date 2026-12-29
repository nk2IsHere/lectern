part of 'session.dart';

extension GameSessionState on GameSession {
  /// A snapshot of the session's own state, between frames. The runtime,
  /// dialogs, scenes, Lua state and subsystems are written through the
  /// references; caches of the slice's files and memos are left out.
  void snapWrite(SnapWriter w) {
    if (phase.isNotEmpty) throw SnapError('a snapshot inside a frame');
    final cursorNow = controls.cursor,
        host = controls.hostCursor,
        reset = _resetRequest;
    w
      ..ref(runtime)
      ..ref(dlg)
      ..ref(scenes)
      ..ref(subtitles)
      ..ref(lua)
      ..ref(rng)
      ..ref(engineRng)
      ..ref(controls.padPoll)
      ..boolean(godMode)
      ..boolean(_godWasOn)
      ..boolean(identical(_godLua, lua))
      ..value(identical(_godLua, lua) ? _godFn : null)
      ..int_(display.renderQuality)
      ..value(display.renderQualityPin)
      ..boolean(controls.focused)
      ..f64(cursorNow.x)
      ..f64(cursorNow.y)
      ..boolean(host != null);
    if (host != null) {
      w
        ..f64(host.x)
        ..f64(host.y);
    }
    w
      ..boolean(controls.cursorHidden)
      ..ref(controls.cursorProps)
      ..ref(controls.rollover)
      ..iter(controls.keysDown, w.int_)
      ..ref(controls._pad)
      ..map(_walkBoxes, w.str, (wb) {
        w.boolean(wb != null);
        if (wb != null) wb.snapWrite(w);
      })
      ..map(pathMovers, w.ref, w.ref)
      ..values(periodics)
      ..map(walkAnimators, w.ref, w.ref)
      ..list(triggers, w.ref)
      ..int_(placeStamp)
      ..map(navCams, w.ref, w.ref)
      ..map(texts, w.ref, w.ref)
      ..map(_textureOverrides, w.ref, w.ref)
      ..int_(textureOverrideVersion)
      ..int_(frame)
      ..f64(dt)
      ..f64(clock)
      ..strOrNull(_pendingScript)
      ..boolean(_pendingLoaded)
      ..str(gameName)
      ..value(physicsWorld)
      ..intOrNull(sessionIdValue)
      ..map(display.renderFeatureMap, w.str, w.boolean)
      ..map(apiCalls, w.str, w.int_)
      ..int_(saveDepth)
      ..str(saveFinished)
      ..int_(display.deviceWidth)
      ..int_(display.deviceHeight)
      ..f64(display.renderAspect)
      ..boolean(display.forceAspect)
      ..doubles(_frameTimes)
      ..str(language)
      ..ref(snapResourceSets)
      ..ref(snapPrefs)
      ..strs(visibilityChanged)
      ..strs(preloadRequests)
      ..strs(musicDrift)
      ..map(resources.bundles, w.str, (m) {
        // As the store loaded it (every entry the same unchanged set): the
        // reader's own.
        final pristine =
            m.entries.every(
              (e) => !e.value.snapDirty && e.value.snapOrigin != null,
            ) &&
            m.isNotEmpty &&
            m.length == (resources._storeBundleSizes[m] ?? -1);
        w.boolean(pristine);
        if (!pristine) w.map(m, w.str, w.ref);
      })
      ..map(resources.saveGames, w.str, w.ref)
      ..map(resources.resourceLocations, w.str, w.str)
      ..map(resources.bundleChildren, w.str, w.strs)
      ..str(currentScript)
      ..strOrNull(_loadRequest)
      ..list(resources.pendingLocations, w.ref)
      ..strs(resources.noSaveSets)
      ..boolean(reset != null);
    if (reset != null) {
      w
        ..str(reset.$1)
        ..ints(reset.$2);
    }
    w
      ..boolean(_closed)
      ..boolean(postUpdate)
      ..int_(render.delay)
      ..f64(render.delayTime);
    if (slice.quickCuts) {
      w
        ..boolean(render.quick)
        ..boolean(render.sameScene)
        ..f64(render.waited)
        ..int_(render.asked);
    }
    w
      ..list(animations, w.ref)
      ..strs(_missingChores)
      ..map(_lastCamera, w.ref, w.ref)
      ..map(_lastCalledCamera, w.ref, w.ref)
      // A slot of the snapshot format that no state fills or reads.
      ..map(const <GameScene, bool>{}, w.ref, w.boolean)
      ..boolean(render.drawn)
      ..boolean(resources._filesMade != null)
      ..strs(resources.registeredFiles)
      ..strs(resources.createdResources)
      ..strs(_missingAttach)
      ..boolean(walkPrioritiesVer2)
      ..strOrNull(sliceEnded)
      ..ref(snapInput)
      ..ref(snapStyle)
      ..ref(snapEvents);
    // The engine parts only some exes have, each where its rule or binding
    // is (none of them on GameApp.exe's), in a fixed order.
    final rules = runtime.engine.rules, api = lua.api;
    if (api.isBound('SceneSetAgentPriorities')) {
      w.map(agentPriority, w.str, w.int_);
    }
    if (rules.blendGraphWalkers) {
      w
        ..iter(running, w.ref)
        ..boolean(freewalk);
    }
    if (api.isBound('AgentEnableMover')) w.strs(disabledMovers);
    if (rules.mapperNotesPressed) w.iter(input.pressedCodes, w.int_);
    if (api.isBound('RenderEnlighten')) enlightenOf(this).snapWrite(w);
    drawnAgents?.snapWrite(w);
    if (api.isBound('OverlayShow')) screenOverlays.snapWrite(w);
    if (rules.cameraLayerAtNextFlush) {
      w.map(_lastLayerCamera, w.ref, w.ref);
    }
  }

  void snapRead(SnapReader r) {
    void same(Object? got, Object want, String what) {
      if (!identical(got, want)) throw SnapError('$what is not the fresh one');
    }

    same(r.ref<Runtime>(), runtime, 'the runtime');
    same(r.ref<DlgManager>(), dlg, 'the dialog manager');
    same(r.ref<SceneManager>(), scenes, 'the scene manager');
    same(r.ref<SubtitleManager>(), subtitles, 'the subtitles');
    same(r.ref<LuaContext>(), lua, 'the Lua state');
    same(r.ref<LuaRng>(), rng, 'the Lua generator');
    same(r.ref<LuaRng>(), engineRng, 'the engine generator');
    same(r.ref<PadPoll>(), controls.padPoll, 'the pad poll');
    godMode = r.boolean();
    _godWasOn = r.boolean();
    final godIsLua = r.boolean();
    final godFn = r.value();
    _godLua = godIsLua ? lua : null;
    _godFn = godIsLua ? godFn : null;
    display.renderQuality = r.int_();
    display.renderQualityPin = r.value() as num?;
    controls.focused = r.boolean();
    controls.cursor = (x: r.f64(), y: r.f64());
    controls.hostCursor = r.boolean() ? (x: r.f64(), y: r.f64()) : null;
    controls.cursorHidden = r.boolean();
    controls.cursorProps = r.ref<PropSet?>();
    controls.rollover = r.ref<GameAgent?>();
    r.setInto(controls.keysDown, r.int_);
    controls._pad = r.ref<PadState?>();
    _walkBoxes.clear();
    for (var i = r.uint(); i > 0; i--) {
      final key = r.str();
      _walkBoxes[key] = r.boolean()
          ? (_snapLoadWalkBoxes(key)..snapRead(r))
          : null;
    }
    r.mapInto(pathMovers, r.ref<GameAgent>, r.ref<PathMover>);
    r.listInto(periodics, r.ref<bool Function()>);
    r.mapInto(walkAnimators, r.ref<GameAgent>, r.ref<WalkAnimator>);
    r.listInto(triggers, r.ref<Trigger>);
    placeStamp = r.int_();
    r.mapInto(navCams, r.ref<GameAgent>, r.ref<NavCam>);
    r.mapInto(texts, r.ref<GameAgent>, r.ref<AgentText>);
    r.mapInto(_textureOverrides, r.ref<GameAgent>, r.ref<TextureOverrides>);
    textureOverrideVersion = r.int_();
    frame = r.int_();
    dt = r.f64();
    clock = r.f64();
    _pendingScript = r.strOrNull();
    _pendingLoaded = r.boolean();
    gameName = r.str();
    physicsWorld = r.value();
    sessionIdValue = r.intOrNull();
    r.mapInto(display.renderFeatureMap, r.str, r.boolean);
    final calls = r.map(r.str, r.int_);
    calls.forEach((k, v) => apiCalls[k] = v);
    saveDepth = r.int_();
    saveFinished = r.str();
    display.deviceWidth = r.int_();
    display.deviceHeight = r.int_();
    display.renderAspect = r.f64();
    display.forceAspect = r.boolean();
    r.listInto(_frameTimes, r.f64);
    language = r.str();
    final sets = r.ref<ResourceSets?>();
    if (sets != null) same(sets, resourceSets, 'the resource sets');
    final prefsSet = r.ref<PropSet?>();
    if (prefsSet != null) same(prefsSet, prefs, 'the prefs');
    r.setInto(visibilityChanged, r.str);
    r.listInto(preloadRequests, r.str);
    r.setInto(musicDrift, r.str);
    final freshBundles = Map.of(resources.bundles);
    resources.bundles.clear();
    for (var i = r.uint(); i > 0; i--) {
      final name = r.str();
      if (r.boolean()) {
        resources.bundles[name] =
            freshBundles[name] ?? (throw SnapError('no store bundle $name'));
      } else {
        resources.bundles[name] = r.map(r.str, r.ref<PropSet>);
      }
    }
    r.mapInto(resources.saveGames, r.str, r.ref<SaveGame>);
    r.mapInto(resources.resourceLocations, r.str, r.str);
    r.mapInto(resources.bundleChildren, r.str, () => r.strs().toSet());
    currentScript = r.str();
    _loadRequest = r.strOrNull();
    r.listInto(resources.pendingLocations, r.ref<SavedLocation>);
    r.setInto(resources.noSaveSets, r.str);
    _resetRequest = r.boolean() ? (r.str(), r.ints()) : null;
    _closed = r.boolean();
    postUpdate = r.boolean();
    render.delay = r.int_();
    render.delayTime = r.f64();
    quickCuts = slice.quickCuts;
    if (slice.quickCuts) {
      render
        ..quick = r.boolean()
        ..sameScene = r.boolean()
        ..waited = r.f64()
        ..asked = r.int_()
        // Some milliseconds at most, which no snapshot holds.
        ..ahead = 0;
    }
    r.listInto(animations, r.ref<Controller>);
    r.setInto(_missingChores, r.str);
    r.mapInto(_lastCamera, r.ref<GameScene>, r.ref<GameAgent?>);
    r.mapInto(_lastCalledCamera, r.ref<GameScene>, r.ref<GameAgent?>);
    r.mapInto(<GameScene, bool>{}, r.ref<GameScene>, r.boolean);
    render.drawn = r.boolean();
    if (r.boolean()) _files;
    final added = r.strs();
    resources.registeredFiles.clear();
    for (final f in added) {
      _files[symbolOfLua(f)] = f;
      resources.registeredFiles.add(f);
    }
    r.setInto(resources.createdResources, r.str);
    r.setInto(_missingAttach, r.str);
    walkPrioritiesVer2 = r.boolean();
    sliceEnded = r.strOrNull();
    final input = r.ref<InputMappers?>();
    if (input != null) same(input, this.input, 'the input maps');
    final style = r.ref<StyleSystem?>();
    if (style != null) same(style, this.style, 'the style system');
    final events = r.ref<EventLogger?>();
    if (events != null) same(events, this.events, 'the event logger');
    final rules = runtime.engine.rules, api = lua.api;
    if (api.isBound('SceneSetAgentPriorities')) {
      r.mapInto(agentPriority, r.str, r.int_);
    }
    if (rules.blendGraphWalkers) {
      r.setInto(running, r.ref<GameAgent>);
      freewalk = r.boolean();
    }
    if (api.isBound('AgentEnableMover')) {
      r.setInto(disabledMovers, r.str);
    }
    if (rules.mapperNotesPressed) r.setInto(this.input.pressedCodes, r.int_);
    if (api.isBound('RenderEnlighten')) enlightenOf(this).snapRead(r);
    drawnAgents?.snapRead(r);
    if (api.isBound('OverlayShow')) screenOverlays.snapRead(r);
    if (rules.cameraLayerAtNextFlush) {
      r.mapInto(_lastLayerCamera, r.ref<GameScene>, r.ref<GameAgent?>);
    }
    _choreLayers.clear();
    _choreCameraMemo.clear();
  }

  /// The weak tables (Expandos) of the session, written after the rest of
  /// the snapshot: only the entries whose keys it holds.
  void snapWriteWeak(SnapWriter w) {
    w.traceMark('weak embeddedSets');
    embeddedSets.snapWrite(w, w.ref);
    w.traceMark('weak choreOf');
    choreOf.snapWrite(w, w.str);
    w.traceMark('weak playedOn');
    _playedOn.snapWrite(w, (v) => w.list(v, w.ref));
    w.traceMark('weak cameraPushed');
    _cameraPushed.snapWrite(w, w.boolean);
  }

  void snapReadWeak(SnapReader r) {
    embeddedSets.snapRead(r, r.ref<PropSet>);
    choreOf.snapRead(r, r.str);
    _playedOn.snapRead(r, () => r.list(r.ref<GameAgent>));
    _cameraPushed.snapRead(r, r.boolean);
  }

  /// [key]'s walk boxes loaded as [walkBoxesNamed] loads them (no warning:
  /// the snapshot holds only boxes that loaded).
  WalkBoxes _snapLoadWalkBoxes(String key) {
    final files = _wboxFiles ??= {
      for (final f in sliceFiles(slice.root, 'json/wbox'))
        f.baseName.toLowerCase(): f,
    };
    final f = files['$key.json'];
    final wb = f == null
        ? null
        : WalkBoxes.load(
            (jsonDecode(f.readAsString()) as Map)['root'] as Map,
            single: runtime.engine.rules.walkBoxesSingle,
          );
    if (wb == null) throw SnapError('walk boxes $key don\'t load');
    return wb;
  }
}
