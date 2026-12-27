part of 'session.dart';

extension GameSessionBoot on GameSession {
  /// Runs [src] on the main state (a main pcall).
  void runMain(String src) => lua.sm.pcallMain(
    lua.vm.load(Uint8List.fromList(latin1.encode(src)), '=main'),
    const [],
  );

  /// `LoadScript_SetPending(name, loaded)`: the reset runs at the next
  /// ScriptManager update.
  void loadScript(String name, {bool loaded = false}) {
    _pendingScript = name;
    _pendingLoaded = loaded;
  }

  /// Frame step 11's script part: the pending LoadScript reset, then the
  /// thread walk.
  void scriptManagerStep() {
    final name = _pendingScript;
    if (name != null) {
      _pendingScript = null;
      _reset(name, _pendingLoaded);
    }
    if (!_closed) lua.sm.walk(dt);
  }

  /// `GameEngine::Initialize`'s Lua: `ScriptManager_Init(0, 1)`
  /// (`_engine.lua`), then `_project.lua` once (see formats/telltale/
  /// engine-api/frame.md, "Boot and resets").
  void initEngine() {
    resourceSets; // the slice's set gate, before anything loads
    _init(system: false, engine: true, loaded: false);
    lua.runFile('_project.lua');
  }

  /// Boot into the slice: [initEngine], then the slice entry
  /// ([seedSliceEntry]) standing in for the menu and the prologue.
  void boot({String? script}) {
    initEngine();
    seedSliceEntry(script: script);
    preloader?.warm();
  }

  /// `ScriptManager_Shutdown`: input maps off, the engine's Lua refs
  /// dropped, every thread killed, the state closed.
  ///
  /// Input maps: only the active list is turned off and the handler tables
  /// unref'd; pending maps stay pending into the next state with no cached
  /// handlers, so their names resolve in the new state (see formats/
  /// telltale/engine-api/input.md, "Across a Lua reset").
  void _shutdown() {
    lua.sm.doString('InputMapperDeactivateAll()');
    input.dropHandlers();
    runtime.props.clearCallbacks(keep: (fn) => fn is EngineKeyCallback);
    dlg.callbacks.clear();
    subtitles.clearCallbacks();
    for (final s in scenes.scenes) {
      s.cameraCallbacks.clear();
      // The closed state's functions die with it (lua_close).
      for (final a in s.agents) {
        a.destroyCallbacks.clear();
      }
    }
    lua.sm.killAll();
    _closed = true;
  }

  /// True when the session property Menu holds `play`, the game's request
  /// that its main menu go on to the next episode.
  bool get _menuPlays =>
      runtime.props.resource('session.prop')?.get(symbolOfLua('Menu'))?.value ==
      'play';

  /// A pref's string value, else [fallback] (project_general's data value).
  String _pref(String key, String fallback) {
    final v = prefs.get(symbolOfLua(key))?.value;
    return v is String ? v : fallback;
  }

  /// `ScriptManager_Init(system, engine)`: a new state with the
  /// globals `loaded` and `sceneOpenedFromTool`, then pref "Engine Script"
  /// (`RunScriptFile`) and pref "LUA System File" (`ttDoSystemFile`), each
  /// skipped when empty or missing.
  void _init({
    required bool system,
    required bool engine,
    required bool loaded,
  }) {
    if (!_closed) _shutdown();
    // Callbacks of the old state's preloads go with it.
    preloadCallbacks.clear();
    lua = _newLua();
    _closed = false;
    lua.vm.globals
      ..set('loaded', loaded)
      ..set('sceneOpenedFromTool', false);
    if (engine) {
      final f = _pref('Engine Script', '_engine.lua');
      if (f.isNotEmpty && luaHost.readResource(f) != null) lua.runFile(f);
    }
    if (system) {
      final f = _pref('LUA System File', '_system.lua');
      final fn = lua.vm.globals.get('ttDoSystemFile');
      if (f.isNotEmpty &&
          luaHost.readResource(f) != null &&
          fn is LuaFunction) {
        lua.sm.pcallMain(fn, [f]);
      }
    }
    extensions.booted(lua);
  }

  /// `ResetGame`: a request, processed at frame step 10.
  void requestResetGame(String script, List<int> sets) {
    _resetRequest = (script, sets);
    _loadRequest = null;
  }

  /// `LoadGame`: a request on the same slot, processed at frame step 10
  /// (see formats/telltale/engine-api/saves.md, "Loading").
  void requestLoadGame(String bundle) {
    _loadRequest = bundle.toLowerCase();
    _resetRequest = null;
  }

  /// SaveLoadManager::Update: dialogs stopped (and their runtime
  /// state reset), scenes removed, Lua shut down, the runtime property sets
  /// cleared, every controller killed, the bootable sets switched, then the
  /// script pending (`loaded` false) for step 11 of this frame. A LoadGame
  /// request switches to the save's sets, restores its runtime sets and
  /// pends its script with `loaded` true (see formats/telltale/engine-api/
  /// saves.md, "Loading").
  void _processResetGame() {
    final load = _loadRequest;
    if (load != null) {
      _loadRequest = null;
      // A bundle that won't load drops the request, nothing else.
      if (!resources.bundles.containsKey(load)) return;
      _teardown();
      // The load path: the bundle's default.save, else every enabled
      // bootable set goes and nothing runs.
      final save = resources.saveGames[load];
      if (save == null) {
        log('ScriptError: LoadGame: $load has no default.save');
        _switchSets(const {});
        return;
      }
      // "Load Game PatchSet": the saved sets that exist.
      final requested = <ResourceSet>{};
      for (final name in save.resourceSets) {
        final set = resourceSets.bySymbol(symbolOfLua(name));
        if (set == null) {
          log('ScriptError: LoadGame: no resource set $name');
        } else {
          requested.add(set);
        }
      }
      _switchSets(requested);
      restoreSaveGame(this, load, save);
      loadScript(save.script, loaded: true);
      return;
    }
    final r = _resetRequest;
    if (r == null) return;
    _resetRequest = null;
    // The menu starting another episode (Episode Select → SubProject_Switch
    // to its set, which comes first in the request: {projectName, boot
    // sets…}): a slice holds one episode, so the slice ends there, the menu
    // state kept (as at a SceneOpen of a scene the slice lacks). Its first
    // script may share a name with this episode's (PreviouslyOn).
    // The game going back to its own main menu, in a run that the
    // game-wide main menu started: the slice ends there and the host shows
    // that menu.
    final script = r.$1.toLowerCase();
    if (endAtMainMenu && (script == 'menu_main.lua' || script == 'menu_main')) {
      // Menu_EndEpisode sets the session property Menu to `play` when the
      // next episode is installed, and Menu_Main then opens its episode
      // select on it [SRC Menu_EndEpisode.lua, Menu_Main.lua]. The slice's
      // end carries that request as `(play)`.
      final play = _menuPlays;
      // alloc: once, at the slice's end
      sliceEnded ??= play ? '${r.$1} (play)' : r.$1;
      runtime.log.add(runtime.time, 'slice_end', {'scene': r.$1});
      log(
        'end of slice: the game returns to its main menu'
        // alloc: once, at the slice's end
        '${play ? ' to play the next episode' : ''}',
      );
      return;
    }
    final own = slice.episodeSet?.toLowerCase();
    final project = r.$2.isEmpty ? null : resourceSets.bySymbol(r.$2.first);
    if (own != null &&
        project != null &&
        RegExp(r'^Minecraft\d{3}$').hasMatch(project.name) &&
        project.name.toLowerCase() != own) {
      sliceEnded ??= '${project.name} (${r.$1})';
      runtime.log.add(runtime.time, 'slice_end', {'scene': project.name});
      log('end of slice: the menu starts ${project.name}, not in the slice');
      return;
    }
    _teardown();
    _switchSets(
      {
        for (final c in r.$2) resourceSets.bySymbol(c),
      }.whereType<ResourceSet>().toSet(),
    );
    if (r.$1.toLowerCase().endsWith('.lua')) loadScript(r.$1, loaded: false);
  }

  /// SaveLoadManager::Update's common part: dialogs
  /// stopped (and their runtime state reset), scenes removed, Lua shut
  /// down, the runtime property sets cleared, every controller killed.
  void _teardown() {
    dlg.stopAll();
    dlg.state.clear();
    scenes.removeAll();
    if (!_closed) _shutdown();
    for (final set in runtime.props.sets) {
      if (set.name.startsWith('agent:') ||
          set.name.startsWith('agent-runtime:')) {
        set.clearLocal();
      }
    }
    for (final inst in [...runtime.engine.playing]) {
      inst.controller.kill();
    }
  }

  /// The set diff: A, the enabled bootable
  /// sets not [requested], disabled; C, the requested sets not enabled,
  /// enabled. The exe's std::set address order is replaced by name order.
  void _switchSets(Set<ResourceSet> requested) {
    final a = [
      for (final set in resourceSets.all)
        if (set.enabled && set.bootable && !requested.contains(set)) set,
    ]..sort((x, y) => x.name.compareTo(y.name));
    final c = [
      for (final set in requested)
        if (!set.enabled) set,
    ]..sort((x, y) => x.name.compareTo(y.name));
    for (final set in a) {
      set.enabled = false;
    }
    for (final set in c) {
      set.enabled = true;
    }
  }

  /// The slice entry: the menu's state (prefs, the save slot with the
  /// slice's Jesse), the values of the slice's declared start, then
  /// [script] pending as `Game_EndScene` leaves it, by default the start's
  /// script. A slice that declares no start script takes the start of the
  /// first slice that declares one ([sliceStart]). Call after [initEngine].
  void seedSliceEntry({String? script}) {
    // As a Lua write would: converted to an existing key's type; a missing
    // key is created with the value's own type.
    void write(PropSet set, String key, Object? value) {
      final crc = symbolOfLua(key);
      if (set.has(crc)) {
        lua.writeProp(set, crc, value is int ? value.toDouble() : value);
      } else {
        set.setLocal(crc, inferPropType(value), value);
      }
    }

    _seedMenuState(
      season.need(season.firstEpisodeSet, 'the first episode set'),
    );
    final start = sliceStart();
    for (final (agent, key, value) in start.values) {
      write(agentProps(agent), key, value);
    }
    loadScript(
      script ??
          start.script ??
          (throw StateError(
            'No slice declares a start script. Give the slice a start in '
            'slices.yml.',
          )),
      loaded: false,
    );
  }

  // alloc-cold: once per boot.
  /// The start of the session's slice as the declarations give it: the
  /// values of its `start` in `starts.yml` and its `start_script`, those of
  /// the first slice that declares a start script where its own declares
  /// none.
  /// Each value is written into its agent's property in the order given:
  /// the start's records, then the start values of the option of each
  /// variant that the slice is made with, its own option or the variant's
  /// default.
  ({List<(String, String, Object)> values, String? script}) sliceStart() {
    final d = gameDeclarations();
    final own = d.overlayOf(baseNameOf(slice.root));
    final from = own?.slice.startScript != null
        ? own!.slice
        : d.slices.where((s) => s.startScript != null).firstOrNull;
    if (from?.start == null) {
      return (values: const [], script: from?.startScript);
    }
    final values = <(String, String, Object)>[
      for (final r in d.startOf(from!.start!))
        for (final MapEntry(:key, :value) in r.values.entries)
          (r.agent, key, value),
    ];
    for (final v in d.variants) {
      final e = d.effectOf(v, _optionOf(d, v), season.name);
      if (e?.startAgent case final agent?) {
        for (final MapEntry(:key, :value) in e!.startValues.entries) {
          values.add((agent, key, value));
        }
      }
    }
    return (values: values, script: from.startScript);
  }

  /// The option of [variant] that the session's slice is made with, its own
  /// or the variant's default.
  String _optionOf(Declarations d, String variant) {
    final own = d.overlayOf(baseNameOf(slice.root))?.option;
    return own?.variant == variant ? own!.option : d.defaultOf(variant).option;
  }

  /// What the menu leaves before an episode starts: the current subproject
  /// (SetupSubProject) and save slot 1 with the new game's value of each
  /// variant's option that the slice is made with, such as the first look
  /// of its male or female Jesse in Player Choice. PlayerChoice.lua takes
  /// Jesse's meshes and textures from that value, which must match the sets
  /// that the slice mounts [SRC PlayerChoice.lua].
  void _seedMenuState(String episodeSet) {
    void write(PropSet set, String key, Object? value) {
      final crc = symbolOfLua(key);
      if (set.has(crc)) {
        lua.writeProp(set, crc, value);
      } else {
        set.setLocal(crc, inferPropType(value), value);
      }
    }

    write(prefs, 'Current SubProject', episodeSet);
    // A store from disk keeps the slot it already has, unless the run's
    // start names one: a playthrough of the main menu.
    final slot = bootSlot ?? 'saveslot1.bundle';
    if (bootSlot != null ||
        !prefs.ownKeys.contains(symbolOfLua('Saved Game Bundle'))) {
      write(prefs, 'Saved Game Bundle', slot);
    }
    if (!resources.bundles.containsKey(slot)) {
      final meta = runtime.props.detached('bundle:$slot/metadata_slot.prop');
      final d = gameDeclarations();
      for (final c in d.variants) {
        final e = d.effectOf(c, _optionOf(d, c), season.name);
        if ((e?.property, e?.firstValue) case (final p?, final v?)) {
          meta.setLocal(symbolOfLua(p), 'float', v.toDouble());
        }
      }
      resources.bundles[slot] = {'metadata_slot.prop': meta};
      resources.resourceLocations[slot] = '<user>';
    }
  }

  /// What the title screen's Press Start (bootTitle.lua's PressStart, run
  /// before `SubProject_Switch("Menu", "Menu_Main.lua")` and so before any
  /// episode of a session) leaves for the menus: ConnectedContentManager_
  /// Update (offline: fixDLC, DLCStatus_Refresh: each DLC's Installed =
  /// ResourceSetExists of its Install Name, Available/Purchased by the
  /// platform branch; SavePrefs) and LocalContentManager_Update. With no
  /// title screen, a session's boot runs these in its system state, or
  /// every episode but the first would read as not installed.
  /// UserManager_LogIn is left out: it needs unbound network sign-in calls,
  /// and user.prop already reads as the exe's (Licensed, not a TT user).
  void _titleContentUpdate() {
    lua.sm.doString('''
      require("ConnectedContentManager.lua")
      require("DLCStatus.lua")
      require("LocalContentManager.lua")
      ConnectedContentManager_Update()
      LocalContentManager_Update()
    ''');
  }

  /// A new game of [episodeSet] as the menu starts it: `Menu_StartEpisode`
  /// → `SubProject_StartEpisode` → `SubProject_Switch` with the set's
  /// "Episode - First Script" → `ResetGame` of that script. Only the menu's
  /// state is seeded; the episode's own Lua makes the rest. Before the
  /// reset, the menu's own steps run in a system script state
  /// ([_menuStartEpisode]): the save slot's event log starts and logs
  /// "Begin Episode", and for a later episode [choices] picks the earlier
  /// episodes' choices: `random` (the menu's Generated Choices ID), `A` or
  /// `B` (generatedLog10<n>A/B.estore), or `save` (the slot's own log).
  /// [jesse] is a new playthrough's Player Choice, set as the character
  /// select sets it. Returns what the game will read: `A`, `B`, `save`, or
  /// null for Ep101. The save file creator's steps are [_saveCreatorStart]'s.
  String? bootEpisode(
    String episodeSet, {
    String choices = 'random',
    int? jesse,
  }) {
    initEngine();
    _seedMenuState(episodeSet);
    final used = season.newGameSave != null
        ? _saveCreatorStart(episodeSet, choices, jesse)
        : _menuStartEpisode(episodeSet, choices, jesse);
    // The menu's frames would have merged the input maps its scripts
    // activated (frame step 6), so its ResetGame finds them active and
    // InputMapperDeactivateAll turns them off; the episode's state
    // activates its own.
    input.mergePending();
    // The menu's ResetGame (SubProject_Switch): the menu state's scenes
    // (and the adds its scripts queued: the menu's frames would have run
    // them), controllers, dialogs and Lua go before the first script.
    scenes.discardRequests();
    _teardown();
    _startEpisode(episodeSet);
    return used;
  }

  /// The episode number of [episodeSet] (`Episode - Number` % 100: 102 →
  /// 2), else its trailing digit.
  int episodeNumber(String episodeSet) {
    final v = runtime.props
        .resource('$episodeSet.prop')
        ?.get(symbolOfLua('Episode - Number'))
        ?.value;
    if (v is num) return v.toInt() % 100;
    final m = RegExp(r'(\d)$').firstMatch(episodeSet);
    return m == null ? 1 : int.parse(m[1]!);
  }

  /// What the menu does between Episode Select and the episode's reset,
  /// in a system script state as the menu's (docs/formats/
  /// lua-and-resdesc.md "Episode boot"): for a later episode, unless
  /// [choices] is `save`, Menu_EpisodeSelect_GenerateChoices(n)
  /// (Menu_EpisodeSelect.lua; [choices] `A`/`B` first set the slot's
  /// Generated Choices ID to 1/2, which it keeps); then
  /// Menu_EpisodeSelect_StartEpisode(n)'s CheckSkipped and SetEpisode, and
  /// Menu_StartEpisode(n)'s EventLog_Start and "Begin Episode" (Menu_Main
  /// .lua). The UI steps (diorama chores, scene hides) are left out.
  /// A [jesse] runs Menu_CharacterSelect_Complete's `PlayerChoice_Set`
  /// first, as Play's character select does for a slot without a choice.
  String? _menuStartEpisode(String episodeSet, String choices, int? jesse) {
    final n = episodeNumber(episodeSet);
    final mode = switch (choices.toLowerCase()) {
      'a' => 'A',
      'b' => 'B',
      'save' => 'save',
      _ => 'random',
    };
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    final r = lua.sm.doString('''
      require("SaveLoad.lua")
      local n, mode, jesse = $n, "$mode", ${jesse ?? 'nil'}
      if jesse then
        require("PlayerChoice.lua")
        PlayerChoice_Set(jesse)
      end
      if n > 1 and mode ~= "save" then
        if mode == "A" then SaveLoad_SetSlotValue("Generated Choices ID", 1) end
        if mode == "B" then SaveLoad_SetSlotValue("Generated Choices ID", 2) end
        -- Menu_EpisodeSelect_GenerateChoices(n)
        CreateEventLogEvent("Randomized Choices", "true")
        local episodesSkipped = ""
        local finishedEpisodes = {}
        local log = FileSetExtension(EventLog_GetLogName(), "estore")
        if ResourceExists(log) then
          local logdata = QueryEventLog(log, {{tag = "End Episode"}})
          if logdata then
            for i, v in ipairs(logdata) do
              table.insert(finishedEpisodes, v.data)
            end
          end
        end
        for i = 1, n - 1 do
          local finished = false
          for j, v in ipairs(finishedEpisodes) do
            if v == i then
              finished = true
              break
            end
          end
          if not finished then
            episodesSkipped = episodesSkipped .. "," .. i
          end
        end
        SaveLoad_SetSlotValue("Episodes Skipped", episodesSkipped)
        local path = SaveLoad_GetSlotValue("Generated Choices ID")
        if path == nil or path == 0 then
          SaveLoad_SetSlotValue("Generated Choices ID", RandomInt(1, 2))
        end
      end
      -- Menu_EpisodeSelect_StartEpisode(n): CheckSkipped, SetEpisode
      local episodeSkipped = SaveLoad_GetSlotValue("Episodes Skipped") or ""
      if n == 1 and string.match(episodeSkipped, 1) then
        SaveLoad_SetSlotValue("Episodes Skipped", "")
        SaveLoad_SetSlotValue("Generated Choices ID", 0)
      elseif string.match(episodeSkipped, n) then
        SaveLoad_SetSlotValue("Episodes Skipped",
          string.sub(episodeSkipped, 1, string.find(episodeSkipped, ",?" .. n) - 1))
      end
      if PropertyGet("user.prop", "Licensed") then
        SaveLoad_SetEpisode(n)
      end
      -- Menu_StartEpisode(n)
      local slot = SaveLoad_GetSlot()
      EventLog_Start(slot)
      EventLog_SetNonPurgable(slot, true)
      CreateEventLogEvent("Begin Episode", "$episodeSet", true)
      return tostring(SaveLoad_GetSlotValue("Episodes Skipped") or ""),
        tostring(SaveLoad_GetSlotValue("Generated Choices ID") or 0)
    ''');
    if (n <= 1) return null;
    final skipped = r.isNotEmpty ? r[0] : '';
    final id = r.length > 1 ? double.tryParse(r[1])?.toInt() ?? 0 : 0;
    // ChoiceStats reads the shipped log only for skipped episodes; with
    // none skipped (the slot finished the earlier ones) it reads the
    // slot's own log.
    final used = skipped.isEmpty
        ? 'save'
        : id == 2
        ? 'B'
        : 'A';
    log(
      'episode start: $episodeSet, choices $choices → $used '
      '(Episodes Skipped "$skipped", Generated Choices ID $id)',
    );
    return used;
  }

  /// Continue as the main menu does: the menu's state
  /// where the store lacks it; then, in a script state as the menu's own
  /// (ScriptManager_Init(1,1): the system scripts), Menu_Main's require of
  /// SaveLoad.lua and its Continue, `SaveLoad_AutoLoad()` on the current
  /// slot, or with [save] (a save bundle) `SaveLoad_Load(save)` as the
  /// saves menu loads one (→ LoadGame, processed next frame). True when
  /// there was that save; else a new game of [episodeSet].
  bool bootContinue(String episodeSet, {String? save}) {
    initEngine();
    _seedMenuState(episodeSet);
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    lua.sm.doString('require("SaveLoad.lua")');
    final bool has;
    if (save != null) {
      has = resources.saveGames.containsKey(save.toLowerCase());
    } else {
      final r = lua.sm.doString(
        'return tostring(SaveLoad_GetLatestSave() ~= nil)',
      );
      has = r.isNotEmpty && r.first == 'true';
    }
    if (!has) {
      log('continue: no save ${save ?? 'in the current slot'}; a new game');
      _startEpisode(episodeSet);
      return false;
    }
    lua.sm.doString(
      save == null
          ? 'SaveLoad_AutoLoad()'
          : 'SaveLoad_Load("${save.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}")',
    );
    preloader?.warm();
    return true;
  }

  /// A game save of this moment into [store] as [bundle] (the exe's
  /// SaveGameToBundle: default.save, the moved agents, the runtime sets),
  /// for a debug save to fall back on when its route no longer replays
  /// The live store is left as it was.
  void saveMoment(UserStore store, {String bundle = '_mcsm_moment.bundle'}) {
    resources.bundles[bundle] = {};
    resources.resourceLocations[bundle] = '<user>';
    try {
      saveGameToBundle(lua, bundle);
      store.save(this, bundle);
    } finally {
      resources.bundles.remove(bundle);
      resources.saveGames.remove(bundle);
      resources.resourceLocations.remove(bundle);
    }
  }

  /// Boots into the store's [bundle] as LoadGame does: the
  /// menu's state, then the load request, processed next frame — the saved
  /// script reruns loaded with its logic, locations and resource sets.
  /// False (and a new game) when the store has no such save.
  bool bootLoadGame(String episodeSet, String bundle) {
    initEngine();
    _seedMenuState(episodeSet);
    final name = bundle.toLowerCase();
    if (!resources.saveGames.containsKey(name)) {
      log('load: no save $bundle; a new game');
      _startEpisode(episodeSet);
      return false;
    }
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    render.hold(3);
    requestLoadGame(name);
    preloader?.warm();
    return true;
  }

  void _startEpisode(String episodeSet) {
    final config = runtime.props.resource('$episodeSet.prop');
    final first = config?.get(symbolOfLua('Episode - First Script'))?.value;
    if (first is! String || first.isEmpty) {
      throw StateError('$episodeSet.prop has no "Episode - First Script"');
    }
    // S1's names the script bare, S2's with its extension
    // (Minecraft201.prop: PreviouslyOnMC201.lua).
    final script = first.toLowerCase().endsWith('.lua') ? first : '$first.lua';
    loadScript(script, loaded: false);
    preloader?.warm();
  }

  /// The shipped debug menu's buttons (DebugMenu.lua): Episode_Init's
  /// `DebugMenu_AddButton(column, row, text, script, command)` calls (S2's
  /// have no row: `(column, text, script, command)`, a button's row its
  /// place in its column), read
  /// in a system script state with EpisodeSystem.lua (which requires the
  /// episode's Episode.lua) by a collector in place of the menu's own.
  /// Headings have no script. Uses this session (call it on a fresh one).
  /// The slice's episode is the current sub-project, as when its debug
  /// menu shows: EpisodeSystem requires Episode.lua only from
  /// SubProject_GetCurrent(), which a store's prefs otherwise leave as
  /// "Menu" after a played episode (the launcher listed no buttons).
  List<DebugMenuEntry> debugMenuEntries() {
    initEngine();
    if (slice.episodeSet case final set?) _seedMenuState(set);
    _init(system: true, engine: true, loaded: false);
    // Episode_Init doesn't return to the chunk (its tail yields or errors
    // outside a thread), so the buttons are collected into a global and
    // read back by a second chunk.
    lua.sm.doString(r'''
      require("EpisodeSystem.lua")
      MCSM_DEBUG_MENU = {}
      local rows = {}
      DebugMenu_AddButton = function(c, r, text, script, cmd)
        if type(r) ~= "number" then
          rows[c] = (rows[c] or 0) + 1
          r, text, script, cmd = rows[c], r, text, script
        end
        local out = MCSM_DEBUG_MENU
        out[#out+1] = table.concat({tostring(c), tostring(r), tostring(text),
          script or "", cmd or ""}, "\1")
      end
      Episode_Init()
    ''');
    final r = lua.sm.doString(
      r'return table.concat(MCSM_DEBUG_MENU or {}, "\2")',
    );
    if (r.isEmpty || r.first.isEmpty) return const [];
    return [
      for (final line in r.first.split('\u0002'))
        if (line.split('\u0001') case [
          final c,
          final row,
          final text,
          final script,
          final cmd,
        ])
          DebugMenuEntry(
            int.tryParse(c) ?? 0,
            int.tryParse(row) ?? 0,
            text,
            script.isEmpty ? null : script,
            cmd.isEmpty ? null : cmd,
          ),
    ];
  }

  void bootDebugEntry(String episodeSet, String script, String? command) {
    initEngine();
    _seedMenuState(episodeSet);
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    lua.sm.doString('require("EpisodeSystem.lua")');
    // The menu is pressed in a running game: Logic.lua's
    // SceneAdd("logic", "LogicInit") has opened the logic scene, so the
    // command's LogicSet calls have the logic props.
    for (var i = 0; i < 10; i++) {
      final r = lua.sm.doString('return tostring(SceneIsActive("logic"))');
      if (r.isNotEmpty && r.first == 'true') break;
      tick();
    }
    if (season.newGameSave != null) _debugPreviousSeasonSave();
    if (command != null && command.isNotEmpty) lua.sm.doString(command);
    lua.sm.doString('Callback_DebugMenuLoadScript:Run(${_luaQuote(script)})');
    loadScript(script.endsWith('.lua') ? script : '$script.lua', loaded: false);
    preloader?.warm();
  }

  /// Boots the season's own main menu as the title screen's Press Start
  /// opens it. The menu's state and the title's content update run in a
  /// system script state, then `SubProject_Switch("Menu", "Menu_Main.lua")`
  /// requests the reset that boots Menu_Main.lua with its key art scene at
  /// frame step 10. Only the key art and the other scenery are drawn.
  void bootMainMenu(String episodeSet) {
    sceneryOnly = true;
    initEngine();
    _seedMenuState(episodeSet);
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    lua.sm.doString(
      'require("SubProject.lua") SubProject_Switch("Menu", "Menu_Main.lua")',
    );
    preloader?.warm();
  }

  static String _luaQuote(String s) =>
      '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

  /// A scene entered as the shipped debug menu enters it (Episode.lua's
  /// buttons, DebugMenu_OnPressButton): the menu's state, the button's
  /// LogicSet values on `logic_game`, `Script - Previous` = "DebugMenu"
  /// (GameOverrides.lua OnDebugMenuLoadScript), then `LoadScript` of the
  /// scene's script. For tests and route authoring of later scenes.
  void bootDebugScene(
    String episodeSet,
    String script, {
    Map<String, Object> logic = const {},
  }) {
    initEngine();
    _seedMenuState(episodeSet);
    void write(PropSet set, String key, Object value) {
      final crc = symbolOfLua(key);
      if (set.has(crc)) {
        lua.writeProp(set, crc, value);
      } else {
        set.setLocal(crc, inferPropType(value), value);
      }
    }

    for (final MapEntry(:key, :value) in logic.entries) {
      write(agentProps('logic_game'), key, value);
    }
    write(agentProps('logic_script'), 'Script - Previous', 'DebugMenu');
    loadScript(script.endsWith('.lua') ? script : '$script.lua', loaded: false);
    preloader?.warm();
  }

  /// `ScriptManager_Init(1,1)` then `RunScriptFile(script)` on the main
  /// state. A LoadScript issued in here waits for the next update.
  void _reset(String script, bool loaded) {
    markScript(script, loaded: loaded);
    _init(system: true, engine: true, loaded: loaded);
    lua.runFile(script.contains('.') ? script : '$script.lua');
  }
}
