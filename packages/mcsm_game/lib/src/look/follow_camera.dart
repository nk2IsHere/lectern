// A camera behind a walking character that the player turns. It looks over the
// shoulder, goes over from one view to the next and stays out of walls.
import 'dart:math' as math;

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../util/math3d.dart' show Quat;

/// A value that goes to its goal without a jerk and comes to rest there.
final class Eased {
  Eased(this.value);
  double value, speed = 0;

  /// Goes on by [dt] seconds. It is most of the way to [goal] after [seconds].
  void to(double goal, double seconds, double dt) {
    if (seconds <= 0) return set(goal);
    // A spring at the edge of swinging, with a close fraction for the
    // exponential, so that each frame rate takes the same way.
    final k = 2 / seconds, x = k * dt;
    final e = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x);
    final off = value - goal, t = (speed + k * off) * dt;
    speed = (speed - k * t) * e;
    value = goal + (off + t) * e;
  }

  void set(double goal) {
    value = goal;
    speed = 0;
  }

  void snapWrite(SnapWriter w) => w
    ..f64(value)
    ..f64(speed);

  void snapRead(SnapReader r) {
    value = r.f64();
    speed = r.f64();
  }
}

/// The free way for a camera in a place.
abstract interface class CameraRoom {
  /// Returns the share of the way from a to b that a camera can go, 0 to 1.
  double free(double ax, double ay, double az, double bx, double by, double bz);

  /// Returns the share of the way from a to b up to something that covers the
  /// view and through which a camera can go, such as leaves, or 1.
  double clear(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  );
}

/// A room without walls.
final class OpenRoom implements CameraRoom {
  const OpenRoom();
  @override
  double free(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => 1;
  @override
  double clear(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => 1;
}

/// The fixed values of a [FollowCamera], lengths in the game's units, times
/// in seconds and angles in radians.
final class FollowValues {
  const FollowValues({
    this.head = 1.62,
    this.rest = 0.114,
    this.up = -0.6,
    this.down = 0.95,
    this.change = 0.4,
    this.follow = 0.08,
    this.back = 0.45,
    this.yields = 0.18,
    this.near = 0.9,
    this.ground = 0.35,
    this.look = 9,
    this.crown = 1.95,
    this.half = math.pi / 8,
  });

  /// The height of the character's head, from which the way to the camera is
  /// tested.
  final double head;

  /// The height of the top of the head, and half of the angle that the frame
  /// shows from its top to its bottom.
  final double crown, half;

  /// The pitch for which the heights of the views count.
  final double rest;

  /// The highest look up and down.
  final double up, down;

  /// The time of the change from one view to another.
  final double change;

  /// The time in which the camera comes after a step of the character.
  final double follow;

  /// The time in which the camera goes back behind a wall that ended, and the
  /// one in which it goes before something that covers the view.
  final double back, yields;

  /// The least distance to the character's head. With less room behind the
  /// camera goes up over the character and looks down.
  final double near;

  /// The least height over the character's ground.
  final double ground;

  /// The distance in front of the character of the place that keeps its place
  /// in the frame while the camera rises.
  final double look;
}

/// The camera. [turn] it by the player's input and [update] it in each frame
/// after the character's step. Yaw 0 looks along +z and a positive pitch looks
/// down.
final class FollowCamera {
  FollowCamera([this.values = const FollowValues()]);
  final FollowValues values;

  /// The player's look. The middle of the frame shows this way.
  double yaw = 0, pitch = 0;

  final _distance = Eased(4), _height = Eased(2), _aside = Eased(1);
  final _x = Eased(0), _y = Eased(0), _z = Eased(0);

  /// The share of the way from the character that is free of walls, and the one
  /// without anything that covers the view.
  final _free = Eased(1), _clear = Eased(1);

  /// The yaw of the last frame, and the seconds by which the camera looks ahead
  /// of its way and of its turn, the latter up to the angle [_most].
  double _was = 0;
  static const _soon = 0.18, _most = 0.45;

  /// The place and the pitch of the camera in this frame. Its yaw is [yaw].
  double x = 0, y = 0, z = 0, tilt = 0;

  /// The distance from the character's head to the camera, and how far the
  /// camera went up for want of room behind.
  double away = 0, lift = 0;

  Quat get rotation => Quat.fromEuler(tilt, yaw, 0);

  void turn(double byYaw, double byPitch) {
    yaw = _wrap(yaw + byYaw);
    pitch = clampDouble(pitch + byPitch, values.up, values.down);
  }

  /// Takes its place at once, as at a cut.
  void cut(
    double px,
    double py,
    double pz, {
    required double distance,
    required double height,
    required double aside,
    CameraRoom room = const OpenRoom(),
  }) {
    _x.set(px);
    _y.set(py);
    _z.set(pz);
    _distance.set(distance);
    _height.set(height);
    _aside.set(aside);
    _place(px, py, pz, room, -1);
  }

  /// Goes on by [dt] seconds behind the character at [px], [py], [pz], to the
  /// view [distance] behind it, [height] over its ground and [aside] of it. The
  /// character is [over] its place in a jump. The camera then goes up by as much
  /// of it as keeps the head in the frame. It comes after a step in the time
  /// [after] in place of the usual one, and goes [back] at once. For a character
  /// that lies on the ground by the share [low], it looks down by [lowTilt] more
  /// and goes back by [lowBack] or more, so that the body stays in the frame.
  void update(
    double dt,
    double px,
    double py,
    double pz,
    double distance,
    double height,
    double aside,
    CameraRoom room, {
    double over = 0,
    double? after,
    double back = 0,
    double low = 0,
    double lowTilt = 0.15,
    double lowBack = 0.7,
  }) {
    final v = values, time = after ?? v.follow;
    _x.to(px, time, dt);
    _y.to(py, math.min(time, v.follow) * 2, dt);
    _z.to(pz, time, dt);
    _distance.to(distance, v.change, dt);
    _height.to(height, v.change, dt);
    _aside.to(aside, v.change, dt);
    _place(px, py, pz, room, dt);
    if (over > 0) _keepHead(px, py, pz, over, room);
    if (back > 0) _goBack(back, room);
    if (low > 0) _keepLow(px, py, pz, low, lowTilt, lowBack, room);
  }

  /// Keeps a character in the frame that lies on the ground, by the share [low].
  /// The camera looks down by [down] more and goes back by [back] at least, and
  /// farther if the body needs that.
  void _keepLow(
    double px,
    double py,
    double pz,
    double low,
    double down,
    double back,
    CameraRoom room,
  ) {
    const wide = 1.1, edge = 0.02;
    final v = values, to = tilt + down;
    final s = libm.sin(yaw), c = libm.cos(yaw);
    final dx = px - x, dz = pz - z;
    final ahead = dx * s + dz * c, aside = (dx * c - dz * s).abs();
    // The way down to the lower edge of the frame, and to its sides of 16 to 9.
    final deep = math.max(0.05, libm.tan(to + v.half - edge));
    final side = libm.tan(v.half) * 16 / 9 - edge;
    final need = math.max(
      math.max(0.0, y - py) / deep + wide - ahead,
      (aside + wide) / side - ahead,
    );
    _goBack(math.max(back, need) * low, room);
    tilt += down * low;
  }

  void _goBack(double by, CameraRoom room) {
    final dx = -libm.sin(yaw) * by, dz = -libm.cos(yaw) * by;
    final share = room.free(x, y, z, x + dx, y, z + dz);
    x += dx * share;
    z += dz * share;
  }

  void _keepHead(
    double px,
    double py,
    double pz,
    double over,
    CameraRoom room,
  ) {
    final v = values, dx = x - px, dz = z - pz;
    final flat = math.sqrt(dx * dx + dz * dz);
    final edge = y + flat * libm.tan(v.half - tilt);
    // It begins softly before the head is at the edge.
    const soft = 0.2;
    final out = py + v.crown + over - edge + soft / 2;
    if (out <= -soft) return;
    final need = out >= soft ? out : (out + soft) * (out + soft) / (4 * soft);
    final up = math.min(need, over);
    y += up * room.free(x, y, z, x, y + up, z);
  }

  /// Sets the place of this frame. A negative [dt] is a cut.
  void _place(double px, double py, double pz, CameraRoom room, double dt) {
    final v = values, d = _distance.value;
    // The view's height counts at the pitch of rest. A camera above the usual
    // height looks down by so much that the place in front of the character
    // keeps its place in the frame.
    final pivot = v.head + 0.19;
    final rise =
        (_height.value - pivot - d * libm.sin(v.rest)) / (1 + d / (d + v.look));
    tilt = pitch + v.rest + libm.atan2(rise, d + v.look);
    final s = libm.sin(yaw), c = libm.cos(yaw), flat = libm.cos(tilt);
    // Its own way back, with the shoulder to the right.
    final bx = -s * flat, by = libm.sin(tilt), bz = -c * flat;
    final sx = -c * _aside.value, sz = s * _aside.value;
    final hx = _x.value, hy = _y.value + v.head, hz = _z.value;
    final top = _y.value + pivot + rise;
    var tx = hx + sx + bx * d;
    var ty = top + by * d;
    var tz = hz + sz + bz * d;
    final floor = _y.value + v.ground;
    if (ty < floor) {
      // A look up goes along the ground and comes nearer.
      final k = clampDouble((hy - floor) / math.max(hy - ty, 1e-6), 0, 1);
      tx = hx + (tx - hx) * k;
      ty = hy + (ty - hy) * k;
      tz = hz + (tz - hz) * k;
    }
    // The character itself is the start, which no smoothing takes into a wall.
    final share = room.free(px, py + v.head, pz, tx, ty, tz);
    if (dt < 0) {
      _free.set(share);
    } else if (share < _free.value) {
      // Behind an edge that comes between, it can glide before it. In a wall it
      // cannot.
      _free.to(share, v.yields / 2, dt);
      final k = _free.value, cx = px + (tx - px) * k, cz = pz + (tz - pz) * k;
      final cy = py + v.head + (ty - py - v.head) * k;
      if (room.free(cx, cy, cz, cx, cy + 0.05, cz) == 0) _free.set(share);
    } else {
      _free.to(share, v.back, dt);
    }
    // It can be in leaves for a moment, thus it goes before them softly.
    var clear = room.clear(px, py + v.head, pz, tx, ty, tz);
    if (dt < 0) {
      _clear.set(clear);
    } else {
      // A wall to which it turns or goes now stops it softly too, before it is
      // there.
      final by = _wrap(yaw - _was) / dt * _soon;
      final gx = _x.speed * _soon, gz = _z.speed * _soon;
      if (by.abs() > 0.02 || gx * gx + gz * gz > 0.01) {
        final a = clampDouble(by, -_most, _most);
        final cs = libm.cos(a), sn = libm.sin(a);
        final ox = tx - px, oz = tz - pz;
        final nx = px + ox * cs + oz * sn + gx;
        final nz = pz + oz * cs - ox * sn + gz;
        clear = math.min(clear, room.free(px, py + v.head, pz, nx, ty, nz));
      }
      _clear.to(clear, clear < _clear.value ? v.yields : v.back, dt);
    }
    _was = yaw;
    final wx = tx - px, wy = ty - py - v.head, wz = tz - pz;
    final k = math.min(_free.value, clampDouble(_clear.value, 0, 1));
    x = px + wx * k;
    y = py + v.head + wy * k;
    z = pz + wz * k;
    away = math.sqrt(wx * wx + wy * wy + wz * wz) * k;
    lift = 0;
    if (away >= v.near) return;
    // Up to the least distance, as far as the room over the head goes.
    final back = (wx * wx + wz * wz) * k * k;
    final up = math.sqrt(math.max(0, v.near * v.near - back)) - wy * k;
    if (up <= 0) return;
    lift = up * room.free(x, y, z, x, y + up, z);
    y += lift;
    // The same place before the character stays in the frame.
    tilt += libm.atan2(lift, v.look / 2);
    final rises = wy * k + lift;
    away = math.sqrt(back + rises * rises);
  }

  static double _wrap(double a) {
    const turn = 2 * math.pi;
    if (a > math.pi) return a - turn * ((a + math.pi) / turn).floorToDouble();
    if (a < -math.pi) {
      return a + turn * ((math.pi - a) / turn).floorToDouble();
    }
    return a;
  }

  // alloc-cold: a snapshot
  List<Eased> get _all => [
    _distance, _height, _aside, _x, _y, _z, _free, _clear, //
  ];

  void snapWrite(SnapWriter w) {
    w
      ..f64(yaw)
      ..f64(pitch)
      // The place counts until the next update.
      ..doubles([x, y, z, tilt, away, lift, _was]);
    for (final e in _all) {
      e.snapWrite(w);
    }
  }

  void snapRead(SnapReader r) {
    yaw = r.f64();
    pitch = r.f64();
    final d = r.doubles();
    x = d[0];
    y = d[1];
    z = d[2];
    tilt = d[3];
    away = d[4];
    lift = d[5];
    _was = d[6];
    for (final e in _all) {
      e.snapRead(r);
    }
  }
}
