// The arm with which an enemy strikes and the hips that its clips lift, by the
// joints of its skeleton.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart' show Matrix4;

import 'bridge.dart';
import 'foe.dart';
import 'gait.dart' show rootOf;
import 'reach.dart';
import 'target.dart' show FoeView;

/// The arm of an enemy.
final class FoeArm {
  FoeArm(this._foe);
  final Foe _foe;
  final _edge = MovingEdge();
  final _joint = Matrix4.zero();

  /// The joints of the arm as the skeleton names them, and the hips.
  List<String>? _joints;

  // alloc-cold: once per enemy
  List<String> _findJoints(GameSession s) {
    final file = _foe.agent.data.skeleton;
    final sk = file == null ? null : s.slice.skeleton(file);
    if (sk == null) return const [];
    _rest = sk.joints.first.rest.translation.y;
    return armJoints(sk, _foe.values.arm);
  }

  /// The height of the hips at rest, and the one over it in the last frame.
  double _rest = 0, _rise = 0;

  void forget() => _edge.forget();

  /// Reads where the arm is in the attack that [c] plays.
  void read(GameSession s, Controller? c) {
    final names = _joints ??= _findJoints(s), k = _foe.values;
    if (c == null || names.length < 3) return;
    final w = s.runtime.world, m = _joint.storage, a = _foe.wrote;
    final name = _foe.agent.name;
    double px = 0, py = 0, pz = 0;
    for (var i = 0; i < 2; i++) {
      if (w.jointLocal(name, names[i + 1], into: _joint) == null) return;
      // The agent stands upright, thus only its turn counts.
      final sn = 2 * a[4] * a[6], cs = 1 - 2 * a[4] * a[4];
      final size = k.size, jx = m[12] * size, jz = m[14] * size;
      final gx = a[0] + jx * cs + jz * sn, gz = a[2] - jx * sn + jz * cs;
      final gy = a[1] + m[13] * size;
      if (i == 0) {
        px = gx;
        py = gy;
        pz = gz;
        continue;
      }
      final dx = gx - px, dy = gy - py, dz = gz - pz;
      final d = rootOf(dx * dx + dy * dy + dz * dz);
      final on = d < 1e-3 ? 0.0 : k.armLonger / d;
      final ex = gx + dx * on, ey = gy + dy * on, ez = gz + dz * on;
      _edge.move(c.time, a[0], a[2], px, py, pz, ex, ey, ez);
    }
  }

  /// Whether it got to the one whom the enemy fights since the last frame, whose
  /// body is as wide as that of the player.
  bool reaches(FoeView v) {
    final k = _foe.values;
    if (!_edge.begin(k.strike, k.strikeEnd)) return false;
    final r = Foe.playerBody + k.wide + v.wide;
    while (_edge.next()) {
      if (_edge.touches(v.x, v.y, v.z, r, 1.85)) return true;
    }
    return false;
  }

  /// The height by which the clip of this frame lifts the hips, or -1 where the
  /// skeleton does not say. The pose comes later and goes on from the last one.
  double lift(GameSession s) {
    final names = _joints ??= _findJoints(s);
    if (names.isEmpty) return -1;
    final w = s.runtime.world, name = _foe.agent.name;
    if (w.jointLocal(name, names.first, into: _joint) == null) return -1;
    final now = (_joint.storage[13] - _rest) * _foe.values.size;
    final next = 2 * now - _rise;
    _rise = now;
    return math.max(0.0, next);
  }

  void snapWrite(SnapWriter w) {
    w.f64(_rise);
    _edge.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    _rise = r.f64();
    _edge.snapRead(r);
  }
}
