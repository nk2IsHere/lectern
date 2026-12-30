@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'street.dart';

/// The camera and the body in a dodge.
void main() {
  final skip = noStreet;
  setUpAll(registerStreet);

  const w = 0x57, a = 0x41, s = 0x53, d = 0x44, dodge = 0x43;

  /// How far the joints of the body and the middle of the shield are over the
  /// edge of the frame, as a share of half its height. Less than 0 for a body
  /// that is whole in the frame.
  double out(GameSession g, Fight f, Set<String> joints) {
    final c = f.follow, half = math.tan(Lens.halfOf(f.lens.now));
    final sn = math.sin(c.yaw), cs = math.cos(c.yaw);
    final st = math.sin(c.tilt), ct = math.cos(c.tilt);
    double over(double x, double y, double z) {
      final dx = x - c.x, dy = y - c.y, dz = z - c.z;
      final ahead = dx * sn + dz * cs, right = dz * sn - dx * cs;
      final depth = ahead * ct - dy * st, up = ahead * st + dy * ct;
      if (depth < 0.8) return 9;
      return math.max(
        up.abs() / depth / half - 1,
        right.abs() / depth / half / (16 / 9) - 1,
      );
    }

    final p = f.player;
    final (at, turn) = p.world;
    final world = g.runtime.world;
    var most = -1.0;
    for (final j in g.slice.skeleton(p.data.skeleton!)!.joints) {
      final m = world.jointLocal(p.name, j.name);
      // The joints of the face are in the head.
      if (m == null || !joints.contains(j.name)) continue;
      final v = turn.rotate(Vec(m.storage[12], m.storage[13], m.storage[14]));
      most = math.max(most, over(at.x + v.x, at.y + v.y, at.z + v.z));
    }
    return most;
  }

  /// Stands for a while with one enemy at the side for the close view, or with
  /// all of them far away.
  void ready(GameSession g, Fight f, {required bool close}) {
    for (var i = 0; i < 90; i++) {
      for (final (n, o) in f.foes.where((o) => o.alive).indexed) {
        final to = f.follow.yaw + (n == 0 ? 0.9 : math.pi);
        final r = n == 0 && close ? 2.6 : 14.0;
        o.feet.place(f.x + math.sin(to) * r, f.y, f.z + math.cos(to) * r);
        o.writeIn(g);
      }
      g.tick(1 / 60);
    }
    final k = f.values.camera;
    expect(f.camera.views.now, close ? k.close : k.usual);
  }

  test('in a leap the head stays in the frame and the chest at the look', () {
    final g = inFight(), f = fightOf(g)!, p = f.player;
    waits(g, 1);

    /// The turn of the chest from the look. The stand with the sword has one side
    /// ahead.
    double chest() {
      final m = g.runtime.world.jointLocal(p.name, 'spine4')!.storage;
      final v = p.world.$2.rotate(Vec(m[8], m[9], m[10]));
      return wrapAngle(math.atan2(v.x, v.z) - f.follow.yaw).abs();
    }

    for (final keys in [
      [w], [a], [s], [d], [w, a], [w, d], [s, a], [s, d], //
    ]) {
      ready(g, f, close: true);
      final stands = chest();
      g.controls.keysDown.addAll([...keys, dodge]);
      var most = 0.0, high = 0.0;
      for (var i = 0; i < 34; i++) {
        g.tick(1 / 60);
        expect(out(g, f, _head), lessThan(0), reason: '$keys frame $i');
        high = math.max(high, f.dodge.height);
        most = math.max(most, chest());
      }
      g.controls.keysDown.clear();
      expect(most, lessThan(stands + 0.2), reason: '$keys');
      expect(high, inInclusiveRange(0.02, 0.2));
      expect((f.dodge.height, f.dodge.moves), (0, false));
      waits(g, 0.6);
    }
  }, skip: skip);
}

const _head = {'head'};
