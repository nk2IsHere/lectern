@Tags(['slicedata'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart' show SliceAudio;
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'enemies.dart';
import 'game_side.dart';
import 'street.dart';
import 'values.dart';

/// The fight against the zombies in the street of Ep202, played by a hand that
/// goes to the nearest one and swings.
void main() {
  final slice = streetSlice, skip = noStreet;

  setUpAll(registerStreet);

  setUp(errors.clear);

  List<double> places(Fight f) => [
    f.x, f.z, f.follow.x, f.follow.yaw, f.hearts, f.stamina.left, //
    for (final o in f.foes) ...[o.x, o.z, o.health, o.striking],
  ];

  test('the waves come, the story goes on after the last one, and a snapshot '
      'plays on as the fight', () {
    mods(on: true);
    final a = street();
    boot(a);
    while (fightOf(a) == null && a.clock < 30) {
      play(a);
    }
    final from = a.clock, reg = gameSnapRegistry();
    Object? smokeOf(GameSession g) => g
        .propsOf(g.scenes.findAgent('fx_smokePlume')!)
        .get(symbolOfLua('Emitter - Fade Near Start'))
        ?.value;
    Object? smoke;
    var behind = 0.0;
    GameSession? b;
    var taken = 0, left = 0, most = 0, added = 0, last = '';
    final watch = EnemyWatch();
    while (fightOf(a) != null && a.clock < from + 120) {
      play(a);
      final f = fightOf(a);
      if (f == null) break;
      watch.see(f, a.dt);
      most = math.max(most, f.foes.where((o) => o.alive).length);
      added = math.max(added, f.foes.where((o) => o.alive && o.added).length);
      last = f.name;
      smoke = smokeOf(a);
      final e = f.values.effects;
      behind = f.follow.away + e.after + e.over;
      // In the first wave, and with those who came beside the story.
      if (taken == 0 && a.clock > from + 3 || taken == 1 && added > 1) {
        taken++;
        b = street()..readSnapshot(reg, a.writeSnapshot(reg));
        left = 180;
      } else if (b != null) {
        // The restored fight goes on as the first one, played by the same hand.
        play(b);
        expect(places(fightOf(b)!), places(f));
        if (--left == 0) b = null;
      }
    }
    expect(taken, 2);
    expect(smoke, closeTo(behind, 0.06), reason: 'gone up to Jesse');
    expect(smokeOf(a), 1, reason: 'as the game has it after the fight');
    expect(last, 'cs_failZombieFight');
    // The first one of the last wave can fall before the others are there.
    expect(most, inInclusiveRange(4, 5));
    expect(added, inInclusiveRange(4, 5));
    // The story's next scene began, and the copies are gone with the fight.
    for (var i = 0; i < 240; i++) {
      play(a);
    }
    // Everybody looked at Jesse, and nobody keeps a clip of the fight.
    expect(watch.longestOff, lessThan(0.4));
    // Two attack at once and one of them from outside the frame, those before
    // Jesse are served, and the others are never still.
    expect(watch.turns, 2);
    expect(watch.hidden, lessThan(2));
    expect(watch.longestIgnored, lessThan(1));
    expect(watch.longestStill, lessThan(3));
    expect(layersOf(a), isEmpty);
    bool isCopy(GameAgent g) => g.name.startsWith('freeCombat_');
    for (final s in a.scenes.active) {
      expect(s.agents.where(isCopy).map((g) => g.name), isEmpty);
    }
    expect(errors, isEmpty);
  }, skip: skip);

  test('each key does something in the street', () {
    final g = inFight();
    final f = fightOf(g)!;

    /// Holds [keys] until [did] is true, or fails after half a second. Then
    /// lets go and waits for the feet and the arms to be still.
    void press(List<int> keys, bool Function() did, String what) {
      g.controls.keysDown.addAll(keys);
      var works = false;
      for (var i = 0; i < 30 && !works; i++) {
        g.tick(1 / 60);
        works = did();
      }
      g.controls.keysDown.clear();
      expect(works, isTrue, reason: what);
      for (var i = 0; i < 40; i++) {
        g.tick(1 / 60);
      }
    }

    // The speed forward and to the right, seen from the camera.
    double ahead() =>
        f.vx * math.sin(f.follow.yaw) + f.vz * math.cos(f.follow.yaw);
    double right() =>
        f.vz * math.sin(f.follow.yaw) - f.vx * math.cos(f.follow.yaw);
    // First, before an enemy stands in the way.
    press([0x57, 0x10], () => ahead() > f.values.steps.walk * 1.1, 'Shift');
    press([0x57], () => ahead() > 1, 'W');
    press([0x53], () => ahead() < -1, 'S');
    press([0x41], () => right() < -1, 'A');
    press([0x44], () => right() > 1, 'D');
    press([0x20], () => f.feet.inAir && f.y > 0.3, 'Space');
    expect(f.feet.inAir, isFalse, reason: 'and lands');
    // The click comes as an event of the game.
    g.post(InputEvent(0x1080, 0, x: 0.5, y: 0.5));
    press([1], () => f.attack.sword.since < 0.1, 'the left button');
    final h = f.hands;
    if (h.hasShield) {
      press([2], () => h.raised >= 1, 'the right button raises the shield');
    }
    if (h.hasBow) {
      press([0x32], () => h.bowOut, '2');
      press([2], () => h.power > 0.3, 'the right button draws the bow');
      press([0x31], () => !h.bowOut, '1');
    }
    press([0x33], () => h.blocksOut, '3');
    final had = f.blocks.left;
    press([2], () => f.blocks.left < had, 'the right button puts a block');
    press([0x31], () => !h.blocksOut, '1');
    // The screen of the mod draws the picture of the game's icon.
    expect(g.scenes.findAgent('ui_combat_weaponIcon')?.hidden, isTrue);
    final yaw = f.follow.yaw;
    g
      ..controls.hostCursor = (x: 0.6, y: 0.5)
      ..tick(1 / 60);
    expect(f.follow.yaw, isNot(yaw), reason: 'the mouse');
    expect(g.scenes.findAgent('ui_health_heart10')?.hidden, isFalse);
    expect(errors, isEmpty);
  }, skip: skip);

  test('each button of a gamepad does something in the street', () {
    final g = inFight();
    final f = fightOf(g)!, h = f.hands;

    /// Holds [pad] until [did] is true, or fails after half a second.
    void press(PadState pad, bool Function() did, String what) {
      g.controls.pad = pad;
      var works = false;
      for (var i = 0; i < 30 && !works; i++) {
        g.tick(1 / 60);
        works = did();
      }
      g.controls.pad = PadState.idle;
      expect(works, isTrue, reason: what);
      for (var i = 0; i < 40; i++) {
        g.tick(1 / 60);
      }
    }

    PadState button(int b) => PadState.of(buttons: 1 << b);
    double speed() => math.sqrt(f.vx * f.vx + f.vz * f.vz);
    press(
      PadState.of(leftStick: (0, 1), buttons: 1 << PadState.buttonL3),
      () => speed() > f.values.steps.walk * 1.1,
      'the left stick pressed',
    );
    press(PadState.of(leftStick: (0, -1)), () => speed() > 1, 'the left stick');
    final yaw = f.follow.yaw;
    press(
      PadState.of(rightStick: (1, 0)),
      () => (f.follow.yaw - yaw).abs() > 0.05,
      'the right stick',
    );
    press(button(PadState.buttonA), () => f.feet.inAir, 'A');
    press(PadState.of(rt: 1), () => f.attack.sword.since < 0.1, 'RT');
    if (h.hasShield) {
      press(PadState.of(lt: 1), () => h.raised >= 1, 'LT raises the shield');
    }
    if (h.hasBow) {
      press(button(PadState.buttonRB), () => h.bowOut, 'RB');
      press(PadState.of(lt: 1), () => h.power > 0.3, 'LT draws the bow');
      press(button(PadState.buttonLB), () => !h.bowOut, 'LB');
    }
    expect(errors, isEmpty);
  }, skip: skip);

  test('a hit stops the swing and the enemy and sounds at once', () {
    mods(on: true);
    final g = street();
    boot(g);
    final heard = <String>[];
    while (fightOf(g) == null || fightOf(g)!.hits == 0 && g.clock < 40) {
      play(g);
      heard.clear();
      g.extensions.stateOf(combatMod)!.takeSounds((e, _) => heard.add(e));
    }
    final f = fightOf(g)!, k = f.values.impact;
    final foe = f.foes.firstWhere((o) => o.held > 0), x = foe.x, z = foe.z;
    expect(f.impact.held, closeTo(k.stop, 1e-9));
    expect(heard.where((e) => e.startsWith(k.folder)).length, greaterThan(2));
    final yaw = f.follow.yaw;
    play(g);
    play(g);
    expect((foe.x, foe.z), (x, z), reason: 'it holds still');
    expect(f.impact.push, greaterThan(0), reason: 'the camera goes to it');
    for (var i = 0; i < 10; i++) {
      play(g);
    }
    expect(f.impact.held, 0);
    expect((foe.x, foe.z), isNot((x, z)), reason: 'and then goes back');
    expect(f.follow.yaw, isNot(yaw));
  }, skip: skip);

  test('one swing that kills the last two of the story does not end the '
      'fight', () {
    mods(on: true);
    final g = street();
    boot(g);
    while (fightOf(g) == null) {
      play(g);
    }
    final f = fightOf(g)!, two = [...f.foes];
    g.controls.keysDown.clear();
    for (var i = 0; i < 60; i++) {
      g.tick(1 / 60);
    }
    for (final (i, o) in two.indexed) {
      g.propsOf(o.agent.live).set(symbolOfLua('Health - Current'), 0.5);
      final to = f.follow.yaw + (i - 0.5) * 0.5;
      o.feet.place(f.x + math.sin(to) * 1.5, f.y, f.z + math.cos(to) * 1.5);
      o.writeIn(g);
    }
    g.post(InputEvent(0x1080, 0, x: 0.5, y: 0.5));
    for (var i = 0; i < 300; i++) {
      g.tick(1 / 60);
    }
    expect((two.length, two.where((o) => o.alive).length), (2, 0));
    // The next ones are there, and the story waits for them.
    expect(fightOf(g), isNotNull);
    expect(f.foes.where((o) => o.alive), isNotEmpty);
    expect(errors, isEmpty);
  }, skip: skip);

  test('three zombies side by side fall in as many swings as one', () {
    mods(on: true);
    final g = street();
    boot(g);
    while (fightOf(g) == null || fightOf(g)!.foes.length < 3) {
      play(g);
    }
    final f = fightOf(g)!;
    while (f.foes.where((o) => o.alive).length < 3) {
      play(g);
    }
    final row = [
      for (final o in f.foes)
        if (o.alive) o,
    ];
    final order = <Foe>[];
    // The hand stands still from now on, and the whole harm needs the whole
    // cooldown.
    g.controls.keysDown.clear();
    for (var i = 0; i < 60; i++) {
      g.tick(1 / 60);
    }
    var swings = 0;
    for (; row.any((o) => o.alive) && swings < 5; swings++) {
      final a = f.follow.yaw;
      // They stay there until the blade is past them.
      void stands() {
        for (final (i, o) in row.indexed) {
          final to = a + (i - 1) * 0.6;
          if (!o.alive) continue;
          o
            ..feet.place(
              f.x + math.sin(to) * 1.6,
              f.y,
              f.z + math.cos(to) * 1.6,
            )
            ..pause = 3
            ..writeIn(g);
        }
      }

      stands();
      g.post(InputEvent(0x1080, 0, x: 0.5, y: 0.5));
      final had = {for (final o in row) o: o.health};
      for (var i = 0; i < 60; i++) {
        if (i < 20) stands();
        g.tick(1 / 60);
        for (final o in row) {
          if (swings == 0 && o.health < had[o]! && !order.contains(o)) {
            order.add(o);
          }
        }
      }
    }
    // A blow at the player can end one of them.
    expect(swings, inInclusiveRange(3, 4));
    // The first swing reaches all of them. The clip leads the blade, so the one
    // in the middle can be the first.
    expect(order, unorderedEquals(row));
  }, skip: skip);

  test('the sword stands across the lower arm between the swings', () {
    mods(on: true);
    final g = street();
    boot(g);
    while (fightOf(g) == null) {
      play(g);
    }
    final j = g.scenes.findAgent('Jesse')!;
    final elbow = Float64List(7), wrist = Float64List(7), w = Float64List(7);
    // The angle between the lower arm and the blade, which lies along the z of
    // the sword.
    double angle() {
      expect(j.nodeFrameInto(symbolOfLua('elbow_R'), elbow, 0), isTrue);
      expect(j.nodeFrameInto(symbolOfLua('wrist_R'), wrist, 0), isTrue);
      within(g, () => fightOf(g)!.attack.weapon)!.liveInto(w, 0);
      final x = w[3], y = w[4], z = w[5], q = w[6];
      final ax = wrist[0] - elbow[0], ay = wrist[1] - elbow[1];
      final az = wrist[2] - elbow[2];
      final dot =
          ax * 2 * (x * z + q * y) +
          ay * 2 * (y * z - q * x) +
          az * (1 - 2 * (x * x + y * y));
      return math.acos(dot / math.sqrt(ax * ax + ay * ay + az * az)) *
          180 /
          math.pi;
    }

    // The clips of the swings turn the grip on the way, and it is back before
    // the next one.
    for (var i = 0; i < 180; i++) {
      play(g);
      if (fightOf(g)!.attack.sword.since > 0.6) {
        expect(angle(), greaterThan(60));
      }
    }
  }, skip: skip);

  test('the episode has each sound of the fight', () {
    final has = {
      for (final b in SliceAudio.load(slice).banks) ...b.jsonByPath.keys,
    };
    final v = FightValues.read(
      rulesOf('ep202.yml'),
      fightsFile('ep202.yml'),
      [],
    ).single;
    final k = v.impact;
    final picks = [
      ...v.shield.sounds,
      ...k.swish,
      ...v.sword.sweep.sound,
      ...k.hit,
      ...k.critical,
      ...k.last, //
      for (final b in k.blade.values) ...b,
      for (final f in v.foes.values) ...f.struck,
    ];
    expect(picks, hasLength(greaterThan(8)));
    for (final event in [
      for (final p in picks)
        for (final e in p.any) e.startsWith('event:') ? e : k.folder + e,
      v.bow.draws, v.bow.shoots, //
      v.arrows.hits, v.arrows.lands, v.jump.sound, v.jump.land,
    ]) {
      expect(has, contains(event));
    }
  }, skip: skip);

  test('without the mod the session has no part of it', () {
    mods(on: false);
    final g = street();
    boot(g);
    while (g.clock < 13) {
      g.tick(1 / 30);
    }
    expect(g.extensions.stateOf(combatMod), isNull);
    expect(g.lua.sm.doString('return tostring(FreeCombat)').first, 'nil');
    expect(errors, isEmpty);
  }, skip: skip);
}
