part of 'session.dart';

/// One Lua state with its engine side: rebuilt by every LoadScript reset.
class LuaContext {
  LuaContext(this.session) : generation = session.luaStates.length {
    bootObjects = luaWithBoot(_build).$2;
    session.luaStates.add(WeakReference(this));
  }

  /// The session's count of Lua states before this one. The first state
  /// (0) binds over stubs of every engine name; later ones stub only the
  /// names no state has bound ([EngineApi.registerAll]), so their boot
  /// objects differ from the first's (a snapshot's reader builds its states
  /// the same way).
  final int generation;

  void _build() {
    vm = LuaVm(
      config: session.season.need(
        session.season.luaProfile,
        'the Lua exe profile',
      ),
      host: session.luaHost,
      compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32),
      rng: session.rng,
    );
    sm = ScriptManager(
      vm,
      frameNumber: () => session.frame,
      flushCounter: () => session.runtime.props.counter,
      log: session.log,
    );
    objects =
        LuaObjects(vm, langText: (id) => session.slice.lineById(id)?.text ?? '')
          ..onBadValue = ((m) =>
              session.log('ScriptError: bad typed value: $m'))
          ..copyObject = _copyObject
          ..properties = _Properties(this)
          // A chore loads when the slice has it; animations are per
          // skeleton, so a named one is taken to load [INF].
          ..resourceLoads = ((file) =>
              !file.toLowerCase().endsWith('.chore') ||
              session.slice.chore(file) != null)
          ..embeddedSet = (value) => propSetTable(embeddedSet(value));
    api = EngineApi(
      vm,
      sm,
      log: session.log,
      calls: session.apiCalls,
      bound: session.apiBound,
      exe: session.season.exe,
      exeNames: session.engineNameSet,
    )..registerAll(session.engineNames);
    bindThreadApi(
      vm,
      sm,
      frameTime: () => session.dt,
      bind: api.bind,
      onFrameTime: (L) => session.onFrameTime?.call(L),
    );
    bindSceneApi(this);
    bindFrameApi(this);
    bindAgentApi(this);
    bindChoreApi(this);
    bindIdleApi(this);
    bindDialogApi(this);
    bindSubtitleApi(this);
    bindPropertyApi(this);
    bindResourceApi(this);
    bindMiscApi(this);
    bindBootApi(this);
    bindMathApi(
      vm,
      objects,
      bind: api.bind,
      numbersAsVectors: session.season.engineRules.numbersAsVectors,
    );
    bindTransformApi(this);
    bindLifecycleApi(this);
    bindRestApi(this);
    bindSelectableApi(this);
    bindPathingApi(this);
    bindCombatApi(this);
    bindEngineMiscApi(this);
    bindEventLogApi(this);
    bindSaveLoadApi(this);
    bindFloatVectorApi(this);
    bindLocalizationApi(this);
    bindPlaybackApi(this);
    bindEnlightenApi(this);
    bindOverlayApi(this);
    bindCursorApi(this);
    bindPlatformApi(this);
    session.extensions.bindLua(this);
    // ScriptManager_Init's five init chunks (see formats/telltale/
    // engine-api/frame.md, "Boot and resets").
    for (final chunk in _initChunks) {
      sm.pcallMain(
        vm.load(Uint8List.fromList(latin1.encode(chunk)), chunk),
        const [],
      );
    }
  }

  /// The Lua objects made while this state was built, in creation order (a
  /// snapshot names them so; the restore builds a state the same way).
  late final List<LuaObject> bootObjects;

  /// The idle-slot handles Lua was given, by slot (identity-stable, as its
  /// tables are; bindIdleApi).
  final idleSlotRefs = <int, IdleSlotRef>{};

  /// A snapshot of the state's engine side (the Lua heap is written through
  /// the references; the VM, script manager and object layer by theirs).
  void snapWrite(SnapWriter w) {
    w
      ..ref(vm)
      ..ref(sm)
      ..ref(objects)
      ..values(agentSetupCallbacks)
      ..iter(_controllers, w.ref)
      ..map(_setRefs, w.ref, w.ref)
      ..strs(_missingDlgs)
      ..map(idleSlotRefs, w.int_, w.ref);
  }

  void snapRead(SnapReader r) {
    void same(Object got, Object want, String what) {
      if (!identical(got, want)) throw SnapError('$what is not the fresh one');
    }

    same(r.ref<LuaVm>(), vm, 'the VM');
    same(r.ref<ScriptManager>(), sm, 'the script manager');
    same(r.ref<LuaObjects>(), objects, 'the object layer');
    r.listInto(agentSetupCallbacks, r.ref<Object>);
    r.setInto(_controllers, r.ref<Controller>);
    r.mapInto(_setRefs, r.ref<PropSet>, r.ref<HandleRef>);
    r.setInto(_missingDlgs, r.str);
    r.mapInto(idleSlotRefs, r.int_, r.ref<IdleSlotRef>);
  }

  final GameSession session;

  late final LuaVm vm;
  late final ScriptManager sm;
  late final LuaObjects objects;
  late final EngineApi api;

  /// `EngineAddOnAgentSetupCallback` refs, in registration order.
  final agentSetupCallbacks = <Object>[];

  final _controllers = <Controller>{};

  /// An agent's Lua table: `{__ScriptObject, mProps}`, no metatable.
  LuaTable agentTable(GameAgent a) =>
      // Made once per agent (its mProps with it); later calls only find it
      // (perf: S1's 24 agent-setup callbacks each ask for it).
      objects.cache.tableOf(a) ??
      objects.cache.push(
        a,
        fields: {'mProps': objects.handleTable(agentPropsRef(a))},
      );

  /// The agent's props handle (`agent.mProps`; one per set, which
  /// persists across scene closes): its own entry's, so two open scenes'
  /// same-named agents keep their own keys, as the exe's agent handles do
  /// (the recap's camera and the hidden treasure room's: each scene's
  /// CameraLens.lua sets its own camera's Field of View every frame).
  /// [ORACLE2 ep201 new game]
  HandleRef agentPropsRef(GameAgent a) => setRef(session.propsOf(a));

  /// The props handle of the agent [name] finds.
  HandleRef namedPropsRef(String name) => setRef(session.agentProps(name));

  final _setRefs = Map<PropSet, HandleRef>.identity();

  /// A set's handle: the resource's for a `.prop` resource, else one owned
  /// ref per set (agents', runtime, scene and embedded sets).
  HandleRef setRef(PropSet set) {
    final name = set.name;
    if (name.endsWith('.prop') && !name.contains(':')) {
      return objects.handleRef(symbolOfLua(name), name);
    }
    return _setRefs[set] ??= HandleRef.owned(
      symbolOfLua('$name.prop'),
      '$name.prop',
      set,
    );
  }

  /// A set's handle table (identity-stable).
  LuaTable propSetTable(PropSet set) => objects.handleTable(setRef(set));

  /// A handle table's object copied as a typed value of [type]: a
  /// PropertySet's own keys and resource parents (see formats/telltale/
  /// engine-api/frame.md, "Typed values").
  Object? _copyObject(String type, Object? lua) {
    if (type != 'PropertySet' || lua is! LuaTable) return null;
    final set = toPropSet(lua);
    if (set == null) return null;
    return <String, Object?>{
      r'$type': 'PropertySet',
      'version': 2,
      'flags': 0,
      'parents': <Object?>[
        for (final p in set.parents)
          if (p.name.endsWith('.prop') && !p.name.contains(':'))
            {r'$handle': hex64(symbolOfLua(p.name)), 'file': p.name},
      ],
      'props': <Object?>[
        for (final k in set.ownKeys)
          {
            'key': {r'$sym': hex64(k)},
            'type': set.own(k)!.type,
            'value': set.own(k)!.value,
          },
      ],
    };
  }

  /// An embedded PropertySet value's set (identity-stable per value, and
  /// per session: [GameSession.embeddedSets] outlives the Lua state, as the
  /// exe's embedded set is one object. Per state, writes made in one state
  /// were gone in the next — the title step's DLC Installed flags,
  /// DLCStatus_Refresh's writes into prefs' DLC map elements, reverted on
  /// the first frame after the boot's LoadScript).
  PropSet embeddedSet(Map<Object?, Object?> value) =>
      session.embeddedSets[value] ??= () {
        final store = session.runtime.props;
        final set = store.detached('embedded');
        store.fill(set, value);
        final inherited = store.embeddedParent[value];
        if (inherited != null) {
          set.addParent(embeddedSet(inherited as Map<Object?, Object?>));
        }
        return set;
      }();

  /// `LuaToHandle<PropertySet>`: a handle table (no type check),
  /// a resource name with `.prop` set when it has no extension, or a Symbol
  /// by CRC; agents and anything else are no set.
  PropSet? toPropSet(Object? v) {
    final o = objects.cache.objectOf(v);
    if (o is HandleRef) {
      if (o.owner case final PropSet p) return p;
      final f = o.file ?? session.fileOfCrc(o.crc);
      return f == null ? null : session.runtime.props.resource(f);
    }
    if (objects.symbols.isSymbol(v)) {
      final f = session.fileOfCrc(objects.symbols.luaToSymbol(v));
      return f == null ? null : session.runtime.props.resource(f);
    }
    final name = v is String
        ? v
        : v is double
        ? numberToString(v, vm.profile)
        : null;
    if (name == null) return null;
    // A dot in the last path segment (no list per call; perf).
    final dotInLast = name.indexOf('.', name.lastIndexOf('/') + 1) >= 0;
    return session.runtime.props.resource(dotInLast ? name : '$name.prop');
  }

  /// `PropHandle_SetKeyFromLua`: an existing key (here or in a parent) takes
  /// [value] converted to its type as a local override; nil, a missing key
  /// or a failed conversion writes nothing.
  void writeProp(PropSet set, int key, Object? value) {
    final cur = set.get(key);
    if (cur == null || value == null) return;
    final v = objects.typedValue(cur.type, value);
    if (!identical(v, LuaObjects.notTyped)) set.set(key, v);
  }

  /// The agent's runtime props handle (`AgentGetRuntimeProperties`).
  HandleRef runtimePropsRef(String name) =>
      setRef(session.runtime.agentRuntimeSet(name));

  /// A controller's Lua table (cached until the controller dies).
  LuaTable controllerTable(Controller c) {
    _controllers.add(c);
    return objects.cache.push(c, meta: objects.scriptObjectMeta);
  }

  /// `LuaToScriptObject` as a PlaybackController; null when missing or dead.
  Controller? toController(Object? v) {
    final o = objects.cache.objectOf(v);
    return o is Controller ? o : null;
  }

  /// The end of UpdateAll: finished, inactive controllers are deleted; their
  /// tables read as missing.
  void reapControllers() {
    for (final c in [..._controllers]) {
      if (c.finished && !c.active) {
        _controllers.remove(c);
        objects.cache.kill(c);
      }
    }
  }

  /// `LuaToHandle<Dlg>`: a handle table, or a name with `.dlog` set.
  FlowDoc? dlgOf(Object? v) {
    final h = objects.handleOf(v);
    if (h != null) {
      return session.dialogs.byCrc(h.crc) ?? _missingDlg(h.file);
    }
    final name = v is String
        ? v
        : v is double
        ? numberToString(v, vm.profile)
        : null;
    if (name == null) return null;
    final file = name.toLowerCase().endsWith('.dlog') ? name : '$name.dlog';
    return session.dialogs.byName(file) ?? _missingDlg(file);
  }

  // A dialog the scripts name that the slice lacks, logged once each: a
  // slicer gap (the install has every dialog the shipped scripts run).
  // episode_check counts these lines as broken.
  final _missingDlgs = <String>{};
  FlowDoc? _missingDlg(String? file) {
    if (file != null &&
        file.isNotEmpty &&
        _missingDlgs.add(file.toLowerCase())) {
      session.log('DlgRun: dialog $file not in the slice');
    }
    return null;
  }

  /// A dialog start from Lua: a string or number (`dlg_id: N`, a GUID, a
  /// name), or a Symbol (see formats/telltale/engine-api/dialog.md, "Dialog
  /// bindings").
  DlgStart? dlgStartOf(Object? v) {
    if (objects.symbols.isSymbol(v)) {
      return DlgStartName(objects.symbols.luaToSymbol(v));
    }
    final t = v is String
        ? v
        : v is double
        ? numberToString(v, vm.profile)
        : null;
    return t == null ? null : DlgStart.parse(t);
  }

  /// The scene's Handle table.
  LuaTable sceneTable(GameScene s) =>
      objects.handleTable(objects.handleRef(symbolOfLua(s.name), s.name));

  /// `LuaToAgent`: an agent table (live) or a name (`Agent::Find`).
  GameAgent? toAgent(Object? v) {
    if (v is String) return session.scenes.findAgent(v);
    if (v is double) {
      return session.scenes.findAgent(numberToString(v, vm.profile));
    }
    final o = objects.cache.objectOf(v);
    return o is GameAgent && o.alive ? o : null;
  }

  /// `LuaToScene`: a name (`.scene` set), a scene handle, or an agent's
  /// scene.
  GameScene? toScene(Object? v) {
    if (v is String) return session.scenes.scene(v);
    final o = objects.cache.objectOf(v);
    if (o is GameAgent) return o.alive ? o.scene : null;
    if (o is HandleRef && o.file != null && o.ext == 'scene') {
      return session.scenes.scene(o.file!);
    }
    return null;
  }

  /// `RunScriptFile`: the script on the main state (a pcall);
  /// then a global `OnSetupAgent` joins the agent-setup callbacks and
  /// `ttSetErrorOnGlobalCreation()` runs. False when the script isn't there
  /// or doesn't load.
  bool runFile(String name) {
    final bytes = session.luaHost.readResource(name);
    if (bytes == null) {
      session.log('ScriptError: $name not found');
      return false;
    }
    final LuaClosure fn;
    try {
      fn = vm.load(bytes, name);
    } on LuaLoadError catch (e) {
      session.log('ScriptError: $e');
      return false;
    }
    var ok = true;
    try {
      vm.call(fn, const []);
    } on LuaError catch (e) {
      session.log('ScriptError: ${e.message}');
      ok = false;
    }
    // A script that ran to the end is the current one: SaveGame stores it,
    // LoadGame runs it again (see formats/telltale/engine-api/saves.md,
    // "What a save holds").
    if (ok) session.currentScript = name;
    session.extensions.scriptRan(this, name);
    final setup = vm.globals.get('OnSetupAgent');
    if (setup is LuaFunction) agentSetupCallbacks.add(setup);
    final strict = vm.globals.get('ttSetErrorOnGlobalCreation');
    if (strict is LuaFunction) sm.pcallMain(strict, const []);
    return true;
  }
}

/// PropertySet handle tables over the store: an agent's props, or a `.prop`
/// resource.
class _Properties implements PropertyBinding {
  _Properties(this.ctx);
  final LuaContext ctx;

  PropSet? _set(HandleRef h) => switch (h.owner) {
    final PropSet s => s,
    _ => h.file == null ? null : ctx.session.runtime.props.resource(h.file!),
  };

  @override
  Object? get(HandleRef set, Object? key) {
    final v = _set(set)?.get(ctx.objects.symbols.luaToSymbol(key));
    return v == null ? null : ctx.objects.pushTyped(v.type, v.value);
  }

  @override
  void set(HandleRef set, Object? key, Object? value) {
    final s = _set(set);
    if (s != null) {
      ctx.writeProp(s, ctx.objects.symbols.luaToSymbol(key), value);
    }
  }
}
