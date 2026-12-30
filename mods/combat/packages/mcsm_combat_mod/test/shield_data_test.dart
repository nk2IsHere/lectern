@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'horde.dart';

/// The raised shield in the crowd of the horde of Ep105.
void main() {
  setUpAll(registerHorde);
  setUp(errors.clear);

  final kHearts = symbolOfLua('Health - Current');

  /// A fight whose enemies stand at the angles [to] to the look, [far] away and
  /// ready for a blow. All others are far away and stay there.
  (GameSession, Fight, List<Foe>) ring(List<double> to, {double far = 2.2}) {
    final g = inHorde(), f = fightOf(g)!;
    for (var i = 0; i < 90; i++) {
      g.tick(1 / 60);
    }
    final all = [
      for (final o in f.foes)
        if (o.alive && o.values.manner == Manner.press) o,
    ];
    final near = all.take(to.length).toList();
    for (final (i, o) in f.foes.indexed) {
      final n = near.indexOf(o), a = f.gait.trunk + (n < 0 ? 0 : to[n]);
      final d = n < 0 ? 30.0 + i : far;
      o
        ..feet.place(f.x + math.sin(a) * d, f.y, f.z + math.cos(a) * d)
        ..pause = n < 0 ? 99 : 0
        ..writeIn(g);
    }
    return (g, f, near);
  }

  /// The angle from the body of the player to [o].
  double angle(Fight f, Foe o) =>
      wrapAngle(math.atan2(o.x - f.x, o.z - f.z) - f.gait.trunk).abs();

  /// Holds the shield for [seconds]. Gives the enemies whose attack began, each
  /// with the time and its angle then.
  List<(double, Foe, double)> holds(GameSession g, Fight f, double seconds) {
    final began = <(double, Foe, double)>[], was = <Foe>{};
    g.controls.keysDown.add(2);
    for (var i = 0; i < seconds * 60; i++) {
      g.tick(1 / 60);
      for (final o in f.foes) {
        if (o.striking < 0) {
          was.remove(o);
        } else if (was.add(o)) {
          began.add((i / 60, o, angle(f, o)));
        }
      }
    }
    g.controls.keysDown.clear();
    return began;
  }

  test('a raised shield stops the blows of a crowd on all sides', () {
    final (g, f, _) = ring([0.3, -0.5, 2.4, -2.5, 3.1]);
    g.propsOf(f.player.live).set(kHearts, 10.0);
    final began = holds(g, f, 5);
    // They come from the side of the shield alone, and it stops each blow.
    expect(began.length, greaterThan(1));
    for (final (_, o, at) in began) {
      expect(at, lessThan(1.45), reason: o.agent.name);
    }
    expect(f.hands.blocks, greaterThan(1));
    expect(f.hearts, greaterThanOrEqualTo(10));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('one behind the shield waits and gives a sound before it comes', () {
    final (g, f, near) = ring([2.8]);
    // The pretending enemies of a crowd have the same voices. This one is alone
    // and pretends nothing.
    final said = <String>[], o = near.single;
    void frame() {
      o.pretence
        ..stop()
        ..wait = 9;
      // Those who come later stay away too.
      for (final (i, p) in f.foes.indexed) {
        if (identical(p, o)) continue;
        p
          ..pause = 99
          ..feet.place(f.x, f.y, f.z + 30.0 + i);
      }
      g.tick(1 / 60);
      g.extensions.stateOf(combatMod)!.takeSounds((e, _) {
        if (o.values.pretend.voices.any((p) => p.any.any(e.endsWith))) {
          said.add(e);
        }
      });
    }

    g.controls.keysDown.add(2);
    for (var i = 0; i < 120; i++) {
      frame();
      expect(o.striking, lessThan(0), reason: 'frame $i');
    }
    expect(said, isEmpty);
    for (var i = 0; i < 180 && said.isEmpty; i++) {
      frame();
    }
    expect(said, hasLength(1));
    expect(o.striking, lessThan(0));
    var after = 0;
    while (o.striking < 0 && after < 240) {
      frame();
      after++;
    }
    expect(after, inInclusiveRange(40, 200));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('one who comes from far away does not keep the others waiting', () {
    final (g, f, near) = ring([2.8]);
    final o = near.single;
    // A new one, far away on the side of the shield.
    final far = f.foes.firstWhere(
      (p) => p.alive && !identical(p, o) && p.values.manner == Manner.press,
    )..pause = 0;
    void frame() {
      for (final (i, p) in f.foes.indexed) {
        if (identical(p, o) || identical(p, far)) continue;
        p
          ..pause = 99
          ..feet.place(f.x, f.y, f.z + 60.0 + i);
      }
      g.tick(1 / 60);
    }

    g.controls.keysDown.add(2);
    var first = -1;
    for (var i = 0; i < 420 && first < 0; i++) {
      if (far.turn) expect(far.away, lessThan(9), reason: 'frame $i');
      frame();
      if (o.striking >= 0) first = i;
    }
    expect(first, inInclusiveRange(120, 419));
    g.controls.keysDown.clear();
    // One that has the turn and does not get there gives it back.
    far
      ..feet.place(f.x + 12, f.y, f.z)
      ..takeTurn(f.eyes);
    for (var i = 0; i < 135; i++) {
      far.feet.place(f.x + 12, f.y, f.z);
      frame();
    }
    expect(far.turn, isFalse);
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a blow from behind breaks off as the shield goes up', () {
    final (g, f, near) = ring([2.6], far: 1.6);
    final o = near.single;
    for (var i = 0; i < 600 && o.striking < 0; i++) {
      g.tick(1 / 60);
    }
    expect(o.striking, greaterThanOrEqualTo(0));
    expect(angle(f, o), greaterThan(1.6));
    final had = f.hearts;
    holds(g, f, 1);
    expect(f.hearts, greaterThanOrEqualTo(had));
    expect(errors, isEmpty);
  }, skip: noHorde);
}
