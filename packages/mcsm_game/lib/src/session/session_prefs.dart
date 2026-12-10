part of 'session.dart';

// The prefs the session writes itself: the debug god mode, Render Quality,
// the final anti-aliasing and the device's window sizes.
extension GameSessionPrefs on GameSession {
  void _applyGodMode() {
    final crc = symbolOfLua('Enable God Mode');
    final pref = godMode && !godNoMash;
    if (prefs.has(crc)) {
      lua.writeProp(prefs, crc, pref);
    } else {
      prefs.setLocal(crc, 'bool', pref);
    }
    final wasOn = _godWasOn;
    _godWasOn = godMode;
    if (!godMode && !wasOn) return;
    if (!identical(_godLua, lua)) {
      _godLua = lua;
      final fns = _loadGodChunk();
      _godFn = fns.firstOrNull;
      _godFn2 = fns.length > 1 ? fns[1] : null;
      _godOff2 = fns.length > 2 ? fns[2] : null;
    } else if (_godFn2 == null) {
      // Restored from a snapshot, which holds only the first function: the
      // chunk again for S2's two, its objects taking no ids, so the ids
      // the game's own objects get next (its tables' pointer hashes) stay
      // the recorded run's.
      final next = luaNextId;
      final fns = _loadGodChunk();
      luaNextId = next;
      _godFn2 = fns.length > 1 ? fns[1] : null;
      _godOff2 = fns.length > 2 ? fns[2] : null;
    }
    _godClocksHold();
    for (final scene in scenes.active) {
      for (final a in scene.agents) {
        if (!a.alive) continue;
        if (a.godAt != _godGen) {
          // The props keep their inherited answers (PropSet.get), so these
          // reads walk no parents while the class keys hold.
          final props = propsOf(a);
          a
            ..godKind = props.has(_godPlayer)
                ? 1
                : props.has(_godPlayer2)
                ? 2
                : 0
            ..godAt = _godGen;
        }
        final fn = switch (a.godKind) {
          1 => godMode ? _godFn : null,
          2 => godMode ? _godFn2 : _godOff2,
          _ => null,
        };
        if (fn == null) continue;
        lua.sm.pcallMain(fn, [a.name]);
        _godClocksHold();
      }
    }
  }

  /// Starts a new generation of the agents' god mode answers unless the
  /// property store's structure, the writes of both player keys, the live
  /// agents and the snapshot reads are as the last check found them. An
  /// agent's answer holds within one generation.
  void _godClocksHold() {
    final store = runtime.props;
    final k1 = _godKey1 ??= store.keyClockOf(_godPlayer);
    final k2 = _godKey2 ??= store.keyClockOf(_godPlayer2);
    final c = _godClocks;
    final struct = store.structClock, live = scenes.liveVersion;
    final reads = runtime.slice.snapReads;
    if (c[0] == struct &&
        c[1] == k1.count &&
        c[2] == k2.count &&
        c[3] == live &&
        c[4] == reads) {
      return;
    }
    c
      ..[0] = struct
      ..[1] = k1.count
      ..[2] = k2.count
      ..[3] = live
      ..[4] = reads;
    _godGen++;
  }

  List<Object?> _loadGodChunk() => lua.sm.pcallMain(
    lua.vm.load(utf8.encode(_godChunk), '=godmode'),
    const [],
  );

  /// A combat player: S1's combat_player.prop, S2's combatPlayer.prop.
  static final _godPlayer = symbolOfLua('Combat Player - Hurt Box Agent');
  static final _godPlayer2 = symbolOfLua('Combat Player - Stamina Max');

  /// God mode's own writes on a combat player, by name: S1's, S2's, and
  /// S2's undone when god mode goes off. Its own invincibility ends with
  /// the scene's damaged function (back to false, the key's default in
  /// CombatCharacter.lua, as a cancelled dodge sets it).
  static const _godChunk = '''
    local kStamina = "Combat Player - Current Stamina"
    local kInvincible = "Combat Character - Is Invincible"
    local own = function(a)
      return AgentGetProperty(a, "Combat Character - Damaged Function")
        ~= "CombatPlayer_Damaged"
    end
    local release = function(a)
      if a.bGodInvincible then
        a.bGodInvincible = nil
        AgentSetProperty(a, kInvincible, false)
      end
    end
    return function(name)
      local a = AgentFind(name)
      if a then
        a.bCombatPostHitInvincibility = true
        a.combatHitTime = GetTotalTime()
      end
    end, function(name)
      local a = AgentFind(name)
      if not a then return end
      local max = AgentGetProperty(a, "Combat Player - Stamina Max")
      local now = AgentGetProperty(a, kStamina)
      if max and now and now < max then AgentSetProperty(a, kStamina, max) end
      if own(a) then
        if not AgentGetProperty(a, kInvincible) then
          AgentSetProperty(a, kInvincible, true)
          a.bGodInvincible = true
        end
      else
        release(a)
      end
    end, function(name)
      local a = AgentFind(name)
      if a then release(a) end
    end
  ''';

  /// The prefs key S1 keeps the setting in.
  static final renderQualityKey = symbolOfLua('Render Quality');

  /// `RenderSetCurQualityLevel(value)`: ftol(value) < 7 → 1 (see
  /// formats/telltale/visual/post.md, "Lua API").
  void setRenderQuality(num value) {
    display.renderQuality = renderQualityLevelOf(value);
  }

  /// The level a prefs-scale value selects.
  static int renderQualityLevelOf(num value) =>
      (value.isFinite ? value.truncate() : 0) < 7 ? 1 : 0;

  /// The prefs' Render Quality (the parent's 7 unless the store holds one).
  int get renderQualityPref => switch (prefs.get(renderQualityKey)?.value) {
    final num n => n.toInt(),
    _ => 7,
  };

  /// The prefs keys of the final anti-aliasing: `FX anti-aliasing` (default
  /// true in project_gamewindow.prop; the Graphics menu's "aa" toggle) and
  /// `FX anti-aliasing Type` (default 0); see formats/telltale/visual/
  /// post.md, "The final pass is chosen from the prefs".
  static final fxAntiAliasingKey = symbolOfLua('FX anti-aliasing');
  static final fxAntiAliasingTypeKey = symbolOfLua('FX anti-aliasing Type');

  /// The frame's final anti-aliasing as the exe picks its post entry:
  /// with the prefs' `FX anti-aliasing` on, SMAA (entry 0x11) at level 0
  /// with type 0, else FXAA (0x12); off, a plain copy (0x13).
  FinalAntiAliasing get finalAntiAliasing => finalAntiAliasingFor(
    prefOn: switch (prefs.get(fxAntiAliasingKey)?.value) {
      final bool b => b,
      _ => true,
    },
    type: switch (prefs.get(fxAntiAliasingTypeKey)?.value) {
      final num n => n.toInt(),
      _ => 0,
    },
    level: display.renderQuality,
  );

  /// The player's Render Quality control (S1 has none in its menus; S2's
  /// graphics menu writes the same pref, saves the prefs and applies the
  /// level at once): writes [value] to the prefs as a local key, saves
  /// them to the user store (`SavePrefs`; nothing without a writable
  /// store) and applies the level now. Clears [renderQualityPin].
  void changeRenderQuality(int value) {
    if (prefs.has(renderQualityKey)) {
      lua.writeProp(prefs, renderQualityKey, value.toDouble());
    } else {
      prefs.setLocal(renderQualityKey, 'int32', value);
    }
    savePrefs();
    display.renderQualityPin = null;
    setRenderQuality(value);
  }

  /// `SavePrefs()` (see formats/telltale/visual/post.md, "No menu control in
  /// S1"): writes `prefs.prop` to the store; true (the in-memory store keeps
  /// it). The debug god mode's own write of "Enable God Mode" is left out
  /// while it is on.
  bool savePrefs() {
    store?.save(this, 'prefs.prop');
    return true;
  }

  /// A graphics pref the player set outside the game's menus (the F1
  /// panel's "Render - …" choices): written as S2's Options menu writes its
  /// toggles (`PropertySet` on the prefs, so the key's callbacks run; a
  /// local int key when the prefs lack it), saved, and recorded as a host
  /// change the replay makes again (formats/s2 Menu_Options.lua's
  /// ListToggles over "Render - HBAO Platform Preset", "Render - DOF
  /// Quality", "Render - Bokeh Quality"). A null [value] removes the
  /// player's own value, so the default (or the renderer's size default)
  /// holds again.
  void hostPref(String key, num? value) {
    final crc = symbolOfLua(key);
    if (value == null) {
      prefs.removeKey(crc);
    } else if (prefs.has(crc)) {
      lua.writeProp(prefs, crc, value.toDouble());
    } else {
      prefs.setLocal(crc, 'int32', value.toInt());
    }
    savePrefs();
    onHostChange?.call(HostChange.pref(key, value));
  }

  /// The player's Render Quality control (the F1 panel): [changeRenderQuality]
  /// as a host change the input recorder keeps.
  void hostRenderQuality(int value) {
    changeRenderQuality(value);
    onHostChange?.call(HostChange.renderQuality(value));
  }

  /// The host's window, in pixels: the device, and the prefs' "Window
  /// Size" and "Fullscreen Size" (the exe creates its window from them, so
  /// they always agree; Menu_Main_Start and AspectRatio.lua's prefs
  /// callback set the menus' aspect from them).
  void setDevice(int width, int height) {
    if (width <= 0 || height <= 0) return;
    display.deviceWidth = width;
    display.deviceHeight = height;
    _writeDevicePrefs();
  }

  static final _windowSizeKeys = [
    symbolOfLua('Window Size'),
    symbolOfLua('Fullscreen Size'),
  ];

  void _writeDevicePrefs() {
    final v = [display.deviceWidth.toDouble(), display.deviceHeight.toDouble()];
    for (final k in _windowSizeKeys) {
      final cur = prefs.get(k);
      if (cur == null) continue;
      if (cur.value case [
        final num x,
        final num y,
      ] when x == v[0] && y == v[1]) {
        continue;
      }
      prefs.set(k, v);
    }
  }
}
