// The poses of the arms with a shield or a bow, from directions as numbers.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'block_values.dart';
import 'body.dart' show letGo;
import 'bridge.dart';
import 'gait.dart' show rootOf;
import 'parry.dart' show ParryValues;
import 'turn.dart';
import 'values_hold.dart';

/// The pose of one arm over what else plays. The directions are seen from the
/// look, +x to the left, +y up and +z ahead.
final class Arm {
  Arm({required this.left})
    : joints = [
        for (final j in const ['shoulder', 'arm', 'elbow', 'wrist'])
          '${j}_${left ? 'L' : 'R'}',
      ] {
    // As the rigs of both seasons have it, with the arms out to the sides.
    _rest.setYaw(left ? math.pi / 2 : -math.pi / 2);
    _measured();
  }
  final bool left;
  final List<String> joints;
  JointPose? _pose;

  /// The turn of the shoulder at rest and the way of the arm there.
  final _rest = Turn();
  double _dx = 1, _dy = 0, _dz = 0;

  final _upper = Turn(), _fore = Turn(), _by = Turn(), _own = Turn();

  /// The turn of the hand as seen from the look. [fold] sets it to that of the
  /// lower arm, and it can change before [lay].
  final hand = Turn();

  /// Above the clips of the steps and the swings, so that a shield comes up while
  /// the sword is still on its way back.
  static const _at = 9900;

  bool get isOn => _pose != null;

  // alloc-cold: once per fight
  void start(
    ChoreEngine engine,
    SkeletonData? sk,
    String agent,
    String scene,
    List<Controller> runs,
  ) {
    _runs = runs;
    final c = Controller(length: 1, priority: _at, manualTime: true)..play();
    c.ownContribution = 0;
    _pose = JointPose(agent, c, joints: joints, scene: scene);
    engine.addLayer(_pose!);
    measure(sk);
  }

  // alloc-cold: once per fight and restore
  /// Reads the arm at rest from the skeleton.
  void measure(SkeletonData? sk, [List<Controller>? runs]) {
    _runs = runs ?? _runs;
    final name = symbolOf(joints.first);
    for (final j in sk?.joints ?? const []) {
      if (j.name != name && j.name != joints.first) continue;
      final q = j.rest.rotation;
      _rest.set(q.x, q.y, q.z, q.w);
    }
    _measured();
  }

  void _measured() {
    _rest.rotate(0, 0, 1);
    _dx = _rest.vx;
    _dy = _rest.vy;
    _dz = _rest.vz;
  }

  // alloc-cold: once per fight
  void stop(double seconds) {
    if (_pose case final p?) letGo(p.controller, seconds, _runs);
    _pose = null;
  }

  /// The clips that the session runs, which take the pose at its end.
  List<Controller> _runs = [];

  /// The weight of the pose over the clips.
  set weight(double w) => _pose?.controller.ownContribution = w;

  /// Lets the upper arm go along [ux], [uy], [uz] and the lower one along
  /// [fx], [fy], [fz]. The lengths of both do not count.
  void fold(double ux, double uy, double uz, double fx, double fy, double fz) {
    final u = 1 / rootOf(ux * ux + uy * uy + uz * uz);
    final f = 1 / rootOf(fx * fx + fy * fy + fz * fz);
    _upper
      ..setBetween(_dx, _dy, _dz, ux * u, uy * u, uz * u)
      ..setProduct(_upper, _rest);
    _by.setBetween(ux * u, uy * u, uz * u, fx * f, fy * f, fz * f);
    _fore.setProduct(_by, _upper);
    hand.setFrom(_fore);
  }

  /// Gives the pose to the joints. [chest] is the turn of the chest as seen from
  /// the look.
  void lay(Turn chest) {
    final r = _pose?.rotations;
    if (r == null) return;
    _put(r, 0, _rest);
    _own
      ..setWithin(chest, _upper)
      ..setWithin(_rest, _own);
    _put(r, 1, _own);
    _own.setWithin(_upper, _fore);
    _put(r, 2, _own);
    _own.setWithin(_fore, hand);
    _put(r, 3, _own);
  }

  static void _put(Float64List r, int i, Turn t) => r
    ..[4 * i] = t.x
    ..[4 * i + 1] = t.y
    ..[4 * i + 2] = t.z
    ..[4 * i + 3] = t.w;

  void snapWrite(SnapWriter w) => w.ref(_pose);
  void snapRead(SnapReader r) => _pose = r.ref<JointPose?>();
}

/// The left arm with a shield, from its place at the side to the one in front.
final class ShieldArm {
  ShieldArm(this.values) {
    // The hand holds the shield in front as the lower arm goes. The shield keeps
    // to the hand by that everywhere.
    final u = values.up;
    _facing(_up, u.face);
    _facing(_low, values.low.face);
    _fold(1);
    grip.setWithin(arm.hand, _up);
  }
  final ShieldValues values;
  final arm = Arm(left: true);

  /// The turn of the shield in the hand.
  final grip = Turn();
  final _low = Turn(), _up = Turn(), _now = Turn(), _back = Turn();

  /// The front of the mesh is its +z side, and its back of wood has the handle.
  static void _facing(Turn t, List<double> d) {
    final l = rootOf(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    t.setFacing(d[0] / l, d[1] / l, d[2] / l);
  }

  void _fold(double raised) {
    final a = values.low, b = values.up, k = raised, u = a.upper, f = a.lower;
    final v = b.upper, g = b.lower;
    arm.fold(
      _mix(u[0], v[0], k),
      _mix(u[1], v[1], k),
      _mix(u[2], v[2], k),
      _mix(f[0], g[0], k),
      _mix(f[1], g[1], k),
      _mix(f[2], g[2], k),
    );
  }

  static double _mix(double low, double up, double k) => low * (1 - k) + up * k;

  /// Holds the shield, [raised] from 0 to 1. A blow on it pushes the arm back by
  /// [jolt], 0 to 1.
  void hold(double raised, Turn chest, {double jolt = 0}) {
    _fold(raised - 0.2 * jolt * raised);
    _now.setMix(_low, _up, raised);
    _back.set(-grip.x, -grip.y, -grip.z, grip.w);
    arm
      ..hand.setProduct(_now, _back)
      ..lay(chest);
  }
}

/// The right arm with the sword across the body or with a block in the hand.
final class SwordArm {
  SwordArm(this.values);
  final ParryValues values;
  final arm = Arm(left: false);
  final _blade = Turn(), _grip = Turn();

  /// The flat side of the blade faces the enemy.
  final _flat = Turn()..set(0, 0, math.sqrt1_2, math.sqrt1_2);

  /// Holds a block before the body. [puts], 0 to 1, moves the arm out to put it
  /// ahead or [under] the feet.
  void carry(
    BlockValues k,
    Turn chest, {
    required double puts,
    required bool under,
  }) {
    final a = k.carry, b = under ? k.under : k.puts, t = puts;
    final u = a.upper, f = a.lower, v = b.upper, g = b.lower;
    arm
      ..fold(
        ShieldArm._mix(u[0], v[0], t),
        ShieldArm._mix(u[1], v[1], t),
        ShieldArm._mix(u[2], v[2], t),
        ShieldArm._mix(f[0], g[0], t),
        ShieldArm._mix(f[1], g[1], t),
        ShieldArm._mix(f[2], g[2], t),
      )
      ..lay(chest);
  }

  /// Holds the sword across. [weapon] is its agent in the hand, whose blade lies
  /// along its +z.
  void hold(Agent weapon, Turn chest) {
    final u = values.upper, f = values.lower, b = values.blade;
    final l = weapon.localTransform;
    _grip.set(-l[3], -l[4], -l[5], l[6]);
    ShieldArm._facing(_blade, b);
    _blade.setProduct(_blade, _flat);
    arm
      ..fold(u[0], u[1], u[2], f[0], f[1], f[2])
      ..hand.setProduct(_blade, _grip)
      ..lay(chest);
  }
}
