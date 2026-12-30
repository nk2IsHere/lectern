@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'boxes.dart';
import 'game_side.dart';
import 'places.dart';
import 'street.dart' show fightOf, registerStreet;

/// No body of a fight is in another one.
void main() {
  setUpAll(() {
    registerStreet();
    FriendsValues.tried = true;
  });
  tearDownAll(() => FriendsValues.tried = null);

  final kHearts = symbolOfLua('Health - Current');

  void frame(GameSession g) {
    g.tick(1 / 60);
    if (fightOf(g) case final f?) g.propsOf(f.player.live).set(kHearts, 10.0);
  }

  Fight begin(GameSession g) {
    while (fightOf(g) == null && g.clock < 60) {
      frame(g);
    }
    for (var i = 0; i < 90; i++) {
      frame(g);
    }
    return fightOf(g)!;
  }

  /// How deep the player or a friend is in another body in this frame.
  (double, String) deepest(GameSession g, Fight f) {
    var out = 0.0, who = '';
    void meets(List<Box> a, GameAgent b, double size, String names) {
      final d = depthOf(a, boxesOf(g, b, size: size));
      if (d > out) (out, who) = (d, '$names at ${g.clock}');
    }

    final ours = [
      (f.player, f.x, f.z),
      // One who leaps over the others lands among them.
      for (final p in f.friends.all)
        if (p.agent case final a? when p.stunt is! Vault || !p.stunt!.isOn)
          (a, p.x, p.z),
    ];
    for (final (i, (a, x, z)) in ours.indexed) {
      final boxes = boxesOf(g, a.live);
      for (final (b, bx, bz) in ours.skip(i + 1)) {
        if ((bx - x).abs() + (bz - z).abs() > 3) continue;
        meets(boxes, b.live, 1, '${a.name} ${b.name}');
      }
      for (final o in f.foes) {
        if (!o.alive || o.isLeaping) continue;
        if (o.values.manner == Manner.blast) continue;
        if ((o.x - x).abs() + (o.z - z).abs() > 3) continue;
        meets(boxes, o.agent.live, o.values.size, '${a.name} ${o.agent.name}');
      }
    }
    return (out, who);
  }

  /// Turns to the nearest enemy and clicks as fast as a hand can.
  void fights(GameSession g, Fight f, int i) {
    Foe? near;
    for (final o in f.foes) {
      if (!o.alive || o.target != null) continue;
      if (near == null || o.away < near.away) near = o;
    }
    if (near != null) {
      final way = math.atan2(near.x - f.follow.x, near.z - f.follow.z);
      final turn = wrapAngle(way - f.follow.yaw) * 0.1 / math.pi;
      g.controls.hostCursor = (x: 0.5 - turn.clamp(-0.02, 0.02), y: 0.5);
    }
    if (i % 12 == 0) g.post(InputEvent(0x1080, 0, x: 0.5, y: 0.5));
    if (i % 12 == 3) g.post(InputEvent(0x1080, 1, x: 0.5, y: 0.5));
  }

  /// Fights for [seconds] and sees that nobody is in another one.
  void check(Place place, String node, double seconds) {
    final g = sessionIn(place, node), f = begin(g);
    var bad = 0, frames = 0, most = 0.0, who = '', hits = 0;
    for (var i = 0; i < seconds * 60 && fightOf(g) != null; i++) {
      fights(g, f, i);
      frame(g);
      if (fightOf(g) == null) break;
      frames++;
      final (d, name) = deepest(g, f);
      // The pose comes a frame later than the place, which is a finger's width.
      if (d > 0.03) bad++;
      if (d > most) (most, who) = (d, name);
      if (f.sinceHurt == 0) hits++;
    }
    expect(frames, greaterThan(300));
    expect(hits, greaterThan(0), reason: 'the blows still get there');
    expect(bad / frames, lessThan(0.005), reason: '$who is $most deep');
    expect(most, lessThan(0.25), reason: who);
  }

  test('no head or trunk is in another one in the horde', () {
    check(horde, 'cs_fightSetup', 25);
  }, skip: noPlace(horde));

  test('nor in the street', () {
    check(town, 'cs_fightZombies', 20);
  }, skip: noPlace(town));

  for (final (place, node) in [
    (horde, 'cs_fightSetup'),
    (town, 'cs_fightZombies'),
  ]) {
    test('no enemy stands in another one with $node', () {
      final g = sessionIn(place, node), f = begin(g);
      final two = [
        for (final o in f.foes)
          if (o.alive && o.values.manner == Manner.press) o,
      ].take(2).toList();
      final [a, b] = two;
      // Both want to the player from nearly the same place.
      final sn = math.sin(f.follow.yaw), cs = math.cos(f.follow.yaw);
      for (final (i, o) in two.indexed) {
        o
          ..feet.place(f.x + sn * 5 + cs * 0.3 * i, f.y, f.z + cs * 5)
          ..writeIn(g);
      }
      var most = 0.0, frames = 0, least = 9.0;
      for (var i = 0; i < 240; i++) {
        frame(g);
        if (i < 20 || !a.alive || !b.alive || a.push.on || b.push.on) continue;
        frames++;
        final dx = a.x - b.x, dz = a.z - b.z;
        least = math.min(least, math.sqrt(dx * dx + dz * dz));
        most = math.max(
          most,
          depthOf(
            boxesOf(g, a.agent.live, size: a.scale),
            boxesOf(g, b.agent.live, size: b.scale),
          ),
        );
      }
      expect(frames, greaterThan(60));
      expect(least, greaterThan(0.85));
      expect(most, lessThan(0.05));
    }, skip: noPlace(place));
  }

  /// Puts eight of the crowd around the player, all others far away.
  List<Foe> ring(GameSession g, Fight f, double far) {
    final near = <Foe>[];
    for (final o in f.foes) {
      if (!o.alive || o.values.manner != Manner.press || o.target != null) {
        continue;
      }
      final i = near.length, a = i * math.pi / 4, d = i < 8 ? far : 40.0 + i;
      o
        ..feet.place(f.x + math.sin(a) * d, f.y, f.z + math.cos(a) * d)
        ..pause = i < 8 ? 9 : 99
        ..writeIn(g);
      if (i < 8) near.add(o);
    }
    return near;
  }

  test('the player walks out of a ring with a third of the speed', () {
    final g = sessionIn(horde, 'cs_fightSetup'), f = begin(g);
    final near = ring(g, f, 1.15), x = f.x, z = f.z;
    expect(near, hasLength(8));
    g.controls.keysDown.add(0x57);
    var most = 0.0;
    for (var i = 0; i < 60; i++) {
      frame(g);
      most = math.max(most, deepest(g, f).$1);
    }
    g.controls.keysDown.clear();
    final way = math.sqrt(math.pow(f.x - x, 2) + math.pow(f.z - z, 2));
    expect(way, greaterThan(f.values.steps.walk / 3));
    expect(most, lessThan(0.05));
  }, skip: noPlace(horde));

  test('a crowd that presses on the player does not tremble', () {
    final g = sessionIn(horde, 'cs_fightSetup'), f = begin(g);
    final near = ring(g, f, 1.3);
    final was = {for (final o in near) o: (o.x, o.z, 0.0, 0.0)};
    var back = 0, steps = 0;
    for (var i = 0; i < 180; i++) {
      for (final o in near) {
        // All want to the player at once and nobody strikes.
        if (o.alive) o.toward(f.x - o.x, f.z - o.z, 3);
        o.pause = 9;
      }
      frame(g);
      for (final o in near) {
        final (ox, oz, sx, sz) = was[o]!;
        final nx = o.x - ox, nz = o.z - oz;
        steps++;
        if (nx * sx + nz * sz < 0 &&
            nx * nx + nz * nz > 1e-4 &&
            sx * sx + sz * sz > 1e-4) {
          back++;
        }
        was[o] = (o.x, o.z, nx, nz);
      }
    }
    expect(back / steps, lessThan(0.01));
  }, skip: noPlace(horde));

  test('nor does the player at a wall, who gets out along it', () {
    final g = sessionIn(horde, 'cs_fightSetup'), f = begin(g);
    // Back to the first wall, with the horde ahead.
    g.controls.keysDown.add(0x53);
    for (var i = 0; i < 1200 && f.feet.free; i++) {
      ring(g, f, 40);
      frame(g);
    }
    g.controls.keysDown.clear();
    expect(f.feet.free, isFalse);
    final near = <Foe>[];
    for (final o in ring(g, f, 40).take(6)) {
      final a = f.follow.yaw + (near.length - 2.5) * 0.45;
      o
        ..feet.place(f.x + math.sin(a) * 1.6, f.y, f.z + math.cos(a) * 1.6)
        ..pause = 0
        ..writeIn(g);
      near.add(o);
    }
    var most = 0.0, bad = 0, back = 0, steps = 0, frames = 0;
    var (px, pz, vx, vz) = (f.x, f.z, 0.0, 0.0);
    void looks() {
      frames++;
      final d = deepest(g, f).$1;
      most = math.max(most, d);
      if (d > 0.03) bad++;
      final nx = f.x - px, nz = f.z - pz;
      steps++;
      if (nx * vx + nz * vz < -1e-5) back++;
      (px, pz, vx, vz) = (f.x, f.z, nx, nz);
    }

    for (var i = 0; i < 240; i++) {
      frame(g);
      looks();
    }
    expect(back / steps, lessThan(0.02));
    final x = f.x, z = f.z;
    var way = 0.0;
    g.controls.keysDown.add(0x44);
    for (var i = 0; i < 90; i++) {
      frame(g);
      looks();
      way = math.max(
        way,
        math.sqrt(math.pow(f.x - x, 2) + math.pow(f.z - z, 2)),
      );
    }
    g.controls.keysDown.clear();
    expect(way, greaterThan(1.5 * f.values.steps.walk / 3));
    expect(bad / frames, lessThan(0.02));
    expect(most, lessThan(0.15));
  }, skip: noPlace(horde));

  test('the hand of a blow that hits is at the player', () {
    final g = sessionIn(horde, 'cs_fightSetup'), f = begin(g);
    var hits = 0;
    for (var i = 0; i < 1800 && hits < 8; i++) {
      frame(g);
      if (f.sinceHurt > 0) continue;
      hits++;
      final gaps = [
        for (final o in f.foes)
          if (o.alive && o.target == null && o.striking >= 0) o.handGap,
      ]..sort();
      expect(gaps.first, lessThan(0.25));
    }
    expect(hits, greaterThan(3));
  }, skip: noPlace(horde));
}
