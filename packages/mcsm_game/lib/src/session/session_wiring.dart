part of 'session.dart';

// The constructor's wiring: the runtime, the dialog manager, the scenes
// and the callbacks that tie chores, dialogs and attachments to the session.
extension _GameSessionWiring on GameSession {
  void _wire(String slicePath, bool preload) {
    luaHost = SliceLuaHost(slicePath, log: log, time: time, clock: () => clock);
    // The extensions' states, before the first Lua state binds them.
    extensions = SessionExtensions.attach(this, slicePath);
    engineNames = slice.engineApi;
    runtime = Runtime(slice, nodes: _SessionNodes(this))
      ..camera.logChanges = false;
    // The season's exe's engine rules.
    runtime.engine.rules = season.engineRules;
    if (poseWorkers > 0) {
      unawaited(runtime.engine.poses.startWorkers(poseWorkers));
    }
    runtime.props.snapWritesValue = _holdsEmbeddedValue;
    // Attachment targets are the live scenes' agents (AgentDuplicate's too).
    runtime.world.agentExists = (a) => scenes.findAgent(a) != null;
    slice.onLeftOut = log;
    // Names resolve to the live agents ([SliceIndex.liveAgent]): the world's
    // Location Info scan re-reads every agent only when they change.
    runtime.liveVersion = () => scenes.liveVersion;
    // The Mover's dtS: the frame dt × the agent's scene time scale (see
    // formats/telltale/chore-values.md, "The Mover").
    runtime.world.timeScaleOf = (a) =>
        scenes.findAgent(a)?.scene.timeScale ?? 1;
    // The procedural look-ats aim from the world model; "cam" is the bottom
    // scene's camera (see formats/telltale/chore-mixing.md, "Settings").
    runtime.solveLookAtsFromWorld(() => scenes.bottomScene?.camera?.name);
    dialogs = DialogLibrary(slicePath);
    // The save store, before anything reads it.
    store?.load(this);
    // The window sizes in the prefs are the device's.
    _writeDevicePrefs();
    // Preloading: chores and clips parse on worker isolates
    // ahead of use, fed by DlgPreload, played chores' contents and a warm
    // of the slice's dialogs. Opt-in: headless runs load as before.
    if (preload) {
      slice.jobs = JobPool(
        workers: _preloadWorkers,
        backgroundWorkers: 1,
        stepWorkers: _stepWorkers,
        onStats: (st) => onJobStats?.call(st),
        onWarning: log,
      );
      // No background warm in play (budget 0): one parser's garbage alone
      // costs more frame time through the shared GC than its loads save;
      // S1's own preload signals cover what play needs (measured: far fewer
      // gaps over 33 ms). The warm is for a future loading screen.
      final p = preloader = Preloader(slice, () => dialogs.all, budgetBytes: 0);
      // The upcoming needs from the episode's preload schedule.
      if (PreloadSchedule.read(slice.root) case final s?) {
        scheduler = PreloadScheduler(s);
      }
      materialRuntime?.warmRigs();
      // Children keep their parent's priority: a warm stays background.
      slice.onPrefetched = (kind, name, chore, priority) {
        // What a lookahead-only chore chains can be freed with it.
        if (chore != null) {
          p.chore(chore, priority: priority, pin: p.pinned(name));
        }
      };
    }
    dlg =
        DlgManager(
            SessionFlowHost(this),
            dialogNodeItems: season.engineRules.dialogNodeItems,
          )
          ..onNodeEventBegin = (id) {
            events
              ..begin()
              ..add(GameSession._executingDialogNode, LoggedValue.symbol(id));
          }
          ..onNodeEventEnd = () => events.end(frame: frame);
    dlg
      ..onStartBegan.add(sceneEnd.startBegan)
      ..onExchangePlayed.add(sceneEnd.exchangePlayed)
      // The run's files that are still to come (the preload schedule).
      ..onStartBegan.add(
        (d, n, _) => scheduler?.node(d.dlog, n.id, clock, NeedSource.dialog),
      )
      ..onExchangePlayed.add(
        (d, n, _, _, {required last}) =>
            scheduler?.node(d.dlog, n.id, clock, NeedSource.dialog),
      );
    // Chores' enabled rules (`Chore Resource- Enabled Rule`,
    // `mAgentEnabledRule`) test as the dialog rules do (see
    // formats/telltale/chore.md, "Runtime basics", enabled rules).
    final enabledRules = Expando<FlowRule>('chore enabled rule');
    // CreateAgents' `.scene` / audio-interface fallback reads the bottom
    // scene when a chore plays (see formats/telltale/chore.md, "Runtime
    // basics").
    runtime.engine.bottomScene = () => scenes.bottomScene?.name;
    runtime.engine.ruleTest = (m) =>
        dlg.rules.test(enabledRules[m] ??= FlowRule.fromMirror(m));
    // The event log's player choices (the D1 format): Choices nodes with an
    // input choice; the default is the one keyed "Choice - Default".
    dlg.onChoicesRegistered.add((id, reg) {
      if (!reg.choices.any((c) => c.conditions.hasInput)) return;
      runtime.log.add(runtime.time, 'choices', {
        'instance': id,
        'choices': [
          for (final (i, c) in reg.choices.indexed)
            {
              'index': i,
              'lineId': _displayTextId(c),
              'text': switch (_displayTextId(c)) {
                final int t => slice.lineById(t)?.text,
                null => null,
              },
              if (_isDefault(c.child)) 'default': true,
            },
        ],
      });
    });
    dlg.onChoiceTaken.add((id, reg, i) {
      if (!reg.choices.any((c) => c.conditions.hasInput)) return;
      runtime.log.add(runtime.time, 'choice', {
        'instance': id,
        'index': i,
        if (_isDefault(reg.choices[i].child)) 'default': true,
      });
    });
    subtitles = SubtitleManager(
      slice,
      (fn, id) => lua.sm.start(fn, [id.toDouble()]),
      dialogInstance: () => dlg.lastExchangeInstance ?? -1,
    );
    // AddAnimation: for a transient "Scene: Location Info" value it
    // registers, the agent's runtime props R first take the agent's current
    // placement (R's own attachment with the node's local transform). So
    // when the chore goes and the held E key leaves, the node is put back
    // where it was at the play, unless something wrote R since (see
    // formats/telltale/engine-api/properties.md, "A transient Location Info
    // value first captures the agent's placement into R") [ORACLE ep101
    // WildernessTile env_wildernessTile_cs_portalRoom_1].
    runtime.chorePlayed.add((_, inst) {
      void visit(ChoreInst i) {
        for (final ai in i.agents) {
          final keys = runtime.engine.transientKeysOf(ai);
          if (keys.contains('Scene: Location Info') ||
              keys.contains(GameSession._locationKeyHex)) {
            _captureLocation(ai.sceneAgent);
          }
          for (final rb in ai.bindings) {
            if (rb.nested case final n?) visit(n);
          }
        }
      }

      visit(inst);
    });
    quickCuts = slice.quickCuts;
    // Every root chore names its chore for ControllerGetChore, the engine's
    // own plays too.
    runtime.chorePlayed.add((file, inst) => choreOf[inst.controller] ??= file);
    // The agents each chore (and nested chore) found when it was played; an
    // agent's own chore found its own scene's, so a preloaded scene's sky
    // idle lives on when the scene it was loaded under closes and takes its
    // same-named sky agents with it.
    runtime.chorePlayed.add((_, inst) {
      void visit(ChoreInst i) {
        _playedOn[i.controller] = [
          for (final ai in i.agents)
            ?scenes.findAgentIn(ai.sceneAgent, i.scene),
        ];
        for (final ai in i.agents) {
          for (final rb in ai.bindings) {
            if (rb.nested case final n?) visit(n);
          }
        }
      }

      visit(inst);
    });
    runtime.chorePlayed.add((_, inst) => subtitles.chorePlayed(inst));
    runtime.chorePlayed.add((_, inst) => style.chorePlayed(inst));
    // ChoreAgentInst at play: an agent with an absoluteNode mixer marks its
    // WalkAnimator chore-moved; the WalkAnimator's update clears it, so only
    // the play frame's jump is masked and the chore's blocking then drives
    // the walk clip as measured motion. The same hook runs again when a
    // stopped chore is resumed (see formats/telltale/engine-api/
    // properties.md, "The resume re-applies ChoreAgent attachments").
    runtime.chorePlayed.add((_, inst) => _markChoreMoved(inst));
    runtime.engine.rootResumed.add(_markChoreMoved);
    // A chore with an agent instance on a scene's agent adds that scene's
    // "Chore" camera layer when it is played (a new layer or another
    // reference to it); the add fires the scene agent's "Active Camera" key
    // callbacks, which run the scene's camera-change callbacks with the
    // current camera, unchanged or not. CameraLens.lua's RenderDelay(1) then
    // keeps the use frame of a free-walk use from being drawn (see
    // formats/telltale/engine-api/scenes.md, "The Chore camera layer")
    // [ORACLE ep101 treehouse chest].
    // A removed chore with a scene's agent: the scene's camera is checked
    // at the next callback flush (session_frame.dart).
    runtime.engine.rootRemoved.add((inst) {
      if (!runtime.engine.rules.cameraLayerAtNextFlush) return;
      for (final sc in scenes.active) {
        if (GameSession._bindsAgent(inst, sc.name.toLowerCase(), 0)) {
          _cameraRemovals.add(sc);
        }
      }
    });
    // The removal that takes a scene's "Chore" layer's last reference
    // skips the render of the frame it happens in, however late in the
    // frame and whatever camera the layer held (the skip counter =
    // max(1, …)): Jesse's hit reaction in Ride B's snow golem fight names
    // audio.scene, so its end leaves one frame undrawn and the golem's
    // skeleton unmixed (formats/telltale/engine-api/scenes.md, "The Chore
    // camera layer") [ORACLE2 ep202 Ride B].
    runtime.engine.rootRemoved.add((inst) {
      if (render.ownCamera) return;
      for (final sc in scenes.active) {
        final scene = sc.name.toLowerCase();
        if ((inst.data.hasAgentNamed(scene, maxDepth: 8) ||
                GameSession._bindsAgent(inst, scene, 0)) &&
            !choreLayer(sc)) {
          render.hold(1);
        }
      }
    });
    runtime.chorePlayed.add((_, inst) {
      for (final sc in [...scenes.active]) {
        final scene = sc.name.toLowerCase();
        if (GameSession._bindsAgent(inst, scene, 0)) {
          // Another playing chore's reference keeps the layer: no add, no
          // callbacks (the hub's `cs_noOffense_8` played while
          // `bg_radarRambles_1` holds the scene agent runs none) [ORACLE2
          // ep202 Wonderland Hub].
          if (runtime.engine.rules.cameraLayerAtNextFlush &&
              runtime.engine.playing.any(
                (i) =>
                    !identical(i, inst) &&
                    i.controller.playing &&
                    GameSession._bindsAgent(i, scene, 0),
              )) {
            continue;
          }
          if (runtime.engine.rules.cameraLayerAtNextFlush) {
            // Minecraft2.exe runs them at the next callback flush, so a
            // camera idle a change callback plays (Camera.lua's SetCamIdle)
            // is not called back from inside its own play (same section).
            _cameraLayerAdds.add(sc);
          } else {
            _cameraCallbacks(sc);
          }
        }
      }
    });
    // AddAnimation per found chore agent in chore order: the first one
    // binds an unbound root to its scene (see formats/telltale/engine-api/
    // scenes.md, "Start, end, kill and stop"). Found
    // after the remap: a menu's clone chore follows the clone's scene, not
    // the template scene's (the pause menu's list buttons).
    runtime.chorePlayed.add((_, inst) {
      final root = inst.controller.root;
      if (root.sceneClock != null) return;
      for (final ai in inst.agents) {
        final a = scenes.findAgent(ai.sceneAgent);
        if (a == null || !a.alive) continue;
        root.sceneClock = a.scene;
        return;
      }
    });
    // Last, and best-effort: a played chore's contents are preloaded.
    if (preloader case final p?) {
      runtime.chorePlayed.add((_, inst) => p.chore(inst.data));
      // The outcomes a choice didn't take are freed again.
      dlg.onChoiceTaken.add(
        (id, reg, i) => p.choiceTaken(id, reg.dlg, [
          for (final c in reg.choices) c.child,
        ], i),
      );
      // A Logic node that names a node of its dialog (a death or QTE
      // outcome the scripts run by name later) preloads that node.
      dlg.onLogicRan.add(p.logicRan);
    }
    runtime.engine.events.listen(subtitles.onEvent);
    // A chore's attachment writes the agent's Location Info, whose engine
    // callback re-parents the node and sets its local transform (see
    // formats/telltale/scene.md, "One attach channel").
    runtime.engine.attachments.listen((e) {
      final a = scenes.findAgent(e.agent);
      if (a == null) return;
      final info = e.info;
      final p = info.attached ? scenes.findAgent(info.agent) : null;
      a
        ..attachTo(
          p,
          node: info.node == LocationInfo.rootNode
              ? 0
              : int.parse(info.node.substring(0, 8), radix: 16) << 32 |
                    int.parse(info.node.substring(8), radix: 16),
        )
        ..position = [...info.translation]
        ..rotation = [...info.rotation];
      runtime.world.noteLocation(a.name, info);
    });
    scenes = SceneManager(slice, this);
    // Scenes order their agents by `SceneSetAgentPriorities`, whose setters
    // only Minecraft2.exe's scripts call (formats/s2/bindings.md "On the
    // treasure room's path"). A scene without a call keeps 1000.
    scenes.agentPriorityOf = (s) => agentPriority[s.nameLower] ?? 1000;
    scenes.attachInOwnScene = runtime.engine.rules.attachesInOwnScene;
    // Agents are (name, scene): a name resolves to the live
    // agent's own entry first.
    slice.liveAgent = (k) => scenes.findAgentByKey(k)?.data;
    // The scenes report each change, so names may be cached per epoch.
    slice.liveAgentReportsChanges = true;
    scenes.onLiveChanged = slice.liveAgentsChanged;
    lua = _newLua();
    // What construction made (the user store's bundles among the named
    // sets' children): a snapshot's reader makes the same.
    runtime.props.snapMarkBase();
  }

  /// True for [v] when it or a container in it is the value of an embedded
  /// set ([GameSession.embeddedSets]).
  bool _holdsEmbeddedValue(Object v) => switch (v) {
    final Map<Object?, Object?> m =>
      embeddedSets[m] != null ||
          m.values.any((e) => e != null && _holdsEmbeddedValue(e)),
    final List<Object?> l => l.any((e) => e != null && _holdsEmbeddedValue(e)),
    _ => false,
  };
}

extension GameSessionCuts on GameSession {
  /// Lets the game's new shots show at once or not ([SliceIndex.quickCuts]).
  /// It does nothing without the mod Original Game Fixes.
  set quickCuts(bool on) {
    slice.quickCuts = on && slice.fixes;
    render.lateSwitch = slice.quickCuts ? _lateSwitch : null;
  }

  /// The game seconds until the next cut within [within] seconds of the playing
  /// chores that have the camera, and of those that they nest
  /// ([ChoreData.cuts]). Infinity without one and without quick cuts.
  double toNextCut(double within) {
    var least = double.infinity;
    if (!slice.quickCuts) return least;
    for (final i in runtime.engine.playing) {
      final now = i.controller.time;
      final cut = _cutIn(i, now, now + within, within);
      if (cut < least && _hasCamera(i)) least = cut;
    }
    return least;
  }

  // alloc-cold: at a camera cut with quick cuts.
  bool _hasCamera(ChoreInst i) {
    final scene = scenes.bottomScene?.name.toLowerCase();
    return scene != null && GameSession._bindsAgent(i, scene, 0);
  }

  /// The seconds until the next cut of [i] or of a chore that it nests, whose
  /// clock goes from [now] to [end] in [time] seconds.
  static double _cutIn(ChoreInst i, double now, double end, double time) {
    var least = double.infinity;
    if (end <= now) return least;
    final cuts = i.data.cuts;
    for (var k = 0; k < cuts.length && cuts[k] <= end; k++) {
      // The chore begins with the cut at 0.
      if (cuts[k] <= now || cuts[k] == 0) continue;
      least = time * (cuts[k] - now) / (end - now);
      break;
    }
    final agents = i.agents;
    for (var a = 0; a < agents.length; a++) {
      final bindings = agents[a].bindings;
      for (var b = 0; b < bindings.length; b++) {
        final n = bindings[b].nested;
        if (n == null) continue;
        final weight = bindings[b].contributionCurve;
        if ((weight?.evalFloat(now) ?? 1) <= 0) continue;
        final clock = bindings[b].timeCurve, length = n.controller.length;
        final from = clock == null ? now : clock.evalFloat(now) * length;
        final to = clock == null ? end : clock.evalFloat(end) * length;
        var cut = _cutIn(n, from, to, time);
        if (cut >= least) continue;
        if (clock != null) {
          cut = _leapTo(
            clock,
            from + (to - from) * cut / time,
            now,
            end,
            length,
          );
          cut *= time / (end - now);
        }
        if (cut < least) least = cut;
      }
    }
    return least;
  }

  // alloc-cold: at a camera cut with quick cuts.
  /// How long after [now] an inner chore of [length] seconds comes to its time
  /// [to]. Its [clock] can leap to the next shot on the way.
  static double _leapTo(
    Curve<double> clock,
    double to,
    double now,
    double end,
    double length,
  ) {
    var from = now;
    while (end - from > 1e-5) {
      final half = (from + end) / 2;
      if (clock.evalFloat(half) * length < to) {
        from = half;
      } else {
        end = half;
      }
    }
    return end - now;
  }

  // alloc-cold: at a camera cut with quick cuts.
  /// The game seconds until the last switch up to [within] seconds from now of
  /// the playing chores that have the camera or began with the cut, and of
  /// those that they nest ([ChoreData.switches]), or until the next cut. A frame
  /// that shows before it would jump. The switches of all other chores, such as
  /// flowing water, belong to no cut.
  double _lateSwitch(double within) {
    var most = 0.0;
    // The chore's clock goes from [now] to [end] in [time] seconds.
    void visit(ChoreInst i, double now, double end, double time) {
      if (end <= now) return;
      // The clock of an inner chore can nearly stand still.
      final next = now + 1e-4 * (end - now) / time;
      final times = i.data.switches;
      for (var k = times.length - 1; k >= 0 && times[k] > next; k--) {
        if (times[k] > end) continue;
        final after = time * (times[k] - now) / (end - now);
        if (after > most) most = after;
        break;
      }
      // An inner chore has its first time only after the frame that starts it.
      for (final a in i.agents) {
        for (final b in a.bindings) {
          final n = b.nested, weight = b.contributionCurve;
          if (n == null || (weight?.evalFloat(now) ?? 1) <= 0) continue;
          final clock = b.timeCurve, length = n.controller.length;
          double at(double t) =>
              clock == null ? t : clock.evalFloat(t) * length;
          visit(n, at(now), at(end), time);
        }
      }
    }

    if (within <= 0) return 0;
    // A shot that ends within the game's own hold never shows there.
    final cut = toNextCut(within);
    if (cut < within) most = cut + onCut;
    for (final i in runtime.engine.playing) {
      final now = i.controller.time;
      if (now <= render.waited + 1e-4 || _hasCamera(i)) {
        visit(i, now, now + within, within);
      }
    }
    return most;
  }
}

/// The T3 material reads of a scene ahead of its add.
extension GameSessionReadAhead on GameSession {
  // alloc-cold: once per scene open, add or preload
  /// Reads ahead what the scenes [scene]'s dialogs load at a node's end
  /// ([scenesLoadedFrom]) will read at their add (their mesh heads and
  /// materials, their agents' props, skeletons and base layers, their
  /// preload package's chores), once [scene] is opened,
  /// added or preloaded: Game_PreloadAndAddScene asks one frame before the
  /// add, too late for its reads (MaterialRuntimeProps.readAhead). The
  /// scenes [scene]'s own scripts lead to ([scriptScenesOf]: the menu,
  /// while the pause menu shows) have their mesh heads, bounds and their
  /// scripts' chores read. Only fills caches; the dialogs are read between
  /// frames, not in the tick that adds [scene], and nothing is read ahead
  /// before [aheadOpensAt] (the first scene shown is up first).
  void readAheadFrom(String scene) {
    if (clock < aheadOpensAt) {
      _aheadLater.add(() => readAheadFrom(scene));
      return;
    }
    final m = materialRuntime, p = preloader, pool = slice.jobs;
    if (m == null || p == null || pool == null) return;
    p.defer(() {
      final names = scriptNames;
      if (names != null) {
        final led = scriptScenesOf(slice, names, scene);
        // The chores the scripts opening them play (the menu's key art
        // chore): read while the scene is coming, not in its open's tick.
        if (led.isNotEmpty) scriptChoresOf(names, led).forEach(p.choreFile);
        for (final next in led) {
          upcoming.addAll([next, scene, 'script']);
          scheduler?.scene(next, clock, double.infinity, NeedSource.prediction);
          // Its mesh heads and bounds (its open's tick waits for heads its
          // own late ScenePreload asks for) and its agents' props,
          // skeletons and base layers (the menu's characters' idle clips
          // loaded in its open's ticks).
          if (_readAhead.add(next.toLowerCase())) {
            m.readAhead(next, pool, p.defer);
            readBoundsAhead(next);
            if (m.loading case final busy?) {
              busy.then((_) => p.defer(() => p.scene(next)));
            } else {
              p.scene(next);
            }
          }
        }
      }
      // A 3D scene opened while no location of the episode is open (the
      // menu's key art): a new game's first scenes are coming, held while
      // it shows.
      final ep = _opening ??= episodeOpening(slice, dialogs, _firstScript());
      final is3d = slice.sceneList.any(
        (e) => e.kind == '3d' && e.name.toLowerCase() == scene.toLowerCase(),
      );
      if (is3d &&
          ep.opening.isNotEmpty &&
          !scenes.active.any((s) => ep.locations.contains(s.nameLower))) {
        for (final next in ep.opening) {
          if (next.toLowerCase() == scene.toLowerCase()) continue;
          upcoming.addAll([next, scene, 'script']);
          scheduler?.scene(next, clock, double.infinity, NeedSource.prediction);
          if (_readAhead.add(next.toLowerCase())) {
            m.readAhead(next, pool, p.defer);
            readBoundsAhead(next);
          }
        }
      }
      // Memory to spare: each coming scene's agents' clips, its package's
      // chores with its agents and its dialog's start read now, minutes
      // ahead; short of it, as one frame ahead (its ScenePreload) reads them.
      final deep = memoryRoom.deep;
      if (deep != _aheadDeep) {
        _aheadDeep = deep;
        log('reads ahead ${deep ? 'deep' : 'short'}: ${memoryRoom.why}');
      }
      for (final next in scenesLoadedFrom(slice, dialogs, scene)) {
        upcoming.addAll([next, scene, 'dialog']);
        scheduler?.scene(next, clock, double.infinity, NeedSource.prediction);
        // Its heads, materials and bounds once (those caches stay).
        final first = _readAhead.add(next.toLowerCase());
        if (first) {
          m.readAhead(next, pool, p.defer);
          readBoundsAhead(next);
        }
        // Read deep, the preloader's part goes again each time a scene
        // leading to it opens: a close lets go of prefetches the game never
        // asked for (Preloader.dropStale), and Ep205's office leads to
        // Beacon Town twice, 1,800 s apart.
        if (!first && !deep) continue;
        // Its agents' props, skeletons and base layers and its preload
        // package's chores, as its ScenePreload asks
        // (else they load in the add's tick, which no longer waits for the
        // heads), once the reads an add waits for are done: on the
        // preload workers they would hold up the scene being added.
        void ahead() {
          if (!deep) {
            p
              ..scene(next)
              ..scenePackage(next);
            return;
          }
          // Behind the shown scene's own loads (its dialogs' lookahead): the
          // next scene opens minutes later, a cut's clips are due now.
          p
            ..scene(next, priority: JobPriority.background)
            ..scenePackage(next, priority: JobPriority.background, added: true);
          _dialogAhead(next, p);
        }

        if (m.loading case final busy?) {
          busy.then((_) => p.defer(ahead));
        } else {
          ahead();
        }
      }
    });
  }

  // alloc-cold: once per scene read ahead
  /// The start of the dialog [scene]'s open runs, read ahead as its open's
  /// Preload_Dialog reads it (Game.lua's scene setup: the scene's `Scene -
  /// Dialog` from `Scene - Dialog Node`, `cs_enter` by scene.prop): the
  /// scene's dialog and the dialogs its own script sets at its setup (the
  /// act's, Game_SetSceneDialog), each from that node, as many nodes as
  /// DlgPreload walks. Its chores' agents are [scene]'s (Preloader
  /// .choreFile's scene); Ep205's Beacon Town's open loaded the rest of its
  /// 147 hitches from its env dialog's cs_enter.
  void _dialogAhead(String scene, Preloader p) {
    // The script names land on a worker after a boot or restore.
    if (scriptNames == null) {
      _namesLater.add(() => _dialogAhead(scene, p));
      return;
    }
    final entry = slice.agent(scene, scene: scene);
    if (entry == null) return;
    final node = slice.agentValueOf(entry, 'Scene - Dialog Node');
    final start = node is String ? DlgStart.parse(node) : null;
    if (start == null) return;
    final own = slice.agentValueOf(entry, 'Scene - Dialog');
    final files = <String>{
      if ((own is Map ? own['file'] : own) case final String f) f,
      if (scriptNames case final names?) ...scriptDialogsOf(names, scene),
    };
    for (final f in files) {
      final file = f.toLowerCase().endsWith('.dlog') ? f : '$f.dlog';
      final d = dialogs.byName(file);
      if (d == null) continue;
      final (n, child) = dlg.resolve(d, start);
      if (n == null && child == null) continue;
      p.dialog(d, n, child, priority: JobPriority.background, scene: scene);
    }
  }

  /// The episode set's `Episode - First Script`, as a new game starts it.
  String? _firstScript() {
    final set = slice.episodeSet;
    if (set == null) return null;
    final v = runtime.props
        .resource('$set.prop')
        ?.get(symbolOfLua('Episode - First Script'))
        ?.value;
    return v is String ? v : null;
  }

  /// The reads ahead held back until [aheadOpensAt], run once the clock
  /// passes it (GameSessionFrame.tick); the slice's script names are read
  /// then too.
  void openAhead() {
    if (clock < aheadOpensAt || _aheadOpened && _aheadLater.isEmpty) return;
    _openAheadNow();
  }

  // alloc-cold: once a boot or restore, and when reads were held back
  void _openAheadNow() {
    if (!_aheadOpened) {
      _aheadOpened = true;
      if (slice.jobs case final pool? when preloader != null) {
        pool.run(scriptNamesJob(slice.root), label: 'script names').then((n) {
          scriptNames = n;
          for (final f in _namesLater) {
            f();
          }
          _namesLater.clear();
        }, onError: (Object _) {});
      }
    }
    final later = [..._aheadLater];
    _aheadLater.clear();
    for (final f in later) {
      f();
    }
  }

  // alloc-cold: once per scene preloaded or about to open
  /// [scene]'s meshes' bounds read ahead on the background workers for
  /// the view tests after its open (DrawnAgents.readAhead), once its
  /// entries are decoded: a scene about to open or preloaded.
  void readBoundsAhead(String scene) {
    if (clock < aheadOpensAt) {
      _aheadLater.add(() => readBoundsAhead(scene));
      return;
    }
    final d = drawnAgents, pool = slice.jobs;
    if (d == null || pool == null) return;
    final agents = [...slice.sceneAgents(scene)];
    slice
        .prefetchAgentJson(agents, priority: JobPriority.background)
        .then(
          (_) => d.readAhead([
            for (final a in agents) ...MaterialRuntimeProps.stemsOf(a),
          ], pool),
          onError: (Object _) {},
        );
  }
}

// alloc-cold: once per scene open, add or preload
/// The scenes [scene]'s dialogs (its `Dialog to Scene Map` entries in
/// `logic_game_locations.prop`) load when one of their nodes ends: each
/// node's `Game - Load Script On End` (Game.lua's OnStartNode preloads or
/// adds its script's scene, Game_PreloadAndAddScene) through the `Script
/// to Scene Map`, and the scripts their script nodes name (the recap's
/// last node runs `Game_EndScene( "BeaconTownDamaged" )`, which loads that
/// script and opens its scene). Read from the slice's files, so the game's
/// own property sets stay as they are.
List<String> scenesLoadedFrom(
  SliceIndex slice,
  DialogLibrary dialogs,
  String scene,
) {
  final locations = slice.prop('logic_game_locations.prop');
  List<List> entries(String key) =>
      switch (locations?[hex64(symbolOfLua(key))]) {
        {r'$map': final List m} => [...m.whereType<List>()],
        _ => const [],
      };
  final scenes = {
    for (final e in entries('Script to Scene Map'))
      if (e.length == 2) e[0]: e[1],
  };
  final out = <String>{};
  final name = scene.toLowerCase();
  for (final e in entries('Dialog to Scene Map')) {
    if (e.length != 2 || e[0] is! String || '${e[1]}'.toLowerCase() != name) {
      continue;
    }
    for (final n in dialogs.byName(e[0] as String)?.nodes ?? const []) {
      if (n is ScriptNode) _scenesNamedIn(n.script, scenes, name, out);
      final script = n.props.user?[_loadScriptKey]?.value;
      if (script is! String || script.isEmpty) continue;
      final stem = script.replaceFirst(
        RegExp(r'\.lua$', caseSensitive: false),
        '',
      );
      if (scenes[stem] case final String next) out.add(next);
    }
  }
  return [...out];
}

final _loadScriptKey = symbolOfLua('Game - Load Script On End');

// alloc-cold: once per scene open, add or preload
/// The scenes [script]'s string literals name as scripts ([scenes]: the
/// `Script to Scene Map`) into [out], but [self] (a retry's reload of the
/// scene, open already).
void _scenesNamedIn(
  String script,
  Map<Object?, Object?> scenes,
  String self,
  Set<String> out,
) {
  for (final m in _quoted.allMatches(script)) {
    final stem = m[1]!.replaceFirst(_luaExtension, '');
    if (scenes[stem] case final String next when next.toLowerCase() != self) {
      out.add(next);
    }
  }
}

final _luaExtension = RegExp(r'\.lua$', caseSensitive: false);

/// A Lua string literal in double quotes.
final _quoted = RegExp(r'"([^"\\]+)"');

/// The preload pool's workers: half the machine's processors, from 2 to 4.
final _preloadWorkers = math.min(
  math.max(Platform.numberOfProcessors ~/ 2, 2),
  4,
);

/// The preload jobs that run at once while the sim's tick runs: a quarter of
/// the processors, from 1 to half the workers.
final _stepWorkers = math.min(
  math.max(Platform.numberOfProcessors ~/ 4, 1),
  math.max(_preloadWorkers ~/ 2, 1),
);
