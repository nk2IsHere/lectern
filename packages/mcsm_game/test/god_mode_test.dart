// A debug god mode (not the exe's; the player's toggle): the game's own
// switches, set before the frame's scripts run and recorded per frame so
// replays stay exact — the "Enable God Mode" pref (Struggle.lua mashes for
// the player); S1's combat player's post-hit invincibility window held open
// (Combat.lua skips hits on an agent with bCombatPostHitInvincibility);
// S2's combat player's stamina held full, and its "Is Invincible" on while
// a scene's own damaged function would take health past the pref.
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  test('on: the pref and the combat player\'s invincibility each frame; '
      'off: the pref cleared and the window left to Combat.lua', () {
    final f = SessionFixture();
    addTearDown(f.close);
    f.run('''
      PropertyCreate(AgentGetProperties("Hero"),
        "Combat Player - Hurt Box Agent", "string", "box")
      function probe()
        local a = AgentFind("Hero")
        local o = AgentFind("Other")
        rec(tostring(PropertyGet(GetPreferences(), "Enable God Mode")),
          tostring(a.bCombatPostHitInvincibility),
          tostring(a.combatHitTime == GetTotalTime()),
          tostring(o.bCombatPostHitInvincibility))
      end
    ''');
    f.session.godMode = true;
    f.tick();
    f.run('probe()');
    expect(f.out.last, 'true true true nil');
    f.session.godMode = false;
    f.tick();
    f.run('probe()');
    expect(f.out.last.split(' ').first, 'false');
  });

  test('S2\'s combat player: stamina held full; invincible only while a '
      'scene\'s own damaged function is set', () {
    final f = SessionFixture();
    addTearDown(f.close);
    f.run('''
      local p = AgentGetProperties("Hero")
      PropertyCreate(p, "Combat Player - Stamina Max", "float", 100)
      PropertyCreate(p, "Combat Player - Current Stamina", "float", 40)
      PropertyCreate(p, "Combat Character - Is Invincible", "bool", false)
      PropertyCreate(p, "Combat Character - Damaged Function", "string",
        "CombatPlayer_Damaged")
      function probe()
        rec(tostring(AgentGetProperty("Hero",
            "Combat Player - Current Stamina")),
          tostring(AgentGetProperty("Hero",
            "Combat Character - Is Invincible")))
      end
    ''');
    String probe() {
      f.run('probe()');
      return f.out.last;
    }

    f.tick();
    expect(probe(), '40 false');
    f.session.godMode = true;
    f.tick();
    expect(probe(), '100 false');
    f.run('''
      AgentSetProperty("Hero", "Combat Player - Current Stamina", 90)
      AgentSetProperty("Hero", "Combat Character - Damaged Function",
        "Scene_PlayerDamaged")
    ''');
    f.tick();
    expect(probe(), '100 true');
    // The scene gives the function back: god mode's invincibility ends.
    f.run('''
      AgentSetProperty("Hero", "Combat Character - Damaged Function",
        "CombatPlayer_Damaged")
    ''');
    f.tick();
    expect(probe(), '100 false');
    // Off while it holds: released; a dodge's own stays.
    f.run('''
      AgentSetProperty("Hero", "Combat Character - Damaged Function",
        "Scene_PlayerDamaged")
    ''');
    f.tick();
    expect(probe(), '100 true');
    f.session.godMode = false;
    f.tick();
    expect(probe(), '100 false');
    f.run('''
      AgentSetProperty("Hero", "Combat Character - Is Invincible", true)
      AgentSetProperty("Hero", "Combat Player - Current Stamina", 50)
    ''');
    f.session.godMode = true;
    f.tick();
    f.session.godMode = false;
    f.tick();
    expect(probe(), '100 true');
  });

  test('godNoMash keeps the pref off under god mode, and is recorded', () {
    final f = SessionFixture();
    addTearDown(f.close);
    final rec = InputRecorder(f.session, seed: 1);
    String pref() {
      f.run('rec(tostring(PropertyGet(GetPreferences(), "Enable God Mode")))');
      return f.out.last;
    }

    f.session.godMode = true;
    f.tick();
    expect(pref(), 'true');
    f.session.godNoMash = true;
    f.tick();
    expect(pref(), 'false');
    f.session.godNoMash = false;
    f.tick();
    expect(pref(), 'true');
    final g = SessionFixture();
    addTearDown(g.close);
    final replay = InputReplay.parse(rec.toJsonLines());
    final seen = <bool>[];
    for (var i = 0; i < 3; i++) {
      replay.beforeTick(g.session);
      seen.add(g.session.godNoMash);
    }
    expect(seen, [false, true, false]);
  });

  test('recorded per frame and replayed', () {
    final f = SessionFixture();
    addTearDown(f.close);
    final rec = InputRecorder(f.session, seed: 1);
    f.tick();
    f.session.godMode = true;
    f.tick();
    final g = SessionFixture();
    addTearDown(g.close);
    final replay = InputReplay.parse(rec.toJsonLines());
    replay.beforeTick(g.session);
    expect(g.session.godMode, isFalse);
    replay.beforeTick(g.session);
    expect(g.session.godMode, isTrue);
  });
}
