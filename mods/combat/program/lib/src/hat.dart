// A thing on the head of an enemy, by which one knows it in the crowd. It has
// its own size, as an enemy smaller than its model has a head as small.

import 'package:lectern_mod/game.dart' show Agent, Bone, Game, Property;
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'foe.dart';
import 'values.dart';

const _size = Property('Render Global Scale');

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
  Agent? _thing;
  List<Bone>? _joint;

  // alloc-cold: once per enemy with a hat
  /// Takes the [thing] that the scripts made for the enemy [of].
  void take(Agent thing, Agent of) {
    _thing = thing
      ..watch()
      ..lightLike(of)
      ..setNumber(_size, values.size)
      ..show(true);
  }

  /// Puts it on the head of [o], which has the way [yaw]. It goes with one that
  /// is no longer there.
  void place(Game game, Foe o) {
    final a = _thing;
    if (a == null) return;
    final here = (o.alive || o.dying >= 0) && !o.agent.isHidden;
    if (!here || !a.exists) {
      a.show(false);
      _thing = null;
      return;
    }
    final bones = _joint ??= _find(o.agent), k = o.values.size;
    if (bones.isEmpty) return;
    game.readBones(bones);
    if (o.alive) (o..agent.read()).readsBack();
    final at = o.wrote, j = bones.first;
    if (!j.isKnown) return;
    // The agent stands upright, thus only its turn counts.
    final sn = 2 * at[4] * at[6], cs = 1 - 2 * at[4] * at[4];
    // The joint of the head turns with the clips. The hat keeps level but for
    // its nod.
    final x = j.x * k, y = j.y * k + values.up, z = j.z * k;
    final half = libm.atan2(at[4], at[6]);
    a.place(
      at[0] + x * cs + z * sn,
      at[1] + y,
      at[2] - x * sn + z * cs,
      0,
      libm.sin(half),
      0,
      libm.cos(half),
    );
  }

  // alloc-cold: once per hat and restore
  List<Bone> _find(Agent a) => [?a.bone(values.joint)];

  void snapWrite(SnapWriter w) => w.ref(_thing);
  void snapRead(SnapReader r) => _thing = r.ref<Agent?>();
}
