part of 'session.dart';

extension GameSessionState on GameSession {
  /// A snapshot of the session's own state, between frames. The runtime,
  /// dialogs, scenes, Lua state and subsystems are written through the
  /// references; caches of the slice's files and memos are left out.
  void snapWrite(SnapWriter w) {
    if (phase.isNotEmpty) throw SnapError('a snapshot inside a frame');
    final cursorNow = cursor, host = hostCursor, reset = _resetRequest;
    w
      ..ref(runtime)
      ..ref(dlg)
      ..ref(scenes)
      ..ref(subtitles)
      ..ref(lua)
      ..ref(rng)
      ..ref(padPoll)
      ..boolean(godMode)
      ..boolean(_godWasOn)
      ..boolean(identical(_godLua, lua))
      ..value(identical(_godLua, lua) ? _godFn : null)
      ..int_(renderQuality)
      ..value(renderQualityPin)
      ..boolean(focused)
      ..f64(cursorNow.x)
      ..f64(cursorNow.y)
      ..boolean(host != null);
    if (host != null) {
      w
        ..f64(host.x)
        ..f64(host.y);
    }
    w
      ..boolean(cursorHidden)
      ..ref(cursorProps)
      ..ref(rollover)
      ..iter(keysDown, w.int_)
      ..ref(_pad)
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
      ..map(renderFeatureMap, w.str, w.boolean)
      ..map(apiCalls, w.str, w.int_)
      ..int_(saveDepth)
      ..str(saveFinished)
      ..int_(deviceWidth)
      ..int_(deviceHeight)
      ..f64(renderAspect)
      ..boolean(forceAspect)
      ..doubles(_frameTimes)
      ..str(language)
      ..ref(snapResourceSets)
      ..ref(snapPrefs)
      ..strs(visibilityChanged)
      ..strs(preloadRequests)
      ..strs(musicDrift)
      ..map(bundles, w.str, (m) {
        // As the store loaded it (every entry the same unchanged set): the
        // reader's own.
        final pristine =
            m.entries.every(
              (e) => !e.value.snapDirty && e.value.snapOrigin != null,
            ) &&
            m.isNotEmpty &&
            m.length == (_storeBundleSizes[m] ?? -1);
        w.boolean(pristine);
        if (!pristine) w.map(m, w.str, w.ref);
      })
      ..map(saveGames, w.str, w.ref)
      ..map(resourceLocations, w.str, w.str)
      ..map(bundleChildren, w.str, w.strs)
      ..str(currentScript)
      ..strOrNull(_loadRequest)
      ..list(pendingLocations, w.ref)
      ..strs(noSaveSets)
      ..boolean(reset != null);
    if (reset != null) {
      w
        ..str(reset.$1)
        ..ints(reset.$2);
    }
    w
      ..boolean(_closed)
      ..boolean(postUpdate)
      ..int_(renderDelay)
      ..f64(renderDelayTime)
      ..list(animations, w.ref)
      ..strs(_missingChores)
      ..map(_lastCamera, w.ref, w.ref)
      ..map(_lastCalledCamera, w.ref, w.ref)
      ..map(_layerHeld, w.ref, w.boolean)
      ..boolean(rendered)
      ..boolean(_filesMade != null)
      ..strs(registeredFiles)
      ..strs(createdResources)
      ..strs(_missingAttach)
      ..boolean(walkPrioritiesVer2)
      ..strOrNull(sliceEnded)
      ..ref(snapInput)
      ..ref(snapStyle)
      ..ref(snapEvents);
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
    same(r.ref<LuaRng>(), rng, 'the engine RNG');
    same(r.ref<PadPoll>(), padPoll, 'the pad poll');
    godMode = r.boolean();
    _godWasOn = r.boolean();
    final godIsLua = r.boolean();
    final godFn = r.value();
    _godLua = godIsLua ? lua : null;
    _godFn = godIsLua ? godFn : null;
    renderQuality = r.int_();
    renderQualityPin = r.value() as num?;
    focused = r.boolean();
    cursor = (x: r.f64(), y: r.f64());
    hostCursor = r.boolean() ? (x: r.f64(), y: r.f64()) : null;
    cursorHidden = r.boolean();
    cursorProps = r.ref<PropSet?>();
    rollover = r.ref<GameAgent?>();
    r.setInto(keysDown, r.int_);
    _pad = r.ref<PadState?>();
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
    r.mapInto(renderFeatureMap, r.str, r.boolean);
    final calls = r.map(r.str, r.int_);
    calls.forEach((k, v) => apiCalls[k] = v);
    saveDepth = r.int_();
    saveFinished = r.str();
    deviceWidth = r.int_();
    deviceHeight = r.int_();
    renderAspect = r.f64();
    forceAspect = r.boolean();
    r.listInto(_frameTimes, r.f64);
    language = r.str();
    final sets = r.ref<ResourceSets?>();
    if (sets != null) same(sets, resourceSets, 'the resource sets');
    final prefsSet = r.ref<PropSet?>();
    if (prefsSet != null) same(prefsSet, prefs, 'the prefs');
    r.setInto(visibilityChanged, r.str);
    r.listInto(preloadRequests, r.str);
    r.setInto(musicDrift, r.str);
    final freshBundles = Map.of(bundles);
    bundles.clear();
    for (var i = r.uint(); i > 0; i--) {
      final name = r.str();
      if (r.boolean()) {
        bundles[name] =
            freshBundles[name] ?? (throw SnapError('no store bundle $name'));
      } else {
        bundles[name] = r.map(r.str, r.ref<PropSet>);
      }
    }
    r.mapInto(saveGames, r.str, r.ref<SaveGame>);
    r.mapInto(resourceLocations, r.str, r.str);
    r.mapInto(bundleChildren, r.str, () => r.strs().toSet());
    currentScript = r.str();
    _loadRequest = r.strOrNull();
    r.listInto(pendingLocations, r.ref<SavedLocation>);
    r.setInto(noSaveSets, r.str);
    _resetRequest = r.boolean() ? (r.str(), r.ints()) : null;
    _closed = r.boolean();
    postUpdate = r.boolean();
    renderDelay = r.int_();
    renderDelayTime = r.f64();
    r.listInto(animations, r.ref<Controller>);
    r.setInto(_missingChores, r.str);
    r.mapInto(_lastCamera, r.ref<GameScene>, r.ref<GameAgent?>);
    r.mapInto(_lastCalledCamera, r.ref<GameScene>, r.ref<GameAgent?>);
    r.mapInto(_layerHeld, r.ref<GameScene>, r.boolean);
    rendered = r.boolean();
    if (r.boolean()) _files;
    final added = r.strs();
    registeredFiles.clear();
    for (final f in added) {
      _files[symbolOfLua(f)] = f;
      registeredFiles.add(f);
    }
    r.setInto(createdResources, r.str);
    r.setInto(_missingAttach, r.str);
    walkPrioritiesVer2 = r.boolean();
    sliceEnded = r.strOrNull();
    final input = r.ref<InputMappers?>();
    if (input != null) same(input, this.input, 'the input maps');
    final style = r.ref<StyleSystem?>();
    if (style != null) same(style, this.style, 'the style system');
    final events = r.ref<EventLogger?>();
    if (events != null) same(events, this.events, 'the event logger');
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
      for (final f
          in Directory('${slice.root}/json/wbox').existsSync()
              ? Directory(
                  '${slice.root}/json/wbox',
                ).listSync().whereType<File>()
              : const <File>[])
        f.uri.pathSegments.last.toLowerCase(): f,
    };
    final f = files['$key.json'];
    final wb = f == null
        ? null
        : WalkBoxes.load(
            (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map,
          );
    if (wb == null) throw SnapError('walk boxes $key don\'t load');
    return wb;
  }
}
