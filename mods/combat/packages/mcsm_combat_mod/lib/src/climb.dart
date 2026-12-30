// The climb of an enemy up the blocks that the player put into its way.
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'foe.dart';
import 'gait.dart' show sizeOf;
import 'target.dart' show FoeView;

/// The climbs of one enemy.
final class Climb {
  /// [_foe] gets up [_most] metres.
  Climb(this._foe, this._most);
  final Foe _foe;
  final double _most;

  /// Whether it climbs now, and whether it is over the edge already.
  bool isOn = false;
  bool get isOver => isOn && _foe.y >= _top;

  /// The way to the wall as a turn around the height.
  double yaw = 0;

  /// The height of the edge, the seconds on the wall and those until the next
  /// climb.
  double _top = 0, _time = 0, _rests = 0;

  /// The speed up a wall and that over its edge.
  static const speed = 3.4, _over = 2.6;

  /// The room at a foot of the wall that a step takes.
  static const _step = 0.6;

  /// Whether a wall along [dx], [dz] stops it that it can climb. It begins then.
  bool begins(FoeView v, double dx, double dz) {
    final o = _foe;
    if (isOn || _rests > 0 || dx == 0 && dz == 0) return false;
    // A wall of blocks lies along x or along z.
    final alongX = sizeOf(dx) > sizeOf(dz);
    return _finds(o, v, dx, dz, alongX: alongX) ||
        _finds(o, v, dx, dz, alongX: !alongX);
  }

  bool _finds(Foe o, FoeView v, double dx, double dz, {required bool alongX}) {
    final x = alongX ? dx.sign : 0.0, z = alongX ? 0.0 : dz.sign;
    if (x == 0 && z == 0) return false;
    final top = v.ground.edge(o.x + x * 0.62, o.y, o.z + z * 0.62, _most);
    if (!top.isFinite || top - o.y < _step) return false;
    isOn = true;
    _top = top;
    _time = 0;
    yaw = libm.atan2(x, z);
    return true;
  }

  void ends() {
    isOn = false;
    _rests = 0.4;
  }

  /// Goes on by [dt] seconds. False while the enemy goes on foot.
  bool update(double dt, FoeView v) {
    if (_rests > 0) _rests -= dt;
    if (!isOn) return false;
    _time += dt;
    final o = _foe, over = isOver, on = over ? _over * dt : 0.0;
    o.feet.climb(
      v.ground,
      libm.sin(yaw) * on,
      libm.cos(yaw) * on,
      over ? _top : o.y + speed * dt,
      _top + 0.03,
    );
    // Over the edge it stands on the wall, or the wall is gone.
    final stands = over && !o.feet.inAir;
    if (stands || _time > 0.8 + _most / speed) ends();
    return true;
  }

  void snapWrite(SnapWriter w) => w
    ..boolean(isOn)
    ..doubles([yaw, _top, _time, _rests]);

  void snapRead(SnapReader r) {
    isOn = r.boolean();
    final d = r.doubles();
    yaw = d[0];
    _top = d[1];
    _time = d[2];
    _rests = d[3];
  }
}
