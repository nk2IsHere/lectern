@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'places.dart';
import 'street.dart';

/// The spiders of Xara's town.
void main() {
  final skip = noPlace(cave);
  setUpAll(registerStreet);

  /// The fight with one spider alone, which has much health.
  (GameSession, Fight, Foe) one() {
    final g = sessionIn(cave, 'cs_radarRuns', at: 4);
    while (fightOf(g) == null && g.clock < 40) {
      g.tick(1 / 60);
    }
    g.lua.sm.doString('''
for i = 1, 5 do
  for _, n in ipairs({"Spider" .. i, "Zombie" .. i}) do
    if n ~= "Spider1" then
      AgentSetProperty(n, "Combat Character - Enabled", false)
      AgentHide(n, true)
    end
  end
end
AgentSetProperty("Spider1", "Health - Current", 99)''');
    g.tick(1 / 60);
    final f = fightOf(g)!;
    return (g, f, f.foes.single);
  }

  /// Turns the look to [o] and holds [keys].
  void sees(GameSession g, Fight f, Foe o, [List<int> keys = const []]) {
    final to = math.atan2(o.x - f.follow.x, o.z - f.follow.z);
    final turn = wrapAngle(to - f.follow.yaw) * 0.12 / math.pi;
    g.controls
      ..keysDown.clear()
      ..keysDown.addAll(keys)
      ..hostCursor = (x: 0.5 - turn.clamp(-0.06, 0.06), y: 0.5);
    g.tick(1 / 60);
  }

  /// The place of the joint [name] of [o] in the world.
  (double, double, double) joint(GameSession g, Foe o, String name) {
    final (at, turn) = o.agent.world;
    final m = g.runtime.world.jointLocal(o.agent.name, name)!.storage;
    final v = turn.rotate(Vec(m[12], m[13], m[14]));
    return (at.x + v.x, at.y + v.y, at.z + v.z);
  }

  test('a foot that stands keeps its place on the ground', () {
    final (g, f, o) = one();
    final legs = (o.body as CrawlingBody).legs!;
    final was = List<(double, double, double)?>.filled(legs.count, null);
    var frames = 0, slides = 0, went = 0.0, off = 0.0;
    for (var i = 0; i < 60 * 14; i++) {
      final (x, z) = (o.x, o.z);
      sees(g, f, o);
      went += math.sqrt((o.x - x) * (o.x - x) + (o.z - z) * (o.z - z));
      // A hit throws it back faster than legs go, and a held frame has the pose
      // of the last one.
      final counts = !o.push.on && g.render.drawn;
      for (var k = 0; k < legs.count; k++) {
        final stands = counts && legs.stand(k);
        final now = stands ? joint(g, o, legs.joints[7 + 3 * k]) : null;
        if (now case (final x, final y, final z)) {
          off = math.max(off, (y - o.y - 0.03).abs());
          if (was[k] case (final px, _, final pz)) {
            final d = math.sqrt((x - px) * (x - px) + (z - pz) * (z - pz));
            frames++;
            if (d > 0.012) slides++;
          }
        }
        was[k] = now;
      }
    }
    expect(went, greaterThan(20));
    expect(frames, greaterThan(1500));
    expect(slides / frames, lessThan(0.01));
    expect(off, lessThan(0.3));
  }, skip: skip);

  test(
    'it leaps at the place where the player was, and a step aside opens it',
    () {
      final (g, f, o) = one();
      final l = o.leap!;
      var leaps = 0, crouched = 0.0;
      for (var i = 0; i < 60 * 20 && leaps < 3; i++) {
        final flew = l.flies;
        if (l.phase == LeapPhase.crouches) crouched = l.time;
        sees(g, f, o, [if (l.flies && l.time > 0.04) 0x41]);
        if (!flew || l.flies) continue;
        leaps++;
        expect(o.isOpen, isTrue);
        expect(crouched, greaterThan(0.45));
      }
      expect(leaps, 3);
      expect(f.hearts, f.most);
    },
    skip: skip,
  );

  test('a parry throws it on its back, and it gets up again', () {
    final (g, f, o) = one();
    final l = o.leap!;
    final root = (o.body as CrawlingBody).legs!.joints.first;

    /// The height of its back over its belly, 1 for a body that stands.
    double up() => g.runtime.world.jointLocal(o.agent.name, root)!.storage[5];
    for (var i = 0; i < 60 * 20 && f.parry.count == 0; i++) {
      sees(g, f, o, [if (l.flies && l.time > 0.29) 2]);
    }
    expect(f.parry.count, 1);
    var least = 1.0;
    for (var i = 0; i < 60; i++) {
      sees(g, f, o);
      least = math.min(least, up());
    }
    expect(least, lessThan(-0.95));
    for (var i = 0; i < 60; i++) {
      sees(g, f, o);
    }
    expect(up(), greaterThan(0.8));
  }, skip: skip);

  test('a snapshot in the middle of a leap plays on as the fight', () {
    final (a, f, o) = one();
    final reg = gameSnapRegistry();
    for (
      var i = 0;
      i < 60 * 20 && !(o.leap!.flies && o.leap!.time > 0.2);
      i++
    ) {
      sees(a, f, o);
    }
    expect(o.leap!.flies, isTrue);
    final b = emptyIn(cave)..readSnapshot(reg, a.writeSnapshot(reg));
    final fb = fightOf(b)!, ob = fb.foes.single;
    for (var i = 0; i < 180; i++) {
      sees(a, f, o);
      sees(b, fb, ob);
      expect((ob.x, ob.feet.y, ob.z), (o.x, o.feet.y, o.z), reason: '$i');
      expect(
        (ob.body as CrawlingBody).legs!.state,
        (o.body as CrawlingBody).legs!.state,
        reason: '$i',
      );
    }
  }, skip: skip);
}
