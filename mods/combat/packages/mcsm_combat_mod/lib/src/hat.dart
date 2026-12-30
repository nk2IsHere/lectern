// A thing on the head of an enemy, by which one knows it in the crowd. It has
// its own size, as an enemy smaller than its model has a head as small.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart' show Matrix4;

import 'foe.dart';
import 'shown.dart';
import 'values.dart';

final _size = symbolOfLua('Render Global Scale');

/// The values of a hat.
final class HatValues {
  HatValues(ValueMap v)
    : mesh = v.text('mesh'),
      size = v.number('size', 1),
      up = v.number('up', 0),
      joint = v.text('joint', 'head') {
    v.check();
  }

  /// The file of its mesh, its size and its height over the joint.
  final String mesh;
  final double size, up;
  final String joint;

  bool get isEmpty => mesh.isEmpty;
}

/// The hat of one enemy.
final class Hat {
  Hat(this.values);
  final HatValues values;
  GameAgent? _thing;
  final _joint = Matrix4.zero();

  // alloc-cold: once per enemy with a hat
  /// Takes the [thing] that the scripts made for the enemy [of].
  void take(GameSession s, GameAgent thing, GameAgent of) {
    _thing = thing;
    lightAs(s, of, thing);
    s.runtime
        .agentTransientSet(thing.name, entry: thing.data)
        .setLocal(_size, 'float', values.size);
    show(s, thing, true);
  }

  /// Puts it on the head of [o], which has the way [yaw]. It goes with one that
  /// is no longer there.
  void place(GameSession s, Foe o) {
    final a = _thing;
    if (a == null) return;
    final here = (o.alive || o.dying >= 0) && !o.agent.hidden;
    if (!here || !a.alive) {
      if (a.alive) show(s, a, false);
      _thing = null;
      return;
    }
    final m = _joint, k = o.values.size;
    if (s.runtime.world.jointLocal(o.agent.name, values.joint, into: m) ==
        null) {
      return;
    }
    final at = o.wrote, j = m.storage;
    // The agent stands upright, thus only its turn counts.
    final sn = 2 * at[4] * at[6], cs = 1 - 2 * at[4] * at[4];
    // The joint of the head turns with the clips. The hat keeps level but for
    // its nod.
    final x = j[12] * k, y = j[13] * k + values.up, z = j[14] * k;
    final half = libm.atan2(at[4], at[6]);
    final sine = math.sin(half); // alloc: no box in the compiled code
    final cosine = math.cos(half); // alloc: no box in the compiled code
    a.placeWorld(
      at[0] + x * cs + z * sn,
      at[1] + y,
      at[2] - x * sn + z * cs,
      0,
      sine,
      0,
      cosine,
    );
  }

  void snapWrite(SnapWriter w) => w.ref(_thing);
  void snapRead(SnapReader r) => _thing = r.ref<GameAgent?>();
}
