part of 'probe_run.dart';

extension _ProbeDrive on ProbeRun {
  double? _beforeTick() {
    double? dt;
    if (replaying) {
      dt = replay!.beforeTick(s);
      if (dt == null) {
        replaying = false;
        marks.add('${s.runtime.time.toStringAsFixed(1)} route ended');
        s.controls.hostCursor = null;
        s.controls.keysDown.clear();
      }
    }
    if (!replaying) _drive();
    _deathPress();
    _popup();
    _steer();
    _freeBuild();
    _statsContinue();
    return dt;
  }

  void _drive() {
    var heldKey = this.heldKey;
    if (god) s.godMode = true;
    s.controls.focused = true;
    script.beforeTick();
    // The pause menu's round trip is under way: no other presses.
    if (pause.step == 0) pilot.beforeTick();
    release.forEach(s.post);
    release.clear();
    releaseAt.removeWhere((r) {
      if (s.runtime.time < r.$1) return false;
      s.post(r.$2);
      return true;
    });
    // Chored movement (ChoredMovement.lua: Jesse moves along a chore
    // while a direction relative to the camera is held): hold W, D, S or
    // A in turn until the chore's time advances.
    if (freewalk != null || personOn) {
      final r = lua(
        'local c = ChoredMovement_IsActive and ChoredMovement_IsActive() '
        'and Game_IsPlayMode() '
        'and not SceneIsActive("ui_combat") '
        'and ChoredMovement_GetController() '
        'if c then return tostring(ControllerGetTime(c)) end return ""',
      );
      final cm = r.isEmpty ? null : double.tryParse(r.first.toString());
      final t = s.runtime.time;
      if (cm == null) {
        if (heldKey case final k?) {
          s.controls.keysDown.remove(k);
          s.post(InputEvent(k, 1));
          heldKey = null;
        }
      } else if (heldKey == null || t - heldSince > 1.0) {
        if (heldKey != null && cm <= heldAt + 0.01) {
          s.controls.keysDown.remove(heldKey);
          s.post(InputEvent(heldKey, 1));
          moveKey = (moveKey + 1) % 4;
          heldKey = null;
        }
        if (heldKey == null) {
          heldKey = const [0x57, 0x44, 0x53, 0x41][moveKey];
          s.controls.keysDown.add(heldKey);
          s.post(InputEvent(heldKey, 0));
        }
        heldSince = t;
        heldAt = cm;
      }
    }
    if (combat) {
      final r = lua('return tostring(SceneIsActive("ui_combat"))');
      final t = s.runtime.time;
      if (r.isNotEmpty && r.first == 'true') {
        if (combatSince < 0) {
          combatSince = t;
          nextClick = 0;
        }
        // A 1.5 s hold, then 0.5 s up: the bow fires on release only
        // once its charge chore end-pauses (WeaponRanged:AttackRelease;
        // a short click rewinds it), the sword swings on the press.
        const cycle = [(0.0, 0), (1.5, 1)];
        const period = 2.0;
        // A fight's plates (--stand, or those the scene script answers):
        // while walking to or standing on one the button stays up (a held
        // attack roots Jesse in its swing).
        final standing = _personStand();
        // nextClick counts the cycle's events played so far.
        while (true) {
          final (at, type) = cycle[nextClick % cycle.length];
          if (t - combatSince < (nextClick ~/ cycle.length) * period + at) {
            break;
          }
          nextClick++;
          if (!standing || type == 1) {
            s.post(InputEvent(0x1080, type, x: 0.5, y: 0.5));
          }
        }
        // A projectile a swing hits back (Ep203's ghast fireballs, Ep205's
        // snowballs: WeaponMelee's CheckHitEnemyProjectile) within reach:
        // a click as it comes, as a player swings at it.
        if (t - lastDeflect > 0.4) {
          final d = lua(deflectLua);
          if (d.isNotEmpty && d.first == 'true') {
            lastDeflect = t;
            marks.add('${t.toStringAsFixed(2)} combat: swing at a projectile');
            s.post(InputEvent(0x1080, 0, x: 0.5, y: 0.5));
            releaseAt.add((t + 0.1, InputEvent(0x1080, 1, x: 0.5, y: 0.5)));
          }
        }
        // S2's ranged enemies (Ep202's strays) keep their distance: out of a
        // sword's reach of the active target, path towards it each second,
        // as a player closes in.
        if (personOn) {
          if (!standing) _personApproach();
        } else if (!standing && t - lastApproach >= 1) {
          lastApproach = t;
          lua(approachLua);
        }
        if (t - combatSince > 20 && t - lastSwitch > 20) {
          lastSwitch = t;
          s.post(InputEvent(0x1081, 0, x: 0.5, y: 0.5));
          release.add(InputEvent(0x1081, 1, x: 0.5, y: 0.5));
        }
      } else {
        combatSince = -1;
      }
    }
    this.heldKey = heldKey;
  }

  void _deathPress() {
    // Death.lua's screen: Enter (Death.imap → Death_OnButtonPress, which
    // reloads the last checkpoint through SaveLoad_AutoLoad).
    if ((freewalk != null || personOn) && !replaying) {
      final t = s.runtime.time;
      final r = lua(
        'return tostring(Death_InProgress ~= nil and Death_InProgress() '
        'and SceneIsActive("ui_death"))',
      );
      if (r.isNotEmpty && r.first == 'true' && t - lastDeathPress > 2) {
        if (t - lastDeathPress > 10) {
          for (final (round, option) in takenSinceOpen) {
            deadly.add(round);
            tried['choice:$option'] = (tried['choice:$option'] ?? 0) + 1;
          }
          takenSinceOpen.clear();
        }
        lastDeathPress = t;
        marks.add('${t.toStringAsFixed(1)} death: Enter');
        s.post(InputEvent(13, 0));
        releaseAt.add((t + 0.3, InputEvent(13, 1)));
      }
    }
  }

  void _popup() {
    // The end of an episode (Menu_EndEpisode): a splash popup (the offline
    // stats notice, PlatformIsConnectedToInternet being false) waits for its
    // first button: a click on it, as a mouse player does (the keyboard has
    // no key for it in WidgetInputHandler.imap).
    var popupSince = this.popupSince;
    if ((freewalk != null || personOn) && !replaying) {
      final t = s.runtime.time;
      if (t - lastPopupCheck >= 0.5) {
        lastPopupCheck = t;
        final r = lua(
          'return tostring(SceneIsActive("ui_popupSplash.scene") '
          'and not SceneIsHidden("ui_popupSplash.scene"))',
        );
        if (r.isNotEmpty && r.first == 'true') {
          popupSince ??= t;
          if (t - popupSince > 1.5 && t - lastPopupPress > 3) {
            lastPopupPress = t;
            final p = agentScreenPos(s, 'ui_popupSplash_popupOption1_button');
            if (p != null) {
              marks.add('${t.toStringAsFixed(1)} popup: click');
              s.controls.hostCursor = (x: p.$1, y: p.$2);
              final at = s.pick(p.$1, p.$2);
              s.post(InputEvent(0x1080, 0, x: p.$1, y: p.$2, agent: at));
              releaseAt.add((
                t + 0.2,
                InputEvent(0x1080, 1, x: p.$1, y: p.$2, agent: at),
              ));
            }
          }
        } else {
          popupSince = null;
        }
      }
    }
    this.popupSince = popupSince;
  }

  void _statsContinue() {
    // S2's end of the episode: the stats screen's continue once the closing
    // credits have ended (Menu_Stats_EndEpisodeContinue, its button's
    // command), two seconds on.
    if (freewalk == null || replaying) return;
    final t = s.runtime.time;
    final r = lua(
      'return tostring(rawget(_G, "Menu_Stats_EndEpisodeContinue") ~= nil '
      'and rawget(_G, "Credits_IsPlaying") ~= nil and not Credits_IsPlaying() '
      'and AgentExists("ui_stats_reference") '
      // Only while a menu is up: Menu_Pop with none raises in Menu_Hide
      // with mbPopping left set, which locks the menu stack for good (the
      // upsell's wait after the next-time trailer then never ends).
      'and Menu_GetCurrentMenu() ~= nil and not Menu_StackMemberLocked())',
    );
    if (r.isEmpty || r.first != 'true') {
      statsSince = null;
      return;
    }
    final since = statsSince ??= t;
    if (t - since < 2) return;
    statsSince = t + 30;
    marks.add('${t.toStringAsFixed(1)} stats: continue');
    lua('ThreadStart(Menu_Stats_EndEpisodeContinue)');
  }

  void _freeBuild() {
    // A free build (S2's Build.lua, eModeFreeBuild): laid out to its design
    // a second after it opens when the inventory allows (designBuildLua),
    // else, or once built, completed as it stands, as the player's done
    // button does (Build_OnComplete runs the build's completion node).
    if (freewalk == null || replaying) return;
    final t = s.runtime.time;
    final r = lua(
      'return tostring(eModeFreeBuild ~= nil and Game_ModeIsOnStack ~= nil '
      'and Game_ModeIsOnStack(eModeFreeBuild))',
    );
    if (r.isEmpty || r.first != 'true') {
      if (buildSince != null) lua('MCSM_DB = nil');
      buildSince = null;
      return;
    }
    final since = buildSince ??= t;
    if (t - since < 1) return;
    final state = lua('return tostring(MCSM_DB)');
    final db = state.isEmpty ? 'nil' : '${state.first}';
    if (db == 'nil') {
      lua(designBuildLua);
      final now = lua(
        'return tostring(MCSM_DB) .. " " .. tostring(MCSM_DB_WHY)',
      );
      marks.add(
        '${t.toStringAsFixed(1)} free build: design ${now.firstOrNull}',
      );
      buildSince = t;
      return;
    }
    // A builder thread that errored stays `running`: given up after 60 s.
    if (db == 'running' && t - since < 60) return;
    if (db != 'skip' && db != 'reported') {
      marks.add('${t.toStringAsFixed(1)} free build: $db');
      lua('MCSM_DB = "reported"');
    }
    if (t - since < 1) return;
    buildSince = t + 9;
    marks.add('${t.toStringAsFixed(1)} free build: complete');
    lua('ThreadStart(Build_OnComplete)');
  }

  void _steer() {
    // A free run (Chase.lua: the QTE agent's "QTE - Player Movement
    // Script" Chase_Move, A/D move Jesse sideways): steer clear of the
    // enabled fail triggers ahead (Ep108's lava race: lava falls and the
    // hopscotch's missing stones), toward the nearest free lane.
    if ((freewalk != null || personOn) && !replaying) {
      final t = s.runtime.time;
      if (t - lastSteer >= 0.1) {
        lastSteer = t;
        final r = lua(steerLua);
        final want = switch (r.isEmpty ? '' : r.first.toString()) {
          'A' => 65,
          'D' => 68,
          _ => null,
        };
        if (want != steerKey) {
          if (steerKey case final k?) {
            s.controls.keysDown.remove(k);
            s.post(InputEvent(k, 1));
          }
          if (want != null) {
            s.controls.keysDown.add(want);
            s.post(InputEvent(want, 0));
            marks.add('${t.toStringAsFixed(1)} steer ${r.first}');
          }
          steerKey = want;
        }
      }
    }
  }
}

/// S2's combat: the player's active target ("Combat Character - Active
/// Target"), when over 2.2 m away, a path towards it.
const approachLua =
    'local j = Game_GetPlayer() '
    'if j and AgentHasProperty(j, "Combat Character - Active Target") '
    'and not Game_ModeIsOnStack(eModeQTE) then '
    'local n = AgentGetProperty(j, "Combat Character - Active Target") '
    'local a = n and n ~= "" and AgentFind(n) '
    'if a and VectorDistance(AgentGetWorldPos(j), AgentGetWorldPos(a)) > 2.2 '
    'then PathAgentTo(j, AgentGetWorldPos(a)) end end';
