// The autopilot's patient play of a struggle (the player's live autopilot):
// a lead-in, then presses that keep the struggle's percentage on a ramp
// instead of filling it as fast as the keys go, with god mode's own mashing
// kept out (GameSession.godNoMash). The struggle here is S2's
// (StruggleQTE.lua's keys), its DoTheMash stood in by the test.
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show luaNextId;
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  const dt = 1 / 30;

  SessionFixture struggle() {
    final f = SessionFixture();
    addTearDown(f.close);
    f.run('''
      local p = AgentGetProperties("Hero")
      PropertyCreate(p, "Struggle - Enabled", "bool", true)
      PropertyCreate(p, "Struggle - Current Percentage", "float", 0.25)
      function mash()
        local now = PropertyGet(p, "Struggle - Current Percentage")
        PropertySet(p, "Struggle - Current Percentage", now + 0.08)
      end
      function percent()
        rec(tostring(PropertyGet(p, "Struggle - Current Percentage")))
      end
    ''');
    return f;
  }

  /// Plays the struggle until it is full; the presses' times from its start.
  List<double> play(SessionFixture f, Autopilot pilot, {bool? noMash}) {
    final s = f.session;
    final t0 = s.runtime.time;
    final at = <double>[];
    for (var i = 0; i < 400; i++) {
      final before = pilot.mashes;
      pilot.beforeTick();
      if (noMash != null) expect(s.godNoMash, noMash);
      if (pilot.mashes > before) {
        at.add(s.runtime.time - t0);
        f.run('mash() percent()');
        if (double.parse(f.out.last) >= 1) break;
      }
      s.tick(dt);
    }
    return at;
  }

  test('patient: a lead-in, then the percentage on a ramp', () {
    final f = struggle();
    final at = play(f, Autopilot(f.session, patient: true), noMash: true);
    expect(at.first, closeTo(Autopilot.struggleLeadIn, 2 * dt));
    // Ten presses of 0.08 fill it from 0.25: over the ramp's time, not in
    // the second the keys alone would take.
    expect(at.length, 10);
    expect(
      at.last - at.first,
      inInclusiveRange(0.7 * Autopilot.struggleTime, Autopilot.struggleTime),
    );
    // Never so long without a press that the struggle falls back.
    for (var i = 1; i < at.length; i++) {
      expect(at[i] - at[i - 1], lessThanOrEqualTo(Autopilot.keepAlive + dt));
    }
  });

  test('its own Lua takes no Lua object ids (a replay runs no autopilot)', () {
    final f = struggle();
    final pilot = Autopilot(f.session, patient: true);
    for (var i = 0; i < 40; i++) {
      final ids = luaNextId;
      pilot.beforeTick();
      expect(luaNextId, ids, reason: 'frame $i');
      f.session.tick(dt);
    }
  });

  test('patient: the struggle over, god mode\'s pref is free again', () {
    final f = struggle();
    final pilot = Autopilot(f.session, patient: true)..beforeTick();
    expect(f.session.godNoMash, isTrue);
    f.run(
      'PropertySet(AgentGetProperties("Hero"), "Struggle - Enabled", false)',
    );
    pilot.beforeTick();
    expect(f.session.godNoMash, isFalse);
  });

  test('patient: after a struggle that was not won, flat out until one is', () {
    final f = struggle();
    final pilot = Autopilot(f.session, patient: true);
    void end({required bool won}) {
      f.run('''
        local p = AgentGetProperties("Hero")
        if not PropertyExists(p, "Struggle - Won") then
          PropertyCreate(p, "Struggle - Won", "bool", false)
        end
        PropertySet(p, "Struggle - Won", $won)
        PropertySet(p, "Struggle - Enabled", false)
      ''');
      pilot.beforeTick();
      f.session.tick(dt);
      f.run('''
        local p = AgentGetProperties("Hero")
        PropertySet(p, "Struggle - Current Percentage", 0.25)
        PropertySet(p, "Struggle - Enabled", true)
      ''');
    }

    // Lost (the escape's swim struggle drowned Jesse at the ramp's pace):
    // the retry is mashed from its first frame, with god mode's own
    // mashing let in.
    pilot.beforeTick();
    end(won: false);
    final retry = play(f, pilot, noMash: false);
    expect(retry.first, 0);
    expect(retry.last, lessThan(1.2));
    // Won: the next one is paced again.
    end(won: true);
    final next = play(f, pilot, noMash: true);
    expect(next.first, closeTo(Autopilot.struggleLeadIn, 2 * dt));
  });

  test('quick: every mash interval from the first frame', () {
    final f = struggle();
    final at = play(f, Autopilot(f.session), noMash: false);
    expect(at.first, 0);
    expect(at.length, 10);
    expect(at.last, lessThan(1.2));
  });
}
