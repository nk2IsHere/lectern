@Tags(['slicedata'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'calls.dart';
import 'enemies.dart';
import 'game_side.dart';
import 'horde.dart';

/// The horde before the fortress of Ep105, played by a hand that goes to the
/// nearest zombie and swings.
void main() {
  final skip = noHorde;
  setUpAll(registerHorde);
  setUp(errors.clear);

  final kHearts = symbolOfLua('Health - Current');
  double health(GameSession g) =>
      (g.propsOf(g.scenes.findAgent('Jesse')!).get(kHearts)!.value as num)
          .toDouble();

  /// One frame of the hand.
  void play(GameSession g) {
    final keys = g.controls.keysDown..clear();
    if (fightOf(g) case final f?) {
      Foe? near;
      for (final o in f.foes) {
        if (o.alive && (near == null || o.away < near.away)) near = o;
      }
      var turn = 0.0;
      if (near != null) {
        final way = math.atan2(near.x - f.follow.x, near.z - f.follow.z);
        turn = wrapAngle(way - f.follow.yaw) * 0.12 / math.pi;
        if (near.away > 2.4) keys.add(0x57);
        if (near.away < 1.6) keys.add(0x53);
        if (near.away < 2.8 && f.attack.sword.ready >= 1) {
          g
            ..post(InputEvent(0x1080, 0, x: 0.5, y: 0.5))
            ..post(InputEvent(0x1080, 1, x: 0.5, y: 0.5));
        }
      }
      g.controls.hostCursor = (x: 0.5 - turn.clamp(-0.03, 0.03), y: 0.5);
      // The hand does not step aside, and here it shall not lose.
      if (health(g) < 4) g.propsOf(f.player.live).set(kHearts, 10.0);
    }
    g.tick(1 / 60);
  }

  /// The place of the player's body as the scene has it.
  (double, double) body(GameSession g) {
    final p = g.scenes.findAgent('Jesse')!.world.$1;
    return (p.x, p.z);
  }

  List<double> places(Fight f) => [
    f.x, f.z, f.follow.x, f.follow.yaw, f.hearts, f.stamina.left, //
    f.stage.dead + 0.0,
    for (final o in f.foes) ...[o.x, o.z, o.health, o.striking],
  ];

  test('the camera of the fight does not turn after the pointer', () {
    final g = inHorde(), f = fightOf(g)!, at = Float64List(7);
    for (var i = 0; i < 150; i++) {
      g.controls.hostCursor = (x: 0.52, y: 0.51);
      g.tick(1 / 60);
    }
    f.camera.agent.liveInto(at, 0);
    final [_, _, _, x, y, z, w] = at;
    expect(math.asin(2 * (x * w - y * z)), closeTo(f.follow.tilt, 1e-4));
    final way = math.atan2(2 * (x * z + y * w), 1 - 2 * (x * x + y * y));
    expect(wrapAngle(way - f.follow.yaw), closeTo(0, 1e-4));
  }, skip: noHorde);

  test('thirty zombies come, the story waits for the goal, and a snapshot '
      'plays on as the fight', () {
    mods(on: true);
    final a = night(), reg = gameSnapRegistry();
    boot(a);
    while (fightOf(a) == null && a.clock < 10) {
      play(a);
    }
    final limits = fightOf(a)!.values.place.limits, from = a.clock;
    final watch = EnemyWatch();
    GameSession? b;
    var taken = 0, left = 0, most = 0, dead = 0, crowded = 0, gone = 0;
    final atCamera = <Agent, int>{};
    final kAlpha = symbolOfLua('Render Constant Alpha');
    while (fightOf(a) != null && a.clock < from + 180) {
      play(a);
      final f = fightOf(a);
      if (f == null) break;
      // A clip of a fall moves the hips from the middle of the agent.
      if (f.thrown.share == 0) expect(body(a), (f.x, f.z));
      watch.see(f, a.dt);
      // The places of the ground are half a metre apart.
      final inside = limits.holds(f.x, f.z) || limits.toSide(f.x, f.z) < 0.5;
      expect(inside, isTrue, reason: '${f.x} ${f.z}');
      final alive = [
        for (final o in f.foes)
          if (o.alive) o,
      ];
      most = math.max(most, alive.length);
      if (a.clock > from + 1) {
        for (final n in const ['Petra', 'Axel', 'Olivia']) {
          expect(
            isShown(a, a.handle(a.scenes.findAgent(n)!)),
            isFalse,
            reason: n,
          );
        }
      }
      // Nobody stands in another one, but for those whom a hit throws.
      for (final o in alive) {
        for (final p in alive) {
          if (identical(o, p) || o.push.on || p.push.on) continue;
          // The small ones run through between the others.
          if (o.values.size < 1 || p.values.size < 1) continue;
          final dx = o.x - p.x, dz = o.z - p.z;
          // A body is 0.6 wide. Those at a wall have no room to give way.
          if (dx * dx + dz * dz >= 0.6 * 0.6) continue;
          if (limits.toSide(o.x, o.z) > 1) crowded++;
        }
      }
      dead = f.stage.dead;
      // Who stands at the camera goes out of the frame.
      final sn = math.sin(f.follow.yaw), cs = math.cos(f.follow.yaw);
      for (final o in alive) {
        final dx = o.x - f.follow.x, dz = o.z - f.follow.z;
        final ahead = dx * sn + dz * cs, aside = (dx * cs - dz * sn).abs();
        final long = ahead > 0 && ahead < 1.4 && aside < 0.7
            ? (atCamera[o.agent] ?? 0) + 1
            : 0;
        atCamera[o.agent] = long;
        if (long < 9) continue;
        gone++;
        final p = a.runtime.agentTransientSet(o.agent.name);
        expect(p.get(kAlpha)?.value, 0, reason: o.agent.name);
      }
      final at = a.clock - from;
      // The hand can keep all of them away from the camera, thus one is put
      // there for a moment.
      if (at > 12 && at < 12.4 && alive.isNotEmpty) {
        alive.last.feet.place(
          f.follow.x + sn * 0.9 + cs * 0.3,
          f.y,
          f.follow.z + cs * 0.9 - sn * 0.3,
        );
      }
      // As the crowd is around the player, and past the clock of the game.
      if (taken == 0 && at > 8 || taken == 1 && at > 22.5) {
        taken++;
        b = night()..readSnapshot(reg, a.writeSnapshot(reg));
        left = 120;
      } else if (b != null) {
        play(b);
        expect(places(fightOf(b)!), places(f));
        expect(body(b), body(a));
        if (--left == 0) b = null;
      }
    }
    // Thirty zombies and the special ones, of two kinds at the most.
    expect(taken, 2);
    expect(most, inInclusiveRange(30, 33));
    // The last swing or a blast can kill some more.
    expect(dead, inInclusiveRange(56, 70));
    // Each pair counts twice. Two in the middle of a crowd need a moment.
    expect(crowded, lessThan(100));
    expect(gone, greaterThan(0));
    expect(a.clock - from, inInclusiveRange(22, 180));
    // The next scene of the story, with the friends that the fight hid.
    for (var i = 0; i < 60; i++) {
      play(a);
    }
    expect(plays(a, 'amb_killskeletonpetra'), isTrue);
    expect(a.scenes.findAgent('Petra')!.hidden, isFalse);
    // The copies leave with the fight.
    for (var i = 0; i < 180; i++) {
      play(a);
    }
    // Everybody looked at Jesse all the time, and nobody keeps a clip of the
    // fight.
    expect(watch.longestOff, lessThan(0.4));
    // Two attack at once and one of them from outside the frame, those before
    // Jesse are served, and the others are never still.
    expect(watch.turns, 2);
    // One that had its turn in the frame can be out of it as the view turns.
    expect(watch.hidden, lessThanOrEqualTo(2));
    expect(watch.longestIgnored, lessThan(1));
    expect(watch.longestStill, lessThan(3));
    expect(layersOf(a), isEmpty);
    bool isCopy(GameAgent g) => g.name.startsWith('freeCombat_');
    for (final s in a.scenes.active) {
      expect(s.agents.where(isCopy).map((g) => g.name), isEmpty);
    }
    expect(errors, isEmpty);
  }, skip: skip);

  test('nobody comes to a place where another one still stands', () {
    final g = inHorde(), f = fightOf(g)!, arrivals = Arrivals(f);
    var i = 0;
    while (!arrivals.find() && i < 300) {
      i++;
    }
    final [x, _, z] = arrivals.at;
    final o = f.foes.firstWhere((o) => o.alive);
    o.feet.place(x, f.y, z);
    for (var i = 0; i < 300; i++) {
      if (!arrivals.find()) continue;
      final dx = arrivals.at[0] - x, dz = arrivals.at[2] - z;
      expect(math.sqrt(dx * dx + dz * dz), greaterThan(0.9));
    }
    // It is free again as that one has gone on.
    o.feet.place(x + 3, f.y, z);
    var free = false;
    for (var i = 0; i < 300 && !free; i++) {
      final found = arrivals.find();
      free = found && arrivals.at[0] == x && arrivals.at[2] == z;
    }
    expect(free, isTrue);
  }, skip: noHorde);

  test('the blast of a creeper takes the zombies around it along', () {
    mods(on: true);
    final a = night(), reg = gameSnapRegistry();
    boot(a);
    while (fightOf(a) == null) {
      play(a);
    }
    for (var i = 0; i < 480; i++) {
      play(a);
    }
    a.controls.keysDown.clear();
    final f = fightOf(a)!;
    // Beside the zombie with the most others around it.
    int around(Foe o) => [
      for (final p in f.foes)
        if (p.alive &&
            math.sqrt(math.pow(p.x - o.x, 2) + math.pow(p.z - o.z, 2)) < 2)
          p,
    ].length;
    final all = [
      for (final o in f.foes)
        if (o.alive && o.away > 4 && o.away < 6) o,
    ]..sort((p, q) => around(q) - around(p));
    final middle = all.first, x = middle.x + 0.9, z = middle.z;
    within(a, () => f.tells.comes('CreeperSpawn', x, f.y, z, health: 5));
    a.tick(1 / 60);
    final bomb = f.foes.singleWhere((o) => o.fuse != null);
    expect(bomb.agent.name, startsWith('freeCombat_Creeper'));
    expect(bomb.x, closeTo(x, 0.3));
    bomb.fuse!.light(byHit: true);
    for (var i = 0; i < 30; i++) {
      a.tick(1 / 60);
    }
    expect(plays(a, 'creeperflashingwhite'), isTrue);
    // It burns on in a restored fight.
    final b = night()..readSnapshot(reg, a.writeSnapshot(reg));
    final before = f.stage.dead;
    List<GameAgent> made(String kind) => [
      for (final g in f.player.scene.agents)
        if (RegExp('^freeCombat_[0-9]+$kind').hasMatch(g.name)) g,
    ];
    double value(GameAgent g, String key) =>
        (a.propsOf(g).get(symbolOfLua(key))?.value as num?)?.toDouble() ?? 0;
    final lights = made('light'), earth = made('earth');
    expect((lights.length, earth.length), (2, 36));
    final thrown = <Foe, (double, double)>{};
    final longest = <Foe, double>{}, seen = <Foe, int>{};
    final fire = <String>{};
    var since = 0;
    var bright = 0.0, warm = 0.0, flash = 0, glow = 0, pushed = 0.0, high = 0.0;
    for (var i = 0; i < 150; i++) {
      final were = {
        for (final o in f.foes)
          if (o.alive && o.fuse == null) o: (o.x, o.z),
      };
      a.tick(1 / 60);
      if (i < 90) {
        b.tick(1 / 60);
        expect(places(fightOf(b)!), places(f));
      }
      for (final MapEntry(key: o, value: at) in were.entries) {
        if (!o.alive && o.dying >= 0) thrown[o] = at;
      }
      for (final MapEntry(key: o, value: (x, z)) in thrown.entries) {
        if (!isShown(a, o.agent)) continue;
        seen[o] = (seen[o] ?? 0) + 1;
        final way = math.sqrt(math.pow(o.x - x, 2) + math.pow(o.z - z, 2));
        longest[o] = math.max(longest[o] ?? 0, way);
      }
      for (final l in lights) {
        if (a.propsOf(l).get(symbolOfLua('Light Turned On'))?.value != true) {
          continue;
        }
        final power = value(l, 'Light Intensity');
        final blue =
            (a.propsOf(l).get(symbolOfLua('Light Color'))!.value as List)[2]
                as num;
        if (blue > 0.5) {
          flash++;
          bright = math.max(bright, power);
        } else {
          glow++;
          warm = math.max(warm, power);
        }
        expect(l.world.$1.y, closeTo(f.y + 1.1, 0.5));
      }
      for (final n in const ['Puff', 'SmokeLight', 'SmokeDark']) {
        final e = a.scenes.findAgent('fx_explosion${n}Emitter')!;
        final tint = a.propsOf(e).get(symbolOfLua('Emitter - Global Tint'));
        final c = tint!.value as List;
        if ((c[0] as num) > 1.5 * (c[2] as num)) fire.add(n);
        // Dark, thin and gone soon after the fire.
        if (bright > 0) since++;
        if (since ~/ 3 > 45) {
          expect(value(e, 'Emitter - Global Alpha'), 0);
        } else if (since ~/ 3 > 26) {
          expect(value(e, 'Emitter - Global Alpha'), lessThan(0.6));
          expect(c, everyElement(lessThanOrEqualTo(1)));
          expect(c[0], lessThan(0.3));
        }
      }
      pushed = math.max(pushed, f.impact.awayX.abs() + f.impact.awayZ.abs());
      for (final p in earth) {
        // The small ones fly past the camera.
        if (isShown(a, a.handle(p)) && value(p, 'Render Global Scale') > 0.15) {
          high = math.max(high, p.world.$1.y - f.y);
        }
      }
    }
    // The creeper itself and at least two zombies, whose bodies fly before they
    // go up in smoke.
    expect(f.stage.dead - before, greaterThanOrEqualTo(3));
    expect(thrown.length, greaterThanOrEqualTo(2));
    for (final o in thrown.keys) {
      expect(seen[o], greaterThan(35));
    }
    // A white flash of some frames and an orange glow after it.
    expect((flash, bright), (5, 5));
    expect(glow, closeTo(24, 2));
    expect(warm, closeTo(2.4, 0.2));
    expect(fire, hasLength(3));
    expect(pushed, greaterThan(0.1));
    // The pieces of the ground lie on it, and they are gone some time later.
    expect(high, inInclusiveRange(1, 3));
    final lies = [
      for (final p in earth)
        if (isShown(a, a.handle(p)) && value(p, 'Render Global Scale') > 0.15)
          p,
    ];
    expect(lies, hasLength(14));
    for (final p in lies) {
      expect(p.world.$1.y - f.y, inInclusiveRange(0, 1.7));
    }
    for (var i = 0; i < 200; i++) {
      a.tick(1 / 60);
    }
    expect(earth.where((p) => isShown(a, a.handle(p))), isEmpty);
    expect(f.foes.where((o) => o.alive && o.fuse != null), isEmpty);
    expect(isShown(a, bomb.agent), isFalse);
    expect(plays(a, 'creeperflashingwhite'), isFalse);
    expect(errors, isEmpty);
  }, skip: skip);

  test('a lost fight begins again at its own checkpoint', () {
    mods(on: true);
    final g = night();
    boot(g, atFight: false);
    var was = false;
    void hold(int key, bool on) {
      if (on != was) g.post(InputEvent(key, on ? 0 : 1));
      was = on;
      g.tick(1 / 60);
    }

    // The prompts behind the tree and the way around it.
    while (fightOf(g) == null && g.clock < 60) {
      final prompt = g.clock > 28 && g.clock < 33;
      hold(0x44, g.clock > 36 || prompt && (g.clock * 5).floor().isEven);
    }
    final first = fightOf(g);
    expect(first, isNotNull);
    // The game's row of hearts comes in the first frames.
    for (var i = 0; i < 30; i++) {
      hold(0x44, false);
    }
    g.propsOf(first!.player.live).set(kHearts, 0.1);
    while (fightOf(g) != null && g.clock < 80) {
      hold(0x44, false);
    }
    expect(health(g), 0);
    // The scene of the loss, the game's page for it and the way back.
    final lost = g.clock;
    var shown = false;
    while (fightOf(g) == null && g.clock < lost + 30) {
      shown |= plays(g, 'cs_failfighthorde');
      hold(0x0d, g.clock > lost + 6 && (g.clock * 2).floor().isEven);
    }
    final again = fightOf(g);
    expect(shown, isTrue);
    expect(again, isNotNull);
    expect(again!.foes, hasLength(20));
    expect(again.x, closeTo(1.35, 0.1));
    expect(again.z, closeTo(38.46, 0.1));
    expect((again.stage.dead, health(g)), (0, 10));
    expect(errors, isEmpty);
  }, skip: skip);

  test('each hit has an impact, and the episode has each sound', () {
    mods(on: true);
    final g = night();
    boot(g);
    while (fightOf(g) == null && g.clock < 10) {
      play(g);
    }
    final k = fightOf(g)!.values.impact,
        state = g.extensions.stateOf(combatMod);
    final thuds = [for (final e in k.hit.single.any) k.folder + e];
    var swishes = 0, swings = 0, impacts = 0, hits = 0, voices = 0;
    var zombies = 0;
    final from = g.clock;
    while (g.clock < from + 25) {
      final had = fightOf(g)!.hits, since = fightOf(g)!.attack.sword.since;
      play(g);
      final f = fightOf(g)!;
      if (f.attack.sword.since < since) swings++;
      // Those whom one swing hits at once sound as up to three.
      if (f.hits > had) {
        hits++;
        // Another kind has another voice.
        final one = f.attack.lastHit!.values.struck;
        if (one.any((p) => '${p.any}'.contains('voc_zombie_hit'))) zombies++;
      }
      final heard = <String>{};
      state!.takeSounds((e, _) => heard.add(e));
      if (heard.any(thuds.contains)) impacts++;
      if (heard.any((e) => e.contains('voc_zombie_hit'))) voices++;
      if (heard.any((e) => e.contains('Swish'))) swishes++;
    }
    expect(swings, greaterThan(15));
    expect(swishes, swings);
    expect(hits, greaterThan(10));
    expect(impacts, greaterThanOrEqualTo(hits));
    expect(zombies, greaterThan(10));
    expect(voices, greaterThanOrEqualTo(zombies));

    final has = {
      for (final b in SliceAudio.load(hordeSlice).banks) ...b.jsonByPath.keys,
    };
    final v = fightOf(g)!.values, creeper = v.foes['CreeperSpawn']!;
    final kinds = [
      for (final n in ['ZombieSpawn', for (final o in v.guests) o.kind])
        v.foes[n]!,
    ];
    for (final event in [
      for (final p in [
        ...k.swish, ...k.hit, ...k.critical, ...k.last, //
        for (final o in kinds) ...[
          ...o.struck, ...o.pretend.voices, //
          ...o.armour.holds, ...o.armour.breaks,
        ],
        ...v.shield.sounds, ...v.sword.sweep.sound, //
        ...creeper.struck, ...creeper.bomb.hiss, ...creeper.bomb.sounds, //
        for (final b in k.blade.values) ...b,
      ])
        for (final e in p.any) e.startsWith('event:') ? e : k.folder + e,
      v.jump.sound, v.jump.land, v.hurt.sound, v.arrows.hits, v.arrows.lands, //
      for (final o in kinds)
        if (o.sound.isNotEmpty) o.sound,
    ]) {
      expect(has, contains(event));
    }
    expect(errors, isEmpty);
  }, skip: skip);

  test('without the mod the fight is the one of the game', () {
    mods(on: false);
    final g = night();
    boot(g);
    while (g.clock < 12) {
      g.tick(1 / 30);
    }
    expect(g.extensions.stateOf(combatMod), isNull);
    expect(g.lua.sm.doString('return tostring(FreeCombat)').first, 'nil');
    expect(plays(g, 'combatchoredmove'), isTrue);
    expect(errors, isEmpty);
  }, skip: skip);
}
