import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';

/// Eases a character over to a pose that the game takes in one frame without a
/// cut. It is the option Smooth Transitions of the mod Original Game Fixes.
///
/// It changes only the pose that a frame shows. The caller gives the session's
/// pose of each character in each frame and shows [out] instead while [ease]
/// returns true. A pose changes in one frame when a joint leaves its motion by
/// more than [leap] while the engine switches something of the character. The
/// old pose then fades out over [time]. A place that changes by [farthest] or
/// more is left as it is.
final class PoseEaser {
  /// The distances are in metres and the times in seconds.
  static const leap = 0.08, farthest = 0.5, time = 0.2;

  /// The cosine of half of the largest turn of a character that is eased, 120
  /// degrees. Season One's exchanges turn a character by 90 degrees at once
  /// (docs/quirks/Q-ep108-spleef-entrance-snap.md).
  static final double _halfTurn = math.cos(math.pi / 3);

  /// The frames that a character is shown before its pose can be eased.
  static const _known = 3;

  /// The pose to show after [ease] returned true, seven floats for each joint.
  Float32List get out => _out;
  var _out = Float32List(0);

  /// The poses that were eased so far. [onStart] gets the character of each
  /// one and the way in metres that its fastest joint would jump, for tests and
  /// tools.
  int eased = 0;
  void Function(int id, double leap)? onStart;

  final _rows = <_Row?>[];
  final _parents = Map<SkeletonData, Int16List>.identity();

  /// The new pose, the old one and the one to show while they are worked on.
  var _new = Float64List(0), _old = Float64List(0), _mix = Float64List(0);
  final _place = Float64List(7);
  final _root = Float64List(7), _was = Float64List(7), _now = Float64List(7);
  int _frame = 0;
  double _dt = 0;
  bool _calm = false;

  /// Whether the last call of [ease] returned false for a character that the
  /// frame before showed eased.
  bool get ended => _ended;
  bool _ended = false;

  /// Starts a frame that is [dt] seconds after the last one. Nothing is eased
  /// in a frame with [cut], and what was eased before ends.
  void begin(double dt, {required bool cut}) {
    _frame++;
    _dt = dt;
    _calm = !cut;
  }

  /// Takes the pose of the character [id] in this frame. The joints of
  /// [skeleton] are in [data] from float [at] on, in the space of the
  /// character's place. [place] has its position and its quaternion. [owner]
  /// is the object that has [id]. Returns true when the frame shows [out]
  /// instead.
  bool ease(
    int id,
    Object owner,
    SkeletonData skeleton,
    Float32List data,
    int at,
    Float64List place,
    bool Function() switched,
  ) {
    _ended = false;
    final n = skeleton.joints.length;
    final parents = _parents[skeleton] ??= _parentsOf(skeleton);
    if (n == 0 || parents.isEmpty) return false;
    while (_rows.length <= id) {
      _rows.add(null);
    }
    var row = _rows[id];
    if (row == null || !identical(row.owner, owner) || row.n != n) {
      row = _rows[id] = _Row(owner, n);
    }
    if (row.seen != _frame - 1 || !_calm) {
      row
        ..known = 0
        ..left = 0;
    }
    row.seen = _frame;
    final root = _place;
    for (var k = 0; k < 7; k++) {
      root[k] = place[k < 4 ? k + 3 : k - 4];
    }
    final leaps = row.leaps(data, at, root);
    if (_calm && row.known >= _known && leaps && switched()) {
      _start(id, row, parents, data, at, root);
    }
    row
      ..known += 1
      ..keep(root);
    final shown = row.shown;
    if (row.left <= 0) {
      for (var k = 0; k < n * 7; k++) {
        shown[k] = data[at + k];
      }
      _ended = row.eased;
      row.eased = false;
      return false;
    }
    row.left -= _dt;
    if (_out.length != n * 7) _out = _roomFor(n);
    _show(row, parents, data, at);
    for (var k = 0; k < n * 7; k++) {
      shown[k] = _out[k];
    }
    return row.eased = true;
  }

  /// Keeps the difference between the pose that the last frame showed and the
  /// new one, for each joint in the space of its parent.
  void _start(
    int id,
    _Row row,
    Int16List parents,
    Float32List data,
    int at,
    Float64List root,
  ) {
    final n = row.n, off = row.off;
    _read(data, at, n);
    for (var k = 0; k < n * 7; k++) {
      _old[k] = row.shown[k];
    }
    // The last place, moved on by the character's last step.
    final last = row.root;
    for (var k = 0; k < 4; k++) {
      _root[k] = last[k];
    }
    var far = 0.0;
    for (var k = 4; k < 7; k++) {
      _root[k] = 2 * last[k] - row.before[k];
      far += (root[k] - _root[k]) * (root[k] - _root[k]);
    }
    if (far >= farthest * farthest) return;
    for (var i = 0; i < n; i++) {
      final up = parents[i];
      if (up < 0) {
        _product(_root, 0, _old, i * 7, _was, 0);
        _between(root, 0, _was, 0, _was, 0);
        for (var k = 0; k < 7; k++) {
          _now[k] = _new[i * 7 + k];
        }
      } else {
        _between(_old, up * 7, _old, i * 7, _was, 0);
        _between(_new, up * 7, _new, i * 7, _now, 0);
      }
      // The turn from the new joint to the old one.
      final o = i * 7;
      final x = -_now[0], y = -_now[1], z = -_now[2], w = _now[3];
      final a = _was[0], b = _was[1], c = _was[2], d = _was[3];
      var qx = d * x + a * w + b * z - c * y;
      var qy = d * y - a * z + b * w + c * x;
      var qz = d * z + a * y - b * x + c * w;
      var qw = d * w - a * x - b * y - c * z;
      if (qw < 0) {
        qx = -qx;
        qy = -qy;
        qz = -qz;
        qw = -qw;
      }
      if (up < 0 && qw < _halfTurn) return;
      off
        ..[o] = qx
        ..[o + 1] = qy
        ..[o + 2] = qz
        ..[o + 3] = qw
        ..[o + 4] = _was[4] - _now[4]
        ..[o + 5] = _was[5] - _now[5]
        ..[o + 6] = _was[6] - _now[6];
    }
    row.left = time;
    eased++;
    // alloc: a number for a test or a tool, none in the player
    if (onStart case final f?) f(id, row.leap);
  }

  /// Makes [out] from the new pose and what is left of the difference.
  void _show(_Row row, Int16List parents, Float32List data, int at) {
    final n = row.n, off = row.off;
    final u = row.left > 0 ? row.left / time : 0.0;
    final s = u * u * (3 - 2 * u);
    _read(data, at, n);
    for (var i = 0; i < n; i++) {
      final up = parents[i], o = i * 7;
      if (up < 0) {
        for (var k = 0; k < 7; k++) {
          _now[k] = _new[o + k];
        }
      } else {
        _between(_new, up * 7, _new, o, _now, 0);
      }
      var x = off[o] * s, y = off[o + 1] * s, z = off[o + 2] * s;
      var w = 1 + (off[o + 3] - 1) * s;
      // alloc: math.sqrt's num parameter, a double the VM passes unboxed
      final l = math.sqrt((x * x) + (y * y) + (z * z) + (w * w));
      x /= l;
      y /= l;
      z /= l;
      w /= l;
      final a = _now[0], b = _now[1], c = _now[2], d = _now[3];
      _was
        ..[0] = w * a + x * d + y * c - z * b
        ..[1] = w * b - x * c + y * d + z * a
        ..[2] = w * c + x * b - y * a + z * d
        ..[3] = w * d - x * a - y * b - z * c
        ..[4] = _now[4] + off[o + 4] * s
        ..[5] = _now[5] + off[o + 5] * s
        ..[6] = _now[6] + off[o + 6] * s;
      if (up < 0) {
        for (var k = 0; k < 7; k++) {
          _mix[o + k] = _was[k];
        }
      } else {
        _product(_mix, up * 7, _was, 0, _mix, o);
      }
    }
    for (var k = 0; k < n * 7; k++) {
      _out[k] = _mix[k];
    }
  }

  /// Reads the [n] joints of [data] from float [at] on into [_new].
  void _read(Float32List data, int at, int n) {
    if (_new.length < n * 7) _grow(n);
    for (var k = 0; k < n * 7; k++) {
      _new[k] = data[at + k];
    }
  }

  // alloc-cold: a skeleton with more joints than any before
  void _grow(int n) {
    _new = Float64List(n * 7);
    _old = Float64List(n * 7);
    _mix = Float64List(n * 7);
  }

  // alloc-cold: a pose of another length than the last eased one
  static Float32List _roomFor(int n) => Float32List(n * 7);

  // alloc-cold: once per skeleton
  /// The parent of each joint, or an empty list for a skeleton whose joints
  /// do not come after their parents or share a name.
  static Int16List _parentsOf(SkeletonData skeleton) {
    final joints = skeleton.joints;
    if (!skeleton.uniqueNames) return Int16List(0);
    for (final (i, j) in joints.indexed) {
      if (j.parent >= i) return Int16List(0);
    }
    return Int16List.fromList([for (final j in joints) j.parent]);
  }
}

/// What the easer keeps for one character.
final class _Row {
  // alloc-cold: once per character
  _Row(this.owner, this.n)
    : shown = Float32List(n * 7),
      off = Float32List(n * 7),
      _last = Float64List(n * 3),
      _older = Float64List(n * 3);

  final Object owner;
  final int n;

  /// The joints that the last frame showed and the difference that fades.
  final Float32List shown, off;

  /// The joints in the world in the last two frames, as the session has them.
  Float64List _last, _older;

  /// The place in the last frame and in the one before.
  Float64List root = Float64List(7), before = Float64List(7);

  /// The last frame with the character and the frames in a row before it.
  int seen = -2, known = 0;

  /// Whether the last frame showed the character eased.
  bool eased = false;

  /// The way of the fastest joint in this frame beside its motion.
  double leap = 0;

  /// The seconds that are left of the fade.
  double left = 0;

  void keep(Float64List now) {
    final t = before;
    before = root;
    root = t..setRange(0, 7, now);
  }

  /// Notes the joints of this frame. Returns true when one leaves its motion
  /// by more than [PoseEaser.leap] in this frame and none did in the last one.
  bool leaps(Float32List data, int at, Float64List r) {
    final x = r[0], y = r[1], z = r[2], w = r[3];
    final a = _last, b = _older;
    var worst = 0.0, big = 0.0, was = 0.0;
    for (var i = 0, o = at + 4, p = 0; i < n; i++, o += 7, p += 3) {
      final vx = data[o], vy = data[o + 1], vz = data[o + 2];
      final tx = 2 * (y * vz - z * vy);
      final ty = 2 * (z * vx - x * vz);
      final tz = 2 * (x * vy - y * vx);
      final wx = vx + w * tx + y * tz - z * ty + r[4];
      final wy = vy + w * ty + z * tx - x * tz + r[5];
      final wz = vz + w * tz + x * ty - y * tx + r[6];
      final dx = wx - a[p], dy = wy - a[p + 1], dz = wz - a[p + 2];
      final ex = a[p] - b[p],
          ey = a[p + 1] - b[p + 1],
          ez = a[p + 2] - b[p + 2];
      final sx = dx - ex, sy = dy - ey, sz = dz - ez;
      final s = sx * sx + sy * sy + sz * sz;
      final d = dx * dx + dy * dy + dz * dz, e = ex * ex + ey * ey + ez * ez;
      if (s > worst) worst = s;
      if (d > big) big = d;
      if (e > was) was = e;
      b
        ..[p] = wx
        ..[p + 1] = wy
        ..[p + 2] = wz;
    }
    _last = b;
    _older = a;
    // alloc: math.sqrt's num parameter, a double the VM passes unboxed
    leap = math.sqrt(worst);
    return worst > PoseEaser.leap * PoseEaser.leap && was < big * 0.36;
  }
}

/// Writes the product of the transform at [i] of [a] and the one at [j] of [b]
/// to [k] of [out]. A transform has a quaternion and a translation.
void _product(
  Float64List a,
  int i,
  Float64List b,
  int j,
  Float64List out,
  int k,
) {
  final x = a[i], y = a[i + 1], z = a[i + 2], w = a[i + 3];
  final p = b[j], q = b[j + 1], r = b[j + 2], s = b[j + 3];
  final vx = b[j + 4], vy = b[j + 5], vz = b[j + 6];
  final tx = 2 * (y * vz - z * vy);
  final ty = 2 * (z * vx - x * vz);
  final tz = 2 * (x * vy - y * vx);
  final ax = a[i + 4], ay = a[i + 5], az = a[i + 6];
  out
    ..[k] = w * p + x * s + y * r - z * q
    ..[k + 1] = w * q - x * r + y * s + z * p
    ..[k + 2] = w * r + x * q - y * p + z * s
    ..[k + 3] = w * s - x * p - y * q - z * r
    ..[k + 4] = vx + w * tx + y * tz - z * ty + ax
    ..[k + 5] = vy + w * ty + z * tx - x * tz + ay
    ..[k + 6] = vz + w * tz + x * ty - y * tx + az;
}

/// Writes the transform at [j] of [b] in the space of the one at [i] of [a] to
/// [k] of [out].
void _between(
  Float64List a,
  int i,
  Float64List b,
  int j,
  Float64List out,
  int k,
) {
  final x = -a[i], y = -a[i + 1], z = -a[i + 2], w = a[i + 3];
  final p = b[j], q = b[j + 1], r = b[j + 2], s = b[j + 3];
  final vx = b[j + 4] - a[i + 4];
  final vy = b[j + 5] - a[i + 5];
  final vz = b[j + 6] - a[i + 6];
  final tx = 2 * (y * vz - z * vy);
  final ty = 2 * (z * vx - x * vz);
  final tz = 2 * (x * vy - y * vx);
  out
    ..[k] = w * p + x * s + y * r - z * q
    ..[k + 1] = w * q - x * r + y * s + z * p
    ..[k + 2] = w * r + x * q - y * p + z * s
    ..[k + 3] = w * s - x * p - y * q - z * r
    ..[k + 4] = vx + w * tx + y * tz - z * ty
    ..[k + 5] = vy + w * ty + z * tx - x * tz
    ..[k + 6] = vz + w * tz + x * ty - y * tx;
}
