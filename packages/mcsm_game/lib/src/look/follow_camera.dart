// A camera behind a walking character that the player turns. It looks over the
// shoulder, goes over from one view to the next and stays out of walls.
import 'dart:math' as math;
import 'dart:typed_data';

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

  /// As [to], by [down] and [up] a second at most.
  void within(double goal, double seconds, double dt, double down, double up) {
    final was = value;
    to(goal, seconds, dt);
    speed = clampDouble(speed, -down, up);
    value = clampDouble(value, was - down * dt, was + up * dt);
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

  /// Whether something is on the way from a to b that stops no camera and that
  /// the game can veil, such as a tree.
  bool veiled(double ax, double ay, double az, double bx, double by, double bz);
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
  @override
  bool veiled(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => false;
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
    this.waits = 0.5,
    this.nearer = 4,
    this.farther = 2,
    this.near = 1.8,
    this.clip = 0,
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
  /// seconds for which there has to be room before.
  final double back, waits;

  /// The most metres in a second by which the camera comes nearer and goes
  /// farther away.
  final double nearer, farther;

  /// The least distance to the character's head. With less room behind the camera
  /// goes up.
  final double near;

  /// The distance from the camera at which the frame begins. What is nearer does
  /// not show.
  final double clip;

  /// The least height over the character's ground.
  final double ground;

  /// The distance in front of the character of the place that keeps its place
  /// in the frame while the camera rises.
  final double look;
}

/// The camera. [turn] it by the player's input and [update] it in each frame
/// after the character's step. Yaw 0 looks along +z and a positive pitch looks
/// down.
///
/// A wall behind the character first lets it go around, to the other side or
/// higher, and only then nearer. What only covers the view, such as leaves, never
/// brings it nearer.
final class FollowCamera {
  FollowCamera([this.values = const FollowValues()]);
  final FollowValues values;

  /// The player's look. The middle of the frame shows this way.
  double yaw = 0, pitch = 0;

  /// How much farther down the camera looks than the player, by the view. It goes
  /// up around the character by that angle.
  double dips = 0;

  final _distance = Eased(4), _height = Eased(2), _aside = Eased(1);
  final _x = Eased(0), _y = Eased(0), _z = Eased(0);

  /// The ways to go around something: over which shoulder, how far to that side
  /// against the view's own way, and how much higher or lower.
  static const _ups = [0.0, -1.1, 1.2, 2.6];
  static const _ways = 16;
  static double _sideOf(int way) => way & 1 == 0 ? 1 : -1;
  static double _signOf(double aside) => aside < 0 ? -1 : 1;
  static bool _isWide(int way) => way & 2 != 0;
  static double _upOf(int way) => _ups[way >> 2];

  /// How bad each way is, the metres of room behind the character on it, the one
  /// that the camera takes and the next one whose
  /// room it looks at.
  final _bad = Float64List(_ways), _rooms = Float64List(_ways);
  int _way = 0, _asks = 0;

  /// The side of the view, 1 for the right shoulder.
  double _own = 1;

  /// The seconds for which another way was better, and since the last change.
  double _wants = 0, _since = 9;

  /// The way of now, which goes over to the one of [_way]: metres to the right
  /// side and up. And the metres back from over the head.
  final _side = Eased(1), _up = Eased(0), _back = Eased(4);

  /// The way up over a character that is too near.
  final _over = Eased(0);

  /// The seconds since a wall kept the camera from going back.
  double _calm = 0;

  /// The seconds for which there has been no room for the least distance, and
  /// those that the camera lets pass.
  double _tight = 0;
  static const _moment = 0.45;

  /// The most seconds for which it goes around something without coming nearer.
  static const _passes = 0.8;

  /// The yaw of the last frame, and the seconds by which the camera looks ahead
  /// of its way and of its turn, the latter up to the angle [_most].
  double _was = 0;
  static const _soon = 0.35, _most = 0.6;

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
    _aside.set(aside.abs());
    _own = _signOf(aside);
    _place(px, py, pz, room, -1);
  }

  /// Goes on by [dt] seconds behind the character at [px], [py], [pz], to the
  /// view [distance] behind it, [height] over its ground and [aside] of it. The
  /// character is [over] its place in a jump. The camera then goes up by as much
  /// of it as keeps the head in the frame. It comes after a step in the time
  /// [after] in place of the usual one, and goes [back] at once. With [keeps] it
  /// stays at the side of the view.
  @pragma('vm:prefer-inline')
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
    double after = -1,
    double back = 0,
    bool keeps = false,
  }) => _update(
    dt,
    px,
    py,
    pz,
    distance,
    height,
    aside,
    room,
    over,
    after < 0 ? values.follow : after,
    back,
    keeps,
  );

  /// [update] with fixed parameters, as numbers in a call with optional ones are
  /// boxed.
  void _update(
    double dt,
    double px,
    double py,
    double pz,
    double distance,
    double height,
    double aside,
    CameraRoom room,
    double over,
    double time,
    double back,
    bool keeps,
  ) {
    final v = values;
    _x.to(px, time, dt);
    _y.to(py, math.min(time, v.follow) * 2, dt);
    _z.to(pz, time, dt);
    _distance.within(distance, v.change, dt, v.nearer, v.farther);
    _height.within(height, v.change, dt, v.nearer, v.farther);
    _aside.to(aside.abs(), v.change, dt);
    if (_own != _signOf(aside)) {
      // The view goes over to the other shoulder.
      _own = -_own;
      _way ^= 1;
      _pace = _around;
    }
    _place(px, py, pz, room, dt, keeps: keeps);
    if (over > 0) _keepHead(px, py, pz, over, room);
    if (back > 0) _goBack(back, room);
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
    final flat = _root(dx * dx + dz * dz);
    final edge = y + flat * libm.tan(v.half - tilt);
    // It begins softly before the head is at the edge.
    const soft = 0.2;
    final out = py + v.crown + over - edge + soft / 2;
    if (out <= -soft) return;
    final need = out >= soft ? out : (out + soft) * (out + soft) / (4 * soft);
    final up = math.min(need, over);
    y += up * room.free(x, y, z, x, y + up, z);
  }

  /// The place of a view without walls and its pitch, as [_aim] finds them.
  double _tx = 0, _ty = 0, _tz = 0, _tilt = 0;

  /// Finds the place of the view [side] metres to the right of the character's
  /// ground at the smoothed place and [up] metres higher than usual.
  void _aim(double side, double up) {
    final v = values, d = _distance.value;
    // The view's height counts at the pitch of rest. A camera above the usual
    // height looks down by so much that the place in front of the character
    // keeps its place in the frame.
    final pivot = v.head + 0.19;
    final rise =
        (_height.value + up - pivot - d * libm.sin(v.rest)) /
        (1 + d / (d + v.look));
    final look = math.min(pitch + dips, math.max(v.down, pitch));
    _tilt = look + v.rest + libm.atan2(rise, d + v.look);
    final s = libm.sin(yaw), c = libm.cos(yaw), flat = libm.cos(_tilt);
    final hx = _x.value, hy = _y.value + v.head, hz = _z.value;
    _tx = hx - c * side - s * flat * d;
    _ty = _y.value + pivot + rise + libm.sin(_tilt) * d;
    _tz = hz + s * side - c * flat * d;
    final floor = _y.value + v.ground;
    if (_ty >= floor) return;
    // A look up goes along the ground and comes nearer.
    final k = clampDouble(
      (hy - floor) / math.max<double>(hy - _ty, 1e-6),
      0,
      1,
    );
    _tx = hx + (_tx - hx) * k;
    _ty = hy + (_ty - hy) * k;
    _tz = hz + (_tz - hz) * k;
  }

  /// The turn and the step of the camera until soon.
  double _turnSoon = 0, _goX = 0, _goZ = 0;

  /// The share of the way from [qx], [qy], [qz] to the place of [_aim] that is
  /// free now and soon, with the [steps] between the two.
  double _room(
    double px,
    double pz,
    double qx,
    double qy,
    double qz,
    CameraRoom room,
    int steps,
  ) {
    var least = room.free(qx, qy, qz, _tx, _ty, _tz);
    if (_turnSoon == 0 && _goX == 0 && _goZ == 0) return least;
    final ox = _tx - px, oz = _tz - pz;
    for (var i = 1; i <= steps && least > 0; i++) {
      final k = i / steps, a = _turnSoon * k;
      final cs = libm.cos(a), sn = libm.sin(a);
      final nx = px + ox * cs + oz * sn + _goX * k;
      final nz = pz + oz * cs - ox * sn + _goZ * k;
      least = math.min(least, room.free(qx, qy, qz, nx, _ty, nz));
    }
    return least;
  }

  /// The metres to the right side on the way [way].
  double _sideAt(int way) {
    final a = _aside.value;
    final wide = _isWide(way) ? math.max(a, 0.4 * _distance.value) : a;
    return _sideOf(way) * wide;
  }

  /// Finds how bad the way [way] is for a character at [px], [py], [pz].
  void _judge(int way, double px, double py, double pz, CameraRoom room) {
    final v = values, up = _upOf(way), ey = py + v.head;
    if (up < 0 && _height.value + up < _lowest) {
      _bad[way] = 9;
      return;
    }
    var bad = 0.18 * up.abs() + (_isWide(way) ? 0.2 : 0.0);
    if (_sideOf(way) != _own) bad += 0.25;
    var qy = ey;
    if (up > 0) {
      final high = room.free(px, ey, pz, px, ey + up, pz);
      qy = ey + up * high;
      if (high < 1) bad += 1 - high;
    }
    _aim(_sideAt(way), up);
    final k = _room(px, pz, px, qy, pz, room, 1);
    final cx = px + (_tx - px) * k, cy = qy + (_ty - qy) * k;
    final cz = pz + (_tz - pz) * k;
    final dx = cx - px, dy = cy - ey, dz = cz - pz;
    final d = _root(dx * dx + dy * dy + dz * dz);
    bad += 2 * (1 - k) + 2 * math.max<double>(0.0, v.near + 0.4 - d);
    if (up > 0 && room.free(px, ey, pz, cx, cy, cz) < 0.98) bad += 1;
    // What is nearer than the frame begins does not cover the view.
    final flat = libm.cos(_tilt), down = libm.sin(_tilt);
    final fx = libm.sin(yaw) * flat, fz = libm.cos(yaw) * flat;
    final skip = math.min(v.clip, 0.7 * d) / math.max<double>(d, 1e-6);
    final ox = cx + (px - cx) * skip, oy = cy + (ey - cy) * skip;
    final oz = cz + (pz - cz) * skip;
    if (room.clear(ox, oy, oz, px, ey, pz) < 1) bad += 0.45;
    final from = v.clip, to = math.max(v.clip + 0.2, _at);
    if (room.clear(
          cx + fx * from,
          cy - down * from,
          cz + fz * from,
          cx + fx * to,
          cy - down * to,
          cz + fz * to,
        ) <
        1) {
      bad += 0.3;
    }
    _bad[way] = bad + _veils(ox, oy, oz, px, ey, pz, room);
    final gx = _tx - px, gy = _ty - qy, gz = _tz - pz;
    _rooms[way] = k * _root(gx * gx + gy * gy + gz * gz);
  }

  /// How bad the things with a veil are that are before the view from [cx], [cy],
  /// [cz]: before the character, before what [watch] has and in the middle of the
  /// frame. The other side is worth it for each of them.
  double _veils(
    double cx,
    double cy,
    double cz,
    double px,
    double ey,
    double pz,
    CameraRoom room,
  ) {
    var bad = 0.0;
    if (room.veiled(cx, cy, cz, px, ey, pz) ||
        room.veiled(cx, cy, cz, px, ey - 0.7, pz)) {
      bad += 0.45;
    }
    if (_watches && room.veiled(cx, cy, cz, _wx, _wy, _wz)) bad += 0.45;
    if (bad > 0) return bad;
    final flat = libm.cos(_tilt) * _middle, to = cy - libm.sin(_tilt) * _middle;
    final ax = cx + libm.sin(yaw) * flat, az = cz + libm.cos(yaw) * flat;
    return room.veiled(cx, cy, cz, ax, to, az) ? 0.45 : 0;
  }

  /// The metres of the middle of the frame that have to be free.
  static const _middle = 5.0;

  /// The place that the player has to see beside the character.
  bool _watches = false;
  double _wx = 0, _wy = 0, _wz = 0;

  /// Lets the camera keep the way to [x], [y], [z] free too, until [rest].
  void watch(double x, double y, double z) {
    _watches = true;
    _wx = x;
    _wy = y;
    _wz = z;
  }

  void rest() => _watches = false;

  /// The least height of a way that goes lower, and the metres before the camera
  /// in which a leaf covers much of the frame.
  static const _lowest = 1.9, _at = 2.5;

  /// Whether the camera may take the way [w], which is one of the side of the
  /// view alone if it [keeps] there.
  bool _may(int w, bool keeps) => !keeps || _sideOf(w) == _own && !_isWide(w);

  /// Chooses the way around what is behind the character.
  void _choose(
    double dt,
    double px,
    double py,
    double pz,
    CameraRoom room, {
    required bool keeps,
  }) {
    final all = dt < 0;
    // Before a change it looks at all of them within three frames.
    final asks = all ? _ways : (_wants > 0 ? 6 : 2);
    for (var i = 0; i < asks; i++) {
      _judge(_asks, px, py, pz, room);
      _asks = (_asks + 1) % _ways;
    }
    if (!all) _judge(_way, px, py, pz, room);
    var best = _way;
    for (var i = 0; i < _ways; i++) {
      if (_may(i, keeps) && (_bad[i] < _bad[best] || !_may(best, keeps))) {
        best = i;
      }
    }
    _since += dt;
    if (all || !_may(_way, keeps)) {
      if (best != _way) _since = 0;
      _way = best;
      _wants = 0;
      return;
    }
    final gain = _bad[_way] - _bad[best];
    if (gain < 0.15) {
      _wants = 0;
      return;
    }
    _wants += dt;
    // A wall lets it go soon. For a veil and the way back it has time.
    final hurry = gain > 0.5 && _rooms[_way] < 0.9 * _distance.value;
    if (_wants < (hurry ? 0.06 : 0.7) || _since < (hurry ? 0.5 : 2.0)) return;
    _way = best;
    _pace = hurry ? _around : _slow;
    _wants = _since = 0;
  }

  /// Sets the place of this frame. A negative [dt] is a cut.
  void _place(
    double px,
    double py,
    double pz,
    CameraRoom room,
    double dt, {
    bool keeps = false,
  }) {
    final v = values, cuts = dt < 0;
    _turnSoon = cuts
        ? 0
        : clampDouble(_wrap(yaw - _was) / dt * _soon, -_most, _most);
    _goX = _x.speed * _soon;
    _goZ = _z.speed * _soon;
    if (_turnSoon.abs() < 0.02) _turnSoon = 0;
    if (_goX * _goX + _goZ * _goZ < 0.01) _goX = _goZ = 0;
    _was = yaw;
    _choose(dt, px, py, pz, room, keeps: keeps);
    final side = _sideAt(_way), up = _upOf(_way);
    if (cuts) {
      _side.set(side);
      _up.set(up);
    } else {
      _side.within(side, _pace, dt, v.nearer, v.nearer);
      _up.within(up, _pace, dt, v.farther, v.nearer);
    }
    _aim(_side.value, _up.value);
    tilt = _tilt;
    // The way back begins over the head, the character itself, which no smoothing
    // takes into a wall.
    final ey = py + v.head, high = _up.value;
    final qy = high > 0.01
        ? ey + high * room.free(px, ey, pz, px, ey + high, pz)
        : ey;
    final dx = _tx - px, dy = _ty - qy, dz = _tz - pz;
    final far = math.max(_root(dx * dx + dy * dy + dz * dz), 1e-6);
    if (cuts) {
      _back.set(far * _room(px, pz, px, qy, pz, room, 1));
      _calm = 0;
    } else {
      var goal = far * _room(px, pz, px, qy, pz, room, 3);
      // Its own way can be shorter, as for a look up from the ground.
      if (_back.value > far) _back.set(far);
      // On its way around something only the room at the end of that way counts.
      final goes =
          _since < _passes &&
          (_side.value - side).abs() + (_up.value - up).abs() > 0.15;
      if (goes) goal = math.max(goal, math.min(far, _rooms[_way]));
      // A wall right behind that is there for a moment does not count either.
      final least = math.min(v.near, far);
      _tight = goal < least ? _tight + dt : 0;
      if (_tight < _moment) goal = math.max(goal, least);
      _calm = goal < _back.value + 0.01 && goal < far - 0.01 ? 0 : _calm + dt;
      if (goal < _back.value) {
        // From far away the same way changes less in the frame.
        final fast = math.max(v.nearer, _haste * _back.value);
        _back.within(goal, _yields, dt, fast, v.farther);
      } else if (_calm > v.waits ||
          goal > far - 0.01 && _back.value > far - 0.3) {
        _back.within(goal, v.back, dt, v.nearer, v.farther);
      } else if (_back.value < least) {
        _back.within(least, _yields, dt, v.nearer, v.farther);
      } else {
        _back.speed = 0;
      }
    }
    final k = math.min(1.0, _back.value / far);
    x = px + dx * k;
    y = qy + dy * k;
    z = pz + dz * k;
    lift = high;
    _slips(px, ey, pz, room, dt);
    _rise(px, ey, pz, room, dt);
    // The head stays in the frame, and the trunk without an aim.
    final s = libm.sin(yaw), c = libm.cos(yaw);
    final ahead = math.max((px - x) * s + (pz - z) * c, 0.05);
    var low = libm.atan2(y - ey, ahead) + _edge;
    if (!keeps) low = math.max(low, libm.atan2(y - py - _hips, ahead));
    if (low - v.half > tilt) tilt = math.min(low - v.half, _steep);
  }

  /// Goes past a thing that is right before the lens, which would cover the frame
  /// for a moment as the camera turns between trunks.
  void _slips(double px, double ey, double pz, CameraRoom room, double dt) {
    final dx = px - x, dy = ey - y, dz = pz - z;
    final d = _root(dx * dx + dy * dy + dz * dz);
    final flat = libm.cos(tilt) * _lens, down = libm.sin(tilt) * _lens;
    final fx = libm.sin(yaw) * flat, fz = libm.cos(yaw) * flat;
    final most = d - values.near;
    var goal = 0.0;
    for (var i = 0; i <= 6 && i * 0.25 <= most; i++) {
      final k = i * 0.25 / d;
      final cx = x + dx * k, cy = y + dy * k, cz = z + dz * k;
      if (room.free(cx, cy, cz, cx + fx, cy - down, cz + fz) < 1) continue;
      goal = i * 0.25;
      break;
    }
    dt < 0
        ? _slip.set(goal)
        : _slip.within(goal, goal > _slip.value ? 0.05 : 1, dt, 0.8, 30);
    if (_slip.value < 1e-3) return;
    final k = math.min(_slip.value, math.max(0.0, most)) / d;
    x += dx * k;
    y += dy * k;
    z += dz * k;
  }

  /// The way past a thing before the lens, and the metres before it that are to
  /// be free.
  final _slip = Eased(0);
  static const _lens = 0.7;

  /// Goes up where the camera is too near to the head.
  void _rise(double px, double ey, double pz, CameraRoom room, double dt) {
    final n = values.near, dx = x - px, dz = z - pz, high = y - ey;
    final need = _root(math.max<double>(0.0, n * n - dx * dx - dz * dz)) - high;
    // It begins softly.
    const soft = 0.4;
    final part = math.max(0.0, need + soft);
    final by = need > soft ? need : part * part / 4 / soft;
    final to = by > 0.01 ? by * room.free(px, y, pz, px, y + by, pz) : 0.0;
    dt < 0
        ? _over.set(to)
        : _over.within(to, _yields, dt, values.farther, values.nearer);
    y += _over.value;
    lift += _over.value;
    final dy = y - ey;
    away = _root(dx * dx + dy * dy + dz * dz);
  }

  /// The time in which the camera goes around a wall, the one for another side
  /// without a hurry and the one in which it comes before a wall.
  static const _around = 0.3, _slow = 1.0, _yields = 0.26;

  /// The share of its distance by which it can come nearer in a second.
  static const _haste = 1.2;

  /// The time of the change of now.
  double _pace = _around;

  /// The angle that keeps the head from the edge of the frame, and the steepest
  /// look down for it.
  static const _edge = 0.07, _steep = 1.25;

  /// The height of the lowest part of the character that the frame keeps.
  static const _hips = 0.9;

  @pragma('vm:prefer-inline')
  // alloc: one instruction in the compiled code, no box
  static double _root(double v) => math.sqrt(v);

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
    _distance, _height, _aside, _x, _y, _z, _side, _up, _back, _over, _slip, //
  ];

  void snapWrite(SnapWriter w) {
    w
      ..f64(yaw)
      ..f64(pitch)
      // The place counts until the next update.
      ..doubles([
        x,
        y,
        z,
        tilt,
        away,
        lift,
        _was,
        _calm,
        _wants,
        _since,
        _tight, _own, _pace, //
      ])
      ..doubles(_bad)
      ..doubles(_rooms)
      ..uint(_way)
      ..uint(_asks);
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
    _calm = d[7];
    _wants = d[8];
    _since = d[9];
    _tight = d[10];
    _own = d[11];
    _pace = d[12];
    _bad.setAll(0, r.doubles());
    _rooms.setAll(0, r.doubles());
    _way = r.uint();
    _asks = r.uint();
    for (final e in _all) {
      e.snapRead(r);
    }
  }
}
