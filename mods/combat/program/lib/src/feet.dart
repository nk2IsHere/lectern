import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'gait.dart' show rootOf;
import 'ground.dart';

/// The place of a body's feet, with its jumps and its falls.
final class Feet {
  double x = 0, y = 0, z = 0;

  /// The height of the ground under the feet.
  double ground = 0;

  /// The speed upwards in the air.
  double rises = 0;

  /// Whether nothing stopped the last step.
  bool free = true;

  /// The speed with which the feet came to the ground in this frame, or 0.
  double landed = 0;

  /// The way that the feet still show of the last steps up and down.
  double _late = 0;
  final _at = Float64List(4);

  /// The fall in units per second in a second, with which a jump of 1.25 units
  /// takes 0.6 seconds.
  static const gravity = 27.8;

  /// The highest speed of a fall.
  static const _fastest = 30.0;

  bool get inAir => rises != 0 || y > ground + standing;

  /// The height over the ground in a jump or a fall.
  double get height => inAir ? math.max(0.0, y - ground) : 0;

  /// The height at which the body shows its feet. It goes up a step in some
  /// frames.
  double get shown => y + _late;

  /// Puts the feet at a place, on the ground there.
  void place(double px, double py, double pz) {
    x = px;
    y = ground = py;
    z = pz;
    rises = _late = landed = 0;
  }

  /// Jumps [height] units high, unless the feet are in the air.
  bool jump(double height) {
    if (inAir) return false;
    rises = rootOf(2 * gravity * height);
    return true;
  }

  /// Goes by [dx] and [dz] on a wall up to the height [to], at most [most].
  void climb(Ground on, double dx, double dz, double to, double most) {
    on.step(x, math.min(to, most), z, dx, dz, _at);
    x = _at[0];
    y = _at[1];
    z = _at[2];
    ground = _at[3].isFinite ? _at[3] : y;
    rises = landed = _late = 0;
    free = true;
  }

  /// Goes by [dx] and [dz] over [on] in [dt] seconds, and falls.
  void move(Ground on, double dx, double dz, double dt) {
    final was = y, up = rises;
    free = on.step(x, y, z, dx, dz, _at);
    x = _at[0];
    y = _at[1];
    z = _at[2];
    ground = _at[3];
    landed = 0;
    _late *= libm.exp(-dt / 0.06);
    if (!ground.isFinite) ground = y;
    if (up == 0 && y <= ground + standing) {
      y = ground;
      _late += was - y;
      if (_late.abs() < 1e-4) _late = 0;
      return;
    }
    rises = math.max(-_fastest, up - gravity * dt);
    y += (up + rises) / 2 * dt;
    if (rises > 0 && y - ground > on.headroom(x, ground, z) - _tall) {
      y = math.max(ground, ground + on.headroom(x, ground, z) - _tall);
      rises = -1e-3;
    }
    if (y <= ground && rises <= 0) {
      landed = -rises;
      y = ground;
      rises = 0;
    }
  }

  static const _tall = 1.85;

  void snapWrite(SnapWriter w) =>
      w.doubles([x, y, z, ground, rises, landed, _late, free ? 1 : 0]);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    x = d[0];
    y = d[1];
    z = d[2];
    ground = d[3];
    rises = d[4];
    landed = d[5];
    _late = d[6];
    free = d[7] != 0;
  }
}
