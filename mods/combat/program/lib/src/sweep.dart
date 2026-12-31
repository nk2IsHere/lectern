// The sweep of a whole swing on the ground. It hits all who stand before the
// player, one after another as the blade comes by.
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'gait.dart' show wrapAngle;
import 'impact.dart' show SoundPick;
import 'values.dart';

/// The values of a sweep.
final class SweepValues {
  SweepValues(ValueMap v)
    : angle = v.angle('angle', 130),
      reach = v.number('reach', 2.4),
      most = v.number('most', 3).round(),
      share = v.number('share', 0.5),
      sound = SoundPick.list(v, 'sound') {
    v.check();
  }

  /// The whole angle before the player and the distance within which it hits.
  final double angle, reach;

  /// The enemies that take the whole harm, and the share of it for the others.
  final int most;
  final double share;

  /// The additional sounds of the swing.
  final List<SoundPick> sound;
}

/// The sweep of the last swing.
final class Sweep {
  Sweep(this.values);
  final SweepValues values;

  /// The way before the player as an angle, and the side to which the blade goes,
  /// 1 to the left and -1 to the right.
  double face = 0, side = 0;

  /// The share of the way that the blade has done, and more than 1 while its
  /// trail goes out. The trail is over at [end].
  double head = end;
  static const end = 1.8;

  /// Whether it hit somebody, without whom it leaves no trail.
  bool met = false;

  /// Whether it can still hit.
  bool _open = false;

  bool get shows => met && head < end;

  // alloc-cold: once per swing
  void begin(double face) {
    this.face = face;
    side = 0;
    head = 0;
    met = false;
    _open = true;
  }

  void stop() {
    head = end;
    met = _open = false;
  }

  /// The blade has done the share [done] of its way and [turned] since the last
  /// frame. False once the sweep is over.
  bool goes(double done, double turned) {
    if (!_open) return false;
    if (side == 0 && turned != 0) side = turned < 0 ? -1 : 1;
    head = done;
    if (done >= 1) _open = false;
    return true;
  }

  /// Goes on with the trail for [dt] seconds, of which the blade needs [whole]
  /// for its way.
  void fade(double dt, double whole) {
    if (_open || head >= end) return;
    head += dt / whole;
  }

  /// Whether the blade came by the place that lies [dx], [dz] from the player.
  bool passed(double dx, double dz) {
    if (dx * dx + dz * dz > values.reach * values.reach) return false;
    final at = wrapAngle(libm.atan2(dx, dz) - face) / values.angle;
    return at.abs() <= 0.5 && at * (side == 0 ? 1.0 : side) + 0.5 <= head;
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([face, side, head])
    ..boolean(met)
    ..boolean(_open);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    face = d[0];
    side = d[1];
    head = d[2];
    met = r.boolean();
    _open = r.boolean();
  }
}
