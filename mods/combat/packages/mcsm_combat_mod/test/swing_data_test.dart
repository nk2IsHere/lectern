@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'street.dart';

/// Where a swing of the player goes, in the street of Ep202.
void main() {
  final skip = noStreet;
  setUpAll(registerStreet);
  setUp(errors.clear);

  const w = 0x57, a = 0x41, s = 0x53, d = 0x44;
  double degrees(double v) => v * math.pi / 180;

  /// Puts the enemies [at] these degrees to the left of the look, 1.8 m away.
  /// The others are far away.
  List<Foe> around(GameSession g, Fight f, List<double> at) {
    final all = f.foes.where((o) => o.alive).toList();
    for (final (i, o) in all.indexed) {
      final to = f.follow.yaw + degrees(i < at.length ? at[i] : 180);
      final r = i < at.length ? 1.8 : 12.0;
      o
        ..feet.place(f.x + math.sin(to) * r, f.y, f.z + math.cos(to) * r)
        ..writeIn(g);
    }
    return all.sublist(0, at.length);
  }

  /// Swings with [keys] held, and gives the enemies that lost health and the
  /// widest turn of the trunk from the look, to the left.
  (Set<Foe>, double) swing(GameSession g, List<int> keys) {
    final f = fightOf(g)!, had = {for (final o in f.foes) o: o.health};
    final hit = <Foe>{};
    var turn = 0.0;
    g.controls.keysDown.addAll(keys);
    click(g);
    for (var i = 0; i < 24; i++) {
      g.tick(1 / 60);
      final off = wrapAngle(f.gait.trunk - f.follow.yaw);
      if (off.abs() > turn.abs()) turn = off;
      for (final o in f.foes) {
        if (o.health < (had[o] ?? 0)) hit.add(o);
      }
    }
    g.controls.keysDown.clear();
    return (hit, turn);
  }

  test('a swing goes where the player steps', () {
    final g = inFight(), f = fightOf(g)!;
    while (f.foes.where((o) => o.alive).length < 2) {
      g.tick(1 / 60);
    }
    for (final (key, at) in [(a, 90.0), (d, -90.0), (s, 180.0)]) {
      waits(g, 1);
      final [front, other] = around(g, f, [0, at]);
      final (hit, turn) = swing(g, [key]);
      expect(hit, contains(other), reason: 'the keys go to $at');
      expect(turn.abs(), greaterThan(degrees(60)));
      expect(front.alive, isTrue);
      waits(g, 0.6);
      final off = wrapAngle(f.gait.trunk - f.follow.yaw).abs();
      expect(off, lessThan(degrees(20)), reason: 'and Jesse looks back');
    }
    expect(errors, isEmpty);
  }, skip: skip);

  test('without an enemy there it goes to the one in front', () {
    final g = inFight(), f = fightOf(g)!;
    for (final key in [a, d, s, w]) {
      waits(g, 1);
      final [front] = around(g, f, [0]);
      final (hit, turn) = swing(g, [key]);
      expect(hit, {front});
      expect(turn.abs(), lessThan(degrees(35)));
    }
    waits(g, 1);
    around(g, f, []);
    final (hit, turn) = swing(g, [a]);
    expect(hit, isEmpty);
    expect(turn, closeTo(degrees(90), degrees(15)), reason: 'into the air');
  }, skip: skip);

  test('the camera turns a little to the enemy of a swing', () {
    final g = inFight(), f = fightOf(g)!, k = f.values.camera.pull;
    waits(g, 1);
    // A look by hand comes first.
    final from = f.follow.yaw;
    around(g, f, [35]);
    click(g);
    for (var i = 0; i < 20; i++) {
      g
        ..controls.hostCursor = (x: 0.499 + 0.002 * (i % 2), y: 0.5)
        ..tick(1 / 60);
    }
    expect(f.hits, 1);
    expect(wrapAngle(f.follow.yaw - from).abs(), lessThan(degrees(3)));
    waits(g, 2);
    final look = f.follow.yaw;
    around(g, f, [35]);
    click(g);
    waits(g, 1.2);
    final turn = wrapAngle(f.follow.yaw - look);
    expect(f.hits, 2);
    expect(turn, greaterThan(degrees(35) * k.mouse * 0.7));
    expect(turn, lessThan(degrees(15)), reason: 'the way stays the player\'s');
  }, skip: skip);
}
