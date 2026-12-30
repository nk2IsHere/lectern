@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart' show slicePulledSource;
import 'package:test/test.dart';

import 'calls.dart';
import 'game_side.dart';
import 'horde.dart';

/// The showy acts of the friends in the horde of Ep105.
void main() {
  setUpAll(() {
    registerHorde();
    FriendsValues.tried = true;
  });
  tearDownAll(() => FriendsValues.tried = null);
  setUp(errors.clear);

  void frame(GameSession g) {
    g.tick(1 / 60);
    if (fightOf(g) case final f?) {
      g.propsOf(f.player.live).set(symbolOfLua('Health - Current'), 10.0);
    }
  }

  /// A fight in which the friend with the show [T] is free and near the player,
  /// and a part of the crowd stands before the look. Nothing of a show is on.
  (GameSession, Fight, T) stage<T extends Show>() {
    final g = inHorde(), f = fightOf(g)!;
    for (var i = 0; i < 240; i++) {
      frame(g);
    }
    final show = f.friends.shows.all.whereType<T>().single, p = show.friend;
    for (final o in f.friends.shows.all) {
      o.wait = 99;
    }
    for (final o in [...p.ring]) {
      within(g, () => f.tells.blasted(o, 9));
    }
    for (var i = 0; i < 600 && !p.isFree; i++) {
      frame(g);
    }
    expect(p.isFree, isTrue);
    return (g, f, show);
  }

  /// Puts the crowd in two rows before the look, [far] away, where it stands, and
  /// the friend beside the player.
  void rows(GameSession g, Fight f, Friend p, double far) {
    final to = f.follow.yaw, sn = math.sin(to), cs = math.cos(to);
    var i = 0;
    for (final o in f.foes) {
      if (!o.alive || o.target != null) continue;
      final side = (i % 7 - 3) * 1.0, back = far + 1.1 * (i ~/ 7);
      if (i < 14) {
        o
          ..feet.place(
            f.x + sn * back + cs * side,
            f.y,
            f.z + cs * back - sn * side,
          )
          ..pause = 3
          ..writeIn(g);
      }
      i++;
    }
    expect(i, greaterThan(9));
    p.feet.place(f.x + cs * 2.2, f.y, f.z - sn * 2.2);
  }

  /// Holds the crowd in its rows until the camera is near again, as it stands far
  /// back while many are around the player.
  void waitsFor(GameSession g, Fight f, Friend p, double far) {
    for (var i = 0; i < 240; i++) {
      rows(g, f, p, far);
      final dx = f.follow.x - f.x, dz = f.follow.z - f.z;
      if (dx * dx + dz * dz < 4.5 * 4.5) return;
      frame(g);
    }
  }

  List<GameAgent> things(GameSession g, Fight f, String name) => [
    for (final a in f.player.scene.agents)
      if (a.alive && RegExp('freeCombat_\\d+$name\\d').hasMatch(a.name)) a,
  ];

  test('a friend builds a machine, which shoots into the crowd', () {
    final (g, f, m) = stage<Machine>();
    final parts = things(g, f, 'machine');
    expect(parts, hasLength(10));
    expect(parts.any((a) => isShown(g, g.handle(a))), isFalse);
    rows(g, f, m.friend, 8);
    m.wait = 0;
    for (var i = 0; i < 120 && !m.isOn; i++) {
      frame(g);
    }
    expect(m.phase, MachinePhase.runs);
    // It is in the frame, and none of ours is before it.
    expect(f.friends.shows.seesWell(m.x, m.y + 2.5, m.z, 5, 12), isTrue);
    expect(f.friends.shows.toOurs(m.x, m.z, m.friend), greaterThan(2.5));
    final ground = m.friend.agent!.world.$1.y;
    final order = <int>[], seen = <MachinePhase>{}, flew = <Arrow>{};
    final puffs = things(g, f, 'puff'), smoked = <String>{};
    expect(puffs, hasLength(2));
    final smokes = symbolOfLua('Emitter - Enabled');
    var thrown = 0, shots = 0, was = 0, stood = 0.0, from = 0.0;
    for (var i = 0; i < 60 * 14 && m.isOn; i++) {
      frame(g);
      seen.add(m.phase);
      for (final a in puffs) {
        if (g.propsOf(a).get(smokes)?.value != true) continue;
        smoked.add('${m.phase.name} ${a.name}');
        final at = a.world.$1, dx = at.x - m.x, dz = at.z - m.z;
        expect(math.sqrt(dx * dx + dz * dz), closeTo(0.5, 0.01));
      }
      if (m.phase == MachinePhase.builds) {
        final n = parts.where((a) => isShown(g, g.handle(a))).length;
        if (n != was) order.add(was = n);
        // The one who builds is at the lever.
        final dx = m.friend.x - m.goX, dz = m.friend.z - m.goZ;
        expect(math.sqrt(dx * dx + dz * dz), lessThan(0.6));
      }
      for (final a in f.hands.arrows.all) {
        if (!a.flies || !identical(a.by, m.friend) || a.hop <= 0) continue;
        if (flew.add(a) && from == 0) from = a.y - m.y;
      }
      shots = math.max(shots, flew.length);
      if (m.phase == MachinePhase.fires) {
        stood = m.friend.agent!.world.$1.y - ground;
      }
      thrown = math.max(
        thrown,
        f.foes.where((o) => o.push.height > 0.1).length,
      );
      if (m.phase.index > MachinePhase.builds.index && m.isOn) {
        // Nobody stands in the machine.
        for (final o in f.foes) {
          if (!o.alive || o.push.on || m.phase == MachinePhase.falls) continue;
          final dx = o.x - m.x, dz = o.z - m.z;
          expect(math.sqrt(dx * dx + dz * dz), greaterThan(0.8));
        }
      }
    }
    expect(seen, containsAll(MachinePhase.values.skip(2)));
    // One part after the other: the block of the friend, the wall of two times two,
    // the dispensers, each with its face, and the lever.
    expect(order, [1, 3, 5, 7, 9, 10]);
    // The friend stands on its block as it shoots, and on the ground again.
    expect(stood, closeTo(1, 0.05));
    expect(m.friend.agent!.world.$1.y - ground, closeTo(0, 0.1));
    // The arrows come from over the heads.
    expect(from, inInclusiveRange(2, 2.6));
    expect(shots, greaterThan(12));
    expect(thrown, greaterThan(1));
    expect(f.hearts, greaterThan(5));
    expect(parts.any((a) => isShown(g, g.handle(a))), isFalse);
    // One of the dispensers smokes before the end, and both at the end.
    expect(smoked.map((n) => n.split(' ').first), contains('stays'));
    expect(smoked.where((n) => n.startsWith('falls')), hasLength(2));
    expect(m.friend.isFree, isTrue);
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a friend throws TNT into the crowd, away from all of ours', () {
    final (g, f, c) = stage<Charge>();
    waitsFor(g, f, c.friend, 7.5);
    c.wait = 0;
    for (var i = 0; i < 120 && !c.isOn; i++) {
      frame(g);
    }
    expect(c.phase, ChargePhase.runs);
    final block = things(g, f, 'charge').single;
    final white = things(g, f, 'flash').single;
    var flashes = 0, was = false, high = 0.0, low = 9.0;
    final dead = f.stage.dead;
    for (var i = 0; i < 60 * 6 && c.isOn; i++) {
      frame(g);
      if (!c.isOn) break;
      if (c.phase == ChargePhase.runs) continue;
      if (c.phase == ChargePhase.lifts && c.time < 0.05) {
        // He is well in the frame.
        final p = c.friend;
        expect(f.friends.shows.seesWell(p.x, f.y + 2, p.z, 3.5, 10.5), isTrue);
      }
      // One of the two shows.
      expect(
        isShown(g, g.handle(block)) != isShown(g, g.handle(white)),
        isTrue,
      );
      final now = isShown(g, g.handle(white));
      if (now && !was) flashes++;
      was = now;
      // Its middle is half a metre over the origin of the mesh, and it turns.
      final p = c.at;
      if (c.phase == ChargePhase.lifts && c.time > 0.4) {
        // Over the head, in the hands.
        expect(p.y - f.y, inInclusiveRange(2.2, 2.9));
        final dx = p.x - c.friend.x, dz = p.z - c.friend.z;
        expect(math.sqrt(dx * dx + dz * dz), lessThan(0.7));
      }
      high = math.max(high, p.y - f.y);
      low = math.min(low, p.y - f.y);
    }
    expect(flashes, 2);
    expect(high, greaterThan(3.2));
    expect(low, closeTo(0.5, 0.1));
    expect(f.friends.shows.toOurs(c.x, c.z, c.friend), greaterThan(4));
    for (var i = 0; i < 40; i++) {
      frame(g);
    }
    expect(f.stage.dead - dead, greaterThan(1));
    // It throws nobody of ours.
    expect(f.thrown.share, 0);
    expect(isShown(g, g.handle(block)) || isShown(g, g.handle(white)), isFalse);
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('the TNT comes to the player as well while the camera is far back', () {
    final (g, f, c) = stage<Charge>();
    double lens() {
      final dx = f.follow.x - f.x, dz = f.follow.z - f.z;
      return math.sqrt(dx * dx + dz * dz);
    }

    // The crowd around the player sends the camera back.
    for (var i = 0; i < 300 && lens() < 7; i++) {
      var n = 0;
      for (final o in f.foes) {
        if (!o.alive || o.target != null || n == 14) continue;
        final a = n * 0.45, d = 2.4 + 0.5 * (n % 3);
        o
          ..feet.place(f.x + math.sin(a) * d, f.y, f.z + math.cos(a) * d)
          ..pause = 3
          ..writeIn(g);
        n++;
      }
      frame(g);
    }
    expect(lens(), greaterThan(7));
    rows(g, f, c.friend, 7);
    c.wait = 0;
    for (var i = 0; i < 40 && !c.isOn; i++) {
      frame(g);
    }
    expect(c.phase, ChargePhase.runs);
    expect(lens(), greaterThan(6));
    final jx = c.x - f.x, jz = c.z - f.z;
    expect(math.sqrt(jx * jx + jz * jz), inInclusiveRange(5, 9));
    expect(f.friends.shows.offAt(c.x, c.z), lessThan(0.5));
    final dx = c.x - f.follow.x, dz = c.z - f.follow.z;
    expect(math.sqrt(dx * dx + dz * dz), greaterThan(lens()));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a friend leaps over the heads and throws all around the landing', () {
    final (g, f, v) = stage<Vault>();
    // One of each kind that a landing meets.
    for (final k in ['ArmouredZombie', 'SmallZombie', 'CreeperSpawn']) {
      within(g, () => f.tells.comes(k, f.x, f.y, f.z - 20, health: 4));
      for (var i = 0; i < 6; i++) {
        frame(g);
      }
    }
    Foe of(String k) =>
        f.foes.lastWhere((o) => identical(o.values, f.values.foes[k]));
    final armoured = of('ArmouredZombie'), small = of('SmallZombie');
    final creeper = of('CreeperSpawn');
    rows(g, f, v.friend, 5);
    final p = v.friend, sword = p.weapons.first;
    final grip = [...sword.localTransform];
    v.wait = 0;
    for (var i = 0; i < 400 && v.phase != VaultPhase.leaps; i++) {
      frame(g);
    }
    expect(v.phase, VaultPhase.leaps);
    // The landing is beyond Jesse and in the middle of the frame, and no point of
    // the way there is between the camera and him.
    expect(
      f.friends.shows.seesWell(v.x, f.y + 1.2, v.z, 7, 12, part: 0.5),
      isTrue,
    );
    final cx = f.follow.x, cz = f.follow.z;
    double far(double x, double z) =>
        math.sqrt((x - cx) * (x - cx) + (z - cz) * (z - cz));
    for (var i = 0; i <= 10; i++) {
      final wx = p.x + (v.x - p.x) * i / 10, wz = p.z + (v.z - p.z) * i / 10;
      expect(far(wx, wz), greaterThan(far(f.x, f.z) - 0.1));
    }
    var high = 0.0, thrown = <Foe>{};
    final leapt = p.values.lines['leaps']!;
    expect(leapt, isNotEmpty);
    var there = false;
    for (var i = 0; i < 120 && v.isOn; i++) {
      frame(g);
      if (!v.isOn) break;
      if (!there && v.values.begin + v.time > v.values.lands - 0.05) {
        // They stand around the place of the landing.
        there = true;
        for (final (i, o) in [armoured, small, creeper].indexed) {
          final a = 2.1 * i;
          o
            ..feet.place(v.x + 1.1 * math.sin(a), f.y, v.z + 1.1 * math.cos(a))
            ..writeIn(g);
        }
      }
      expect(sword.localTransform[2], closeTo(v.values.grip[2], 1e-6));
      final hips = g.runtime.world.jointLocal(
        p.agent!.name,
        '632fd7a5765ba466',
      );
      high = math.max(high, hips!.getTranslation().y);
      thrown.addAll(f.foes.where((o) => o.push.height > 0.1));
    }
    // The hips are over the heads of the crowd.
    expect(high, greaterThan(2));
    expect(v.isOn, isFalse);
    expect(sword.localTransform, grip);
    expect(p.x, closeTo(v.x, 0.05));
    expect(p.z, closeTo(v.z, 0.05));
    expect(f.friends.shows.hasRoom(p.x, p.z), isTrue);
    expect(f.friends.shows.toOurs(v.x, v.z, p), greaterThan(1.2));
    expect(thrown, containsAll([armoured, small]));
    expect(thrown.length, greaterThan(3));
    expect(armoured.armour!.isWhole, isFalse);
    expect(creeper.alive, isTrue);
    expect(creeper.fuse!.burns, isFalse);
    // Jesse stays where he is.
    expect(f.thrown.share, 0);
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a leap lands on free ground beside the blocks of the player', () {
    final (g, f, v) = stage<Vault>();
    rows(g, f, v.friend, 5);
    v.wait = 0;
    final p = v.friend, s = f.blocks.space!, low = f.y;
    // Any agent of ours does for what the frame shows of a block.
    final looks = f.player.scene.agents.firstWhere(
      (a) => RegExp(r'^freeCombat_\d+light').hasMatch(a.name),
    );
    void puts(double x, double z) {
      final bx = s.blockX(x), by = s.blockY(low + 0.5), bz = s.blockZ(z);
      expect(s.put(bx, by, bz), isTrue);
      f.blocks.all.add(Block(bx, by, bz, g.handle(looks), 1));
    }

    // Until the feet have left the ground.
    final k = v.values;
    for (var i = 0; i < 400; i++) {
      if (v.flies && k.begin + v.time > k.jumps + 0.03) break;
      frame(g);
    }
    expect(v.flies, isTrue);
    // A block comes to the landing, and the player is on one.
    final x = v.x, z = v.z;
    f.blocks.all.clear();
    puts(x, z);
    puts(f.x, f.z);
    f.feet.place(f.x, low + 1, f.z);
    for (var i = 0; i < 120 && v.isOn; i++) {
      frame(g);
      if (v.flies) expect(p.feet.y, closeTo(low, 0.3));
    }
    expect(v.isOn, isFalse);
    expect((v.x - x).abs() + (v.z - z).abs(), greaterThan(0.3));
    expect(p.feet.y, closeTo(low, 0.3));
    expect(f.blocks.blockAt(p.x, low + 0.5, p.z), isNull);
    expect(f.friends.shows.hasRoomAt(p.x, low, p.z), isTrue);
    f.blocks.all.clear();
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a friend does not leap as the player turns away before it', () {
    final (g, f, v) = stage<Vault>();
    rows(g, f, v.friend, 5);
    v.wait = 0;
    for (var i = 0; i < 400 && v.phase != VaultPhase.leaps; i++) {
      frame(g);
    }
    expect(v.phase, VaultPhase.leaps);
    final count = v.count, x = v.friend.x, z = v.friend.z;
    for (var i = 0; i < 9; i++) {
      g.controls.hostCursor = (x: 0.6, y: 0.5);
      frame(g);
    }
    expect(v.isOn, isFalse);
    expect(v.count, count - 1);
    expect(v.wait, greaterThan(0));
    expect((v.friend.x - x).abs() + (v.friend.z - z).abs(), lessThan(0.2));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a snapshot in the middle of a show goes on in the same way', () {
    final reg = gameSnapRegistry();
    List<Object?> state(GameSession g) {
      final f = fightOf(g)!;
      final all = f.friends.shows.all;
      final m = all.whereType<Machine>().single;
      final c = all.whereType<Charge>().single;
      final v = all.whereType<Vault>().single;
      return [
        ...[m.phase, m.time, m.x, m.yaw, m.count, m.wait],
        ...[c.phase, c.time, c.x, c.count, c.wait],
        ...[v.phase, v.time, v.x, v.z, v.count, v.wait],
        ...v.friend.weapons.first.localTransform,
        for (final p in f.friends.all) ...[p.x, p.z, p.isBusy],
        for (final n in ['machine', 'charge', 'flash'])
          for (final a in things(g, f, n)) ...[
            isShown(g, g.handle(a)),
            a.world.$1.y,
          ],
        for (final o in f.foes) ...[o.x, o.z, o.alive],
      ];
    }

    void goesOn(GameSession a, String part) {
      final b = night()..readSnapshot(reg, a.writeSnapshot(reg));
      for (var i = 0; i < 90; i++) {
        frame(a);
        frame(b);
        expect('${state(b)}', '${state(a)}', reason: '$part $i');
      }
    }

    final (g, f, m) = stage<Machine>();
    rows(g, f, m.friend, 8);
    m.wait = 0;
    for (final part in [MachinePhase.builds, MachinePhase.fires]) {
      for (var i = 0; i < 600 && m.phase != part; i++) {
        frame(g);
      }
      expect(m.phase, part);
      goesOn(g, part.name);
    }
    final (h, k, c) = stage<Charge>();
    waitsFor(h, k, c.friend, 7.5);
    c.wait = 0;
    for (var i = 0; i < 300 && c.phase != ChargePhase.flies; i++) {
      frame(h);
    }
    expect(c.phase, ChargePhase.flies);
    goesOn(h, 'flies');
    final (l, e, v) = stage<Vault>();
    rows(l, e, v.friend, 5);
    v.wait = 0;
    for (var i = 0; i < 400 && (v.phase != VaultPhase.leaps || i < 9); i++) {
      frame(l);
    }
    for (var i = 0; i < 20; i++) {
      frame(l);
    }
    expect(v.phase, VaultPhase.leaps);
    goesOn(l, 'leaps');
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('the renderer has the mesh of each thing of the shows', () {
    final g = inHorde(), f = fightOf(g)!, sets = slicePulledSource(hordeSlice)!;
    final has = <String>{};
    for (final n in sets.folders('')) {
      if (!sets.exists('$n/cooked.json')) continue;
      final all = jsonDecode(utf8.decode(sets.read('$n/cooked.json'))) as Map;
      for (final m in (all['meshes'] as Map).keys) {
        has.add('$m'.split('#').first);
      }
    }
    // It draws a mesh of the first season from the cooked sets of the episode
    // alone, and one that is in none of them is missing without a word.
    expect(has, isNotEmpty);
    for (final (_, mesh, _) in [
      for (final o in f.friends.shows.all) ...o.things,
    ]) {
      if (!mesh.endsWith('.d3dmesh')) continue;
      expect(has, contains(mesh.split('.').first));
    }
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('the episode has the clips, the lines and the sounds of the shows', () {
    final g = inHorde(), f = fightOf(g)!;
    final has = {
      for (final b in SliceAudio.load(hordeSlice).banks) ...b.jsonByPath.keys,
    };
    for (final o in f.friends.shows.all) {
      final (sounds, clips) = switch (o) {
        Machine(values: final k) => (
          [...k.places, ...k.clicks, ...k.volley, ...k.breaks],
          [k.builds, k.pulls],
        ),
        Charge(values: final k) => (
          [...k.fuse, ...k.toss, ...k.lands],
          [k.holds, k.tosses],
        ),
        Vault(values: final k) => ([...k.jump, ...k.land], [k.clip]),
        _ => (<SoundPick>[], <String>[]),
      };
      for (final p in sounds) {
        expect(p.any, isNotEmpty);
        expect(has, containsAll(p.any));
      }
      for (final c in clips) {
        final a = o.friend.agent!;
        final clip = g.runtime.engine.clipFor(a.name, '$c.anm');
        expect(clip, isNotNull, reason: c);
      }
      for (final what in ['machine', 'works', 'throws', 'blast', 'leaps']) {
        for (final id in o.friend.values.lines[what] ?? const <int>[]) {
          expect(g.slice.chore('say_$id.chore'), isNotNull, reason: '$id');
        }
      }
    }
    expect(errors, isEmpty);
  }, skip: noHorde);
}
