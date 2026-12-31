// The legs of a walking body. The hips turn to the way that the body goes, the
// trunk turns back to where it looks, and the clips of the steps go on with the
// ground, so that no foot slides.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'values.dart';

const _turn = 2 * math.pi;

/// [a] in radians between -pi and pi.
double wrapAngle(double a) {
  final r = a - _turn * (a / _turn).roundToDouble();
  return r;
}

/// The size of [v], without the box that `double.abs` can make.
@pragma('vm:prefer-inline')
double sizeOf(double v) => v < 0 ? -v : v;

/// The square root of [v].
@pragma('vm:prefer-inline')
// alloc: one instruction in the compiled code, no box
double rootOf(double v) => math.sqrt(v);

/// The share of the way to a goal after [dt] with the time [seconds] to most of
/// it.
double easeShare(double dt, double seconds) =>
    seconds <= 0 ? 1 : 1 - libm.exp(-dt / seconds);

/// The pose of the legs in each frame. Angles are in radians around the height,
/// 0 along +z.
final class Gait {
  Gait(this.values)
    : weights = Float64List(values.clips.length),
      times = Float64List(values.clips.length);

  final StepValues values;

  /// The way in which the feet and the hips stand in the world.
  double hips = 0;

  /// The way in which the trunk stands in the world.
  double trunk = 0;

  /// The place in the steps, in cycles. The left foot is under the body at each
  /// whole number.
  double phase = 0;

  /// The share of the steps against the stand, 0 to 1.
  double moving = 0;

  /// The share of the steps backwards, 0 to 1.
  double back = 0;

  bool _backwards = false, _turning = false;

  /// The speed that chooses the clips. It comes a little after the wanted one.
  double _pace = 0;

  /// The weight of each clip of the steps against the others. They add up to 1.
  final Float64List weights;

  /// The time of each clip.
  final Float64List times;

  /// The turn of the hips against the look in which the trunk's clip is made, as
  /// that of an archer, who stands with one side ahead. The steps keep near it.
  double lead = 0;

  /// The turn of the trunk against the hips, and the turn of the head against
  /// the trunk.
  double get twist => clampDouble(-_offset, -values.twist, values.twist);
  double get neck => clampDouble(-_offset - twist, -0.6, 0.6);
  double get _offset => wrapAngle(hips - trunk - lead);

  /// The speeds from which on the steps forward and back have no part of the
  /// stand, that of the slowest clip or less.
  late final _whole = _slowest(false), _wholeBack = _slowest(true);

  double _slowest(bool back) {
    var least = 1.1;
    for (final c in values.clips) {
      if (c.back == back) least = math.min(least, c.at);
    }
    return least;
  }

  /// Stands at once, looking along [yaw].
  void stand(double yaw) {
    trunk = yaw;
    hips = wrapAngle(yaw + lead);
    phase = moving = back = _pace = 0;
    _backwards = _turning = false;
    _spread(0);
  }

  /// The lean of the hips to the side of the trunk in this frame, which the
  /// trunk takes back.
  double get level => (1 - values.leanAside) * _lean * libm.sin(twist);
  double _lean = 0;

  /// Goes on by [dt] seconds. The body moved by the speed [vx], [vz] over the
  /// ground and looks along [look]. The way against [front] decides between steps
  /// forward and backward, for which a body with a [lead] has its natural way of
  /// the hips. The body wants to go at the speed [wants], thus a turn
  /// of the way does not stop its steps. In the air the legs go on with the share
  /// [steps] of their speed.
  @pragma('vm:prefer-inline')
  void update(
    double dt,
    double vx,
    double vz,
    double look,
    double front, {
    double wants = 0,
    double steps = 1,
  }) => _update(dt, vx, vz, look, front, wants, steps);

  /// [update] with fixed parameters, as numbers in a call with optional ones are
  /// boxed.
  void _update(
    double dt,
    double vx,
    double vz,
    double look,
    double front,
    double wants,
    double steps,
  ) {
    final v = values;
    trunk = wrapAngle(trunk + wrapAngle(look - trunk) * easeShare(dt, 0.05));
    final speed = rootOf(vx * vx + vz * vz);
    if (speed > 0.25) {
      _turning = false;
      final course = libm.atan2(vx, vz);
      final way = wrapAngle(course - trunk - lead);
      // The change of the direction of the steps has some room, in which it
      // stays as it is.
      final side = wrapAngle(course - front - lead);
      final limit = _backwards ? v.backward - 0.2 : v.backward;
      _backwards = side > limit || side < -limit;
      const most = 1.75;
      final to = _backwards
          ? clampDouble(wrapAngle(way + math.pi), -most, most)
          : clampDouble(way, -most, most);
      final off = _offset;
      final share = easeShare(dt, moving < 0.2 ? 0.02 : v.turn);
      hips = wrapAngle(trunk + lead + off + (to - off) * share);
    } else {
      _stand(dt);
    }
    back += ((_backwards ? 1.0 : 0.0) - back) * easeShare(dt, 0.06);
    if (back < 0.001) back = 0;
    if (back > 0.999) back = 1;
    final to = math.max(speed, wants);
    _pace += (to - _pace) * easeShare(dt, to > _pace ? 0.04 : 0.15);
    final stride = _spread(_pace);
    // A stand that counts in part makes the steps shorter by its share.
    final whole = back > 0.5 ? _wholeBack : _whole;
    final least = wants > 0 ? clampDouble(wants / whole, 0, 0.9) : 0.0;
    final want = _turning ? 0.7 : clampDouble(speed / whole, least, 1);
    moving += clampDouble(want - moving, -dt / 0.2, dt / 0.15);
    final paced = _turning ? 1.5 * stride * moving : speed;
    phase +=
        steps *
        dt *
        paced /
        math.max<double>(stride * math.max<double>(moving, 0.15), 0.1);
    phase -= 12 * (phase / 12).floorToDouble();
    final clips = v.clips;
    _lean = 0;
    for (var i = 0; i < clips.length; i++) {
      final c = clips[i], at = phase + (c.turned ? -c.middle : c.middle);
      _lean += weights[i] * c.lean * moving;
      final part = at - c.cycles * (at / c.cycles).floorToDouble();
      times[i] = (c.turned ? c.cycles - part : part) * c.cycle;
    }
  }

  /// The feet stay where they are until the trunk turned too far. Then they
  /// come after it with small steps.
  void _stand(double dt) {
    final off = _offset;
    if (off.abs() > values.stand) _turning = true;
    if (!_turning) return;
    final step = math.min(off.abs(), math.max(4.5, off.abs() * 7) * dt);
    hips = wrapAngle(hips - off.sign * step);
    if (off.abs() - step < 0.08) _turning = false;
  }

  /// Sets the weights for [speed] and returns the way of one cycle.
  double _spread(double speed) {
    final clips = values.clips;
    var stride = 0.0;
    for (var side = 0; side < 2; side++) {
      final share = side == 0 ? 1 - back : back;
      // The clips of a direction stand in the order of their speeds.
      var below = -1, above = -1;
      for (var i = 0; i < clips.length; i++) {
        if (clips[i].back != (side == 1)) continue;
        weights[i] = 0;
        if (clips[i].at <= speed) below = i;
        if (above < 0 && clips[i].at > speed) above = i;
      }
      if (below < 0) below = above;
      if (above < 0) above = below;
      if (below < 0) continue;
      final a = clips[below], b = clips[above];
      final k = above == below ? 0.0 : (speed - a.at) / (b.at - a.at);
      weights[below] += share * (1 - k);
      weights[above] += share * k;
      stride += share * (a.stride * (1 - k) + b.stride * k);
    }
    return stride;
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([hips, trunk, phase, moving, back, _pace, _lean])
    ..boolean(_backwards)
    ..boolean(_turning)
    ..doubles([...weights, ...times]);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    hips = d[0];
    trunk = d[1];
    phase = d[2];
    moving = d[3];
    back = d[4];
    _pace = d[5];
    _lean = d[6];
    _backwards = r.boolean();
    _turning = r.boolean();
    final all = r.doubles(), n = weights.length;
    weights.setRange(0, n, all);
    times.setRange(0, n, all, n);
  }
}
