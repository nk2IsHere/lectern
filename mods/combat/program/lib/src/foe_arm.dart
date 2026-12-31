// The arm with which an enemy strikes and the hips that its clips lift, by the
// joints of its skeleton.
import 'dart:math' as math;

import 'package:lectern_mod/game.dart' show Bone, Game;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'foe.dart';
import 'gait.dart' show rootOf;
import 'reach.dart';
import 'target.dart' show FoeView;

/// The arm of an enemy.
final class FoeArm {
  FoeArm(this._foe);
  final Foe _foe;
  final _edge = MovingEdge();

  /// The first and the last joint of the arm, and the hips.
  List<Bone>? _arm, _hips;

  // alloc-cold: once per enemy
  List<Bone> _findHips() {
    final all = _foe.agent.skeleton;
    if (all.isEmpty) return const [];
    _rest = all.first.y;
    return [?_foe.agent.bone(all.first.name)];
  }

  /// The height of the hips at rest, and the one over it in the last frame.
  double _rest = 0, _rise = 0;

  void forget() => _edge.forget();

  /// Reads where the arm is at the time [time] of the attack that plays.
  void read(Game game, double time) {
    final k = _foe.values, arm = _arm ??= armBones(_foe.agent, k.arm);
    if (arm.length < 2) return;
    game.readBones(arm);
    final a = _foe.wrote;
    double px = 0, py = 0, pz = 0;
    for (var i = 0; i < 2; i++) {
      final m = arm[i];
      if (!m.isKnown) return;
      // The agent stands upright, thus only its turn counts.
      final sn = 2 * a[4] * a[6], cs = 1 - 2 * a[4] * a[4];
      final size = k.size, jx = m.x * size, jz = m.z * size;
      final gx = a[0] + jx * cs + jz * sn, gz = a[2] - jx * sn + jz * cs;
      final gy = a[1] + m.y * size;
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
      _edge.move(time, a[0], a[2], px, py, pz, ex, ey, ez);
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
  double lift(Game game) {
    final hips = _hips ??= _findHips();
    if (hips.isEmpty) return -1;
    game.readBones(hips);
    if (!hips.first.isKnown) return -1;
    final now = (hips.first.y - _rest) * _foe.values.size;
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
