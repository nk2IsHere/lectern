@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'calls.dart';
import 'horde.dart';

/// What the blast of a creeper does to Jesse, before the fortress of Ep105.
void main() {
  final skip = noHorde;
  setUpAll(registerHorde);
  setUp(errors.clear);
  final kHearts = symbolOfLua('Health - Current');
  double hearts(GameSession g) =>
      (g.propsOf(fightOf(g)!.player.live).get(kHearts)!.value as num)
          .toDouble();

  /// Puts all enemies far away for a frame but for the creeper, which stays
  /// [away] in front of the look.
  void frame(GameSession g, {Foe? bomb, double away = 2}) {
    final f = fightOf(g)!;
    for (final (i, o) in f.foes.indexed) {
      if (!o.alive || identical(o, bomb)) continue;
      o
        ..feet.place(f.x + 25 + i, f.y, f.z)
        ..pause = 3
        ..writeIn(g);
    }
    if (bomb != null && bomb.alive) {
      final to = f.follow.yaw;
      bomb
        ..feet.place(f.x + math.sin(to) * away, f.y, f.z + math.cos(to) * away)
        ..writeIn(g);
    }
    g.tick(1 / 60);
  }

  const had = 10.0;

  /// A fight in which a creeper goes off [away] before Jesse, who had all the
  /// hearts.
  GameSession blast(double away, {void Function(GameSession)? each}) {
    final g = inHorde(), f = fightOf(g)!;
    for (var i = 0; i < 60; i++) {
      frame(g);
    }
    within(
      g,
      () => f.tells.comes('CreeperSpawn', f.x, f.y, f.z - 9, health: 5),
    );
    frame(g);
    final bomb = f.foes.singleWhere((o) => o.fuse != null);
    bomb.fuse!.light(byHit: true);
    while (!bomb.fuse!.isOver) {
      each?.call(g);
      frame(g, bomb: bomb, away: away);
    }
    return g;
  }

  test('beside a blast Jesse flies back, lies there and gets up', () {
    final g = blast(1.8), f = fightOf(g)!, t = f.thrown;
    expect((t.blow, t.falls), (Blow.fall, 1));
    expect(hearts(g), lessThan(had));
    final left = hearts(g), x = f.x, z = f.z;
    final hips = g.slice.skeleton(f.player.data.skeleton!)!.joints.first.name;
    double low = 9, high = 0, quiet = 1, shook = 0;
    var down = 0, swings = 0;
    final had0 = f.attack.sword.swing;
    for (var i = 0; i < 120; i++) {
      final yaw = f.follow.yaw;
      // Zombies at Jesse, and the button of a swing.
      if (i < 60) click(g);
      for (final o in f.foes.where((o) => o.alive).take(3)) {
        o.feet.place(f.x + 1, f.y, f.z);
      }
      g.tick(1 / 60);
      if (t.isDown) {
        down++;
        expect(hearts(g), left);
        if (f.attack.sword.swing != had0) swings++;
      }
      final m = g.runtime.world.jointLocal(f.player.name, hips)!;
      final y = f.player.world.$1.y - f.y + m.storage[13];
      low = math.min(low, y);
      high = math.max(high, y);
      quiet = math.min(
        quiet,
        (g.extensions.stateOf(combatMod)! as CombatState).loudness,
      );
      final cam = f.view.world.$2.rotate(const Vec(0, 0, 1));
      shook = math.max(shook, wrapAngle(math.atan2(cam.x, cam.z) - yaw).abs());
    }
    // About 1.1 s from the blast until Jesse stands.
    expect(down, inInclusiveRange(60, 70));
    expect(swings, 0);
    expect(t.isDown, isFalse);
    // Up through the air and down onto the back.
    expect(high, greaterThan(1));
    expect(low, lessThan(0.3));
    final way = math.sqrt(math.pow(f.x - x, 2) + math.pow(f.z - z, 2));
    expect(way, inInclusiveRange(2, 3.4));
    expect(quiet, closeTo(0.5, 0.01));
    expect(shook, inInclusiveRange(0.008, 0.08));
    expect(errors, isEmpty);
  }, skip: skip);

  test('a dodge leaves the ground sooner', () {
    final g = blast(1.8), f = fightOf(g)!;
    for (var i = 0; i < 10; i++) {
      frame(g);
    }
    // A press in the air waits until the ground.
    g.controls.keysDown.add(0x43);
    frame(g);
    g.controls.keysDown.clear();
    expect(f.dodge.moves, isFalse);
    var at = 0;
    while (!f.dodge.moves && at < 60) {
      frame(g);
      at++;
    }
    expect(at, inInclusiveRange(12, 24));
    expect((f.thrown.isDown, f.thrown.share), (false, 0));
    expect(errors, isEmpty);
  }, skip: skip);

  test('farther away Jesse staggers, then only flinches', () {
    final g = blast(3.6), f = fightOf(g)!;
    expect(f.thrown.blow, Blow.stagger);
    // The half of the harm.
    final near = blast(1.8);
    expect(had - hearts(g), closeTo((had - hearts(near)) / 2, 0.01));
    final x = f.x, z = f.z;
    var steps = 0.0, sway = 0.0;
    for (var i = 0; i < 40; i++) {
      frame(g);
      steps = math.max(steps, f.gait.moving);
      sway = math.max(sway, f.body.sway);
      expect(f.thrown.isDown, isFalse);
    }
    final way = math.sqrt(math.pow(f.x - x, 2) + math.pow(f.z - z, 2));
    expect(way, closeTo(1.2, 0.25));
    expect(steps, greaterThan(0.5));
    expect(sway, greaterThan(0.3));

    final far = blast(7);
    expect((fightOf(far)!.thrown.blow, hearts(far)), (Blow.flinch, had));
    expect(fightOf(far)!.isMoved, isFalse);
    expect(errors, isEmpty);
  }, skip: skip);

  test('a raised shield takes the blast', () {
    final g = blast(1.8, each: (g) => g.controls.keysDown.add(0x02));
    final f = fightOf(g)!;
    expect((f.thrown.blow, hearts(g), f.hands.blocks), (Blow.slide, had, 1));
    final x = f.x, z = f.z;
    for (var i = 0; i < 40; i++) {
      frame(g);
    }
    final way = math.sqrt(math.pow(f.x - x, 2) + math.pow(f.z - z, 2));
    expect(way, closeTo(1, 0.25));
    expect(errors, isEmpty);
  }, skip: skip);
}
