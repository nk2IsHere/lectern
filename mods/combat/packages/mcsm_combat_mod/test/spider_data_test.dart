@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_audio/mcsm_audio.dart' show SliceAudio;
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'horde.dart' show plays;
import 'places.dart';
import 'street.dart';
import 'values.dart';

/// The spiders of Xara's town.
void main() {
  final skip = noPlace(cave);
  setUpAll(registerStreet);

  /// A session as the fight begins.
  (GameSession, Fight) begins() {
    final g = sessionIn(cave, 'cs_radarRuns', at: 4);
    while (fightOf(g) == null && g.clock < 40) {
      g.tick(1 / 60);
    }
    return (g, fightOf(g)!);
  }

  /// The fight with one spider alone, which has much health.
  (GameSession, Fight, Foe) one() {
    final (g, f) = begins();
    f.enemies.waves.waves.clear();
    waits(g, 0.1);
    g.lua.sm.doString('''
for i = 1, 5 do
  for _, n in ipairs({"Spider" .. i, "Zombie" .. i}) do
    AgentSetProperty(n, "Combat Character - Enabled", false)
    AgentHide(n, true)
  end
end
ThreadStart(function()
  Sleep(0.1)
  AgentSetWorldPos("Spider1", Vector(7, 0, 12))
  AgentHide("Spider1", false)
  AgentSetProperty("Spider1", "Combat Character - Enabled", true)
  Sleep(0.1)
  AgentSetProperty("Spider1", "Health - Current", 99)
end)''');
    waits(g, 1);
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
        if (crouched == 0) continue;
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

  /// Puts blocks of the player at the places [at] around the player in blocks to
  /// the side, up and ahead, seen along [to] in quarters of a circle.
  void puts(GameSession g, Fight f, List<(int, int, int)> at, int to) {
    final space = f.blocks.space!;
    final sn = const [0, 1, 0, -1][to & 3], cs = const [1, 0, -1, 0][to & 3];
    for (final (side, up, ahead) in at) {
      final x = f.x + side * cs + ahead * sn, z = f.z - side * sn + ahead * cs;
      final b = (
        space.blockX(x),
        space.blockY(f.y + up + 0.5),
        space.blockZ(z),
      );
      expect(space.put(b.$1, b.$2, b.$3), isTrue);
    }
    // One of the player, by which the enemies know that some are there.
    f.blocks.all.add(Block(0, 0, 0, f.player, 0));
  }

  test('it climbs over a wall in its way with the belly to it', () {
    final (g, f, o) = one();
    final root = (o.body as CrawlingBody).legs!.joints.first;
    final to = (math.atan2(7 - f.x, 12 - f.z) / (math.pi / 2)).round();
    puts(g, f, [
      for (var i = -5; i <= 5; i++)
        for (final up in [0, 1]) (i, up, 5),
    ], to);
    final sn = math.sin(to * math.pi / 2), cs = math.cos(to * math.pi / 2);
    o.feet.place(f.x + sn * 8.5, o.y, f.z + cs * 8.5);
    o.writeIn(g);
    var high = 0.0, steep = 1.0, passed = false;
    for (var i = 0; i < 60 * 10 && !passed; i++) {
      // It comes on foot and does not leap.
      o.pause = 1;
      g.tick(1 / 60);
      high = math.max(high, o.y);
      if (o.climb!.isOn) {
        // How far its back looks up.
        final m = g.runtime.world.jointLocal(o.agent.name, root)!;
        steep = math.min(steep, m.storage[5]);
      }
      passed = (o.x - f.x) * sn + (o.z - f.z) * cs < 4.2 && o.y < 0.1;
    }
    expect(passed, isTrue);
    expect(high, inInclusiveRange(1.9, 2.4));
    expect(steep, lessThan(0.4));
  }, skip: skip);

  test('its leap gets to a player on a pillar', () {
    final (g, f, o) = one();
    final y = f.y;
    puts(g, f, const [(0, 0, 0), (0, 1, 0), (0, 2, 0)], 0);
    f.feet.place(f.x, y + 3, f.z);
    final had = f.hearts;
    var high = 0.0;
    for (var i = 0; i < 60 * 12 && f.hearts == had; i++) {
      sees(g, f, o);
      high = math.max(high, o.y);
    }
    expect(f.hearts, lessThan(had));
    expect(high, greaterThan(3.5));
  }, skip: skip);

  test('the story counts its ten as all are dead, and it goes on', () {
    final (a, f) = begins();
    final reg = gameSnapRegistry();
    expect([for (final o in f.foes) o.agent.name], hasLength(3));
    GameSession? b;
    var left = 0, most = 0, dead = 0, turns = 0, leaps = 0, held = 0;
    var climbed = false;
    final kinds = <String>{};
    double kills() => double.parse(
      a.lua.sm.doString('return tostring(LogicGet("3 - Combat Kills"))').first,
    );
    while (fightOf(a) != null && a.clock < 200) {
      play(a);
      if (fightOf(a) == null) break;
      final alive = f.foes.where((o) => o.alive).toList();
      most = math.max(most, alive.length);
      turns = math.max(turns, alive.where((o) => o.turn).length);
      leaps = math.max(
        leaps,
        alive.where((o) => o.leap?.flies ?? false).length,
      );
      kinds.addAll(alive.map((o) => o.agent.name));
      if (alive.any((o) => o.climb?.isOn ?? false)) climbed = true;
      if (!a.render.drawn && f.stage.dead > 0) held++;
      dead = f.stage.dead;
      if (dead > 0 && dead < 23) expect(kills(), 0);
      if (dead >= 6 && left == 0 && b == null) {
        b = emptyIn(cave)..readSnapshot(reg, a.writeSnapshot(reg));
        left = 180;
      } else if (left > 0 && b != null) {
        play(b);
        final fb = fightOf(b)!;
        expect(
          [for (final o in fb.foes) (o.x, o.y, o.z)],
          [for (final o in f.foes) (o.x, o.y, o.z)],
        );
        left--;
      }
    }
    expect((dead, left, climbed), (23, 0, false));
    expect(kinds, containsAll([for (var i = 1; i < 6; i++) 'Spider$i']));
    expect(most, lessThanOrEqualTo(10));
    expect((turns, leaps, held), (2, 1, 0));
    expect(kills(), 10);
    waits(a, 1);
    expect(plays(a, 'cs_reachradar'), isTrue);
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
    final fb = fightOf(b)!..enemies.waves.waves.clear(), ob = fb.foes.single;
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

  test(
    'a snapshot at any moment of its steps keeps the pose and the sounds',
    () {
      final (a, f, o) = one();
      final reg = gameSnapRegistry();
      List<(String, double)> heard(GameSession g) {
        final out = <(String, double)>[];
        g.extensions.takeSounds((e, volume) => out.add((e, volume)));
        return out;
      }

      List<String> pose(GameSession g) => [
        for (final MapEntry(:key, :value)
            in g.runtime.states['Spider1']!.pose.entries)
          '$key ${value.rotation} ${value.translation}',
      ];
      Legs legs() => (o.body as CrawlingBody).legs!;
      // As both groups of legs stand, in a step, and as a step ended just now.
      final moments = <String, bool Function()>{
        'stands': () => [for (var i = 0; i < 8; i++) i].every(legs().stand),
        'steps': () => !legs().stand(0) && !legs().stepped,
        'steps with the others': () => !legs().stand(1) && !legs().stepped,
        'ended a step': () => legs().stepped,
        'is thrown back': () => o.push.on,
        'is in the air': () => o.feet.inAir,
        'ran on after that': () => !o.feet.inAir && legs().stepped,
      };
      for (final MapEntry(key: moment, value: isThere) in moments.entries) {
        for (var i = 0; i < 60 * 20 && !isThere(); i++) {
          sees(a, f, o, i % 40 < 2 ? const [1] : const []);
        }
        expect(isThere(), isTrue, reason: moment);
        heard(a);
        final b = emptyIn(cave)..readSnapshot(reg, a.writeSnapshot(reg));
        final fb = fightOf(b)!..enemies.waves.waves.clear(),
            ob = fb.foes.single;
        for (var i = 0; i < 12; i++) {
          sees(a, f, o);
          sees(b, fb, ob);
          expect(pose(b), pose(a), reason: '$moment, frame $i');
          expect(heard(b), heard(a), reason: '$moment, frame $i');
        }
      }
    },
    skip: skip,
  );

  test(
    'the light of the scene is on each side of a block and of the shield',
    () {
      final (g, f) = begins();
      final scene = f.player.live.scene;
      waits(g, 1.5);
      for (final n in ['block', 'shield', 'chip']) {
        final a = scene.agents.firstWhere(
          (a) => RegExp('^freeCombat_\\d+$n').hasMatch(a.name),
        );
        show(g, a, true);
        if (a.parent == null) a.placeWorld(f.x + 2, f.y, f.z, 0, 0, 0, 1);
        g.tick(1 / 60);
        show(g, a, true);
        // The light of the probes, of which the first number of each colour is for
        // all sides. The light for all things of the scene alone is 0.008.
        final light = enlightenOf(g).probeSHs(scene, (_) => true)[a.data.index];
        expect(light, isNotNull, reason: n);
        expect(light![0] + light[12], greaterThan(0.02), reason: n);
      }
    },
    skip: skip,
  );

  test('the episode has each sound and each clip of the fight', () {
    final slice = convertedSlice(cave.slice, season: cave.season);
    final has = {
      for (final b in SliceAudio.load(slice).banks) ...b.jsonByPath.keys,
    };
    final v = FightValues.read(
      rulesOf('ep204.yml'),
      fightsFile('ep204.yml'),
      [],
    ).single;
    final o = v.foes['CombatSpider_Enabled']!, c = o.crawl, k = v.impact;
    final own = [...c.step, ...c.jump, ...c.lands, ...c.falls, ...c.dies];
    expect(own, hasLength(5));
    for (final event in [
      for (final p in [...own, ...o.struck, ...v.shield.sounds, ...k.hit])
        for (final e in p.any) e.startsWith('event:') ? e : k.folder + e,
      o.sound, v.bow.shoots, if (v.bow.draws.isNotEmpty) v.bow.draws, //
    ]) {
      expect(has, contains(event));
    }
    final said = <String>[];
    mods(on: true);
    final g = GameSession(
      slice,
      timeSeed: fixedTimeSeed,
      log: (m) {
        if (m.contains('no clip')) said.add(m);
      },
    );
    startIn(g, cave, 'cs_radarRuns', at: 4);
    while (fightOf(g) == null && g.clock < 40) {
      g.tick(1 / 60);
    }
    expect(said, isEmpty);
  }, skip: skip);
}
