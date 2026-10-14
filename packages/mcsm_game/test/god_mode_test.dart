// A debug god mode (not the exe's; the player's toggle): S1's own switches —
// the "Enable God Mode" pref (Struggle.lua mashes for the player) and the
// combat player's post-hit invincibility window (Combat.lua skips hits on
// an agent with bCombatPostHitInvincibility) held open — set before the
// frame's scripts run; recorded per frame so replays stay exact.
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
