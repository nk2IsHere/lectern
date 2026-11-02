import 'dart:math' as math;

import 'package:mcsm_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../model/symbol.dart';

/// One `Procedural_LookAt::Constraint` (degrees; the fixed offsets are added
/// to the clamped angle of the constraint that wins).
class LookAtConstraint {
  const LookAtConstraint({
    required this.maxLR,
    required this.minLR,
    required this.maxUp,
    required this.minUp,
    this.lrOffset = 0,
    this.udOffset = 0,
  });
  final double maxLR, minLR, maxUp, minUp, lrOffset, udOffset;

  static LookAtConstraint fromJson(Map<String, Object?> j) {
    double v(String k) => (j[k] as num?)?.toDouble() ?? 0;
    return LookAtConstraint(
      maxLR: v('mMaxLeftRight'),
      minLR: v('mMinLeftRight'),
      maxUp: v('mMaxUp'),
      minUp: v('mMinUp'),
      // The type's field name has the typo (three s).
      lrOffset: v('mLeftRightFixedOffsset'),
      udOffset: v('mUpDownFixedOffsset'),
    );
  }
}

/// The solver's output: the raw angles, the constrained angles (degrees) and
/// the normalised axis positions x, y in [−1, 1].
class LookAtSolution {
  const LookAtSolution(
    this.yaw,
    this.pitch,
    this.yawC,
    this.pitchC,
    this.x,
    this.y,
  );
  final double yaw, pitch, yawC, pitchC, x, y;
}

/// An axis source: a chore or an animation file (AnimOrChore).
class AxisSource {
  const AxisSource({this.chore, this.anim});
  final String? chore, anim;

  static AxisSource? fromJson(Object? v) {
    String? file(Object? h) => switch (h) {
      {'file': final String f} when f.isNotEmpty => f,
      _ => null,
    };
    if (v is! Map) return null;
    final chore = file(v['mhChore']), anim = file(v['mhAnim']);
    return chore == null && anim == null
        ? null
        : AxisSource(chore: chore, anim: anim);
  }
}

/// A Procedural_LookAt resource's settings (research/2026-10-11/sp3g/
/// REPORT-lookat.txt §2.1): the resource's own properties, then its parent
/// props (`module_procedual_look_at.prop` defaults).
class LookAtSpec {
  const LookAtSpec({
    this.hostNode = 'head',
    this.targetAgent = '',
    this.targetNode = 'LookHere',
    Vector3? targetOffset,
    this.stage = 1,
    this.constraints = const [],
    this.maxPerSecond = 300,
    this.rotateHostNode = true,
    this.usePrivateNode = true,
    this.xAxis,
    this.yAxis,
  }) : _offset = targetOffset;

  final String hostNode, targetAgent, targetNode;
  final Vector3? _offset;

  /// This spec aimed at [agent] (its Target Agent through a chore remap).
  LookAtSpec withTarget(String agent) => LookAtSpec(
    hostNode: hostNode,
    targetAgent: agent,
    targetNode: targetNode,
    targetOffset: _offset,
    stage: stage,
    constraints: constraints,
    maxPerSecond: maxPerSecond,
    rotateHostNode: rotateHostNode,
    usePrivateNode: usePrivateNode,
    xAxis: xAxis,
    yAxis: yAxis,
  );
  Vector3 get targetOffset => _offset ?? Vector3.zero();

  /// The offset as given (null: none), for snapshots.
  Vector3? get snapOffset => _offset;

  /// "Compute Stage": 0 Idle Look At (the absolute pose), 1 Dialog Chore Look
  /// At, 2 Final Look At (the final pose).
  final int stage;
  final List<LookAtConstraint> constraints;

  /// "Maximum Per Second Angle Increment" (0: no rate limit).
  final double maxPerSecond;
  final bool rotateHostNode;

  /// "Use Private Node" (+0x70, default true): with [rotateHostNode], the
  /// rotation goes to a node `<host>:procedural look` the look-at inserts
  /// between the host and its parent (0x825450), not to the host joint.
  final bool usePrivateNode;
  final AxisSource? xAxis, yAxis;

  /// [own] is the resource's property map (keys by name, or Symbol when the
  /// name is unresolved); [parents] are its parent props (Symbol-keyed).
  static LookAtSpec read(
    Map<String, Object?> own,
    List<Map<String, Object?>> parents,
  ) {
    Object? v(String name) {
      if (own.containsKey(name)) return own[name];
      final sym = symbolOf(name);
      if (own.containsKey(sym)) return own[sym];
      for (final p in parents) {
        if (p.containsKey(sym)) return p[sym];
      }
      return null;
    }

    String str(String k, String d) => v(k) is String ? v(k) as String : d;
    double num0(String k, double d) => (v(k) as num?)?.toDouble() ?? d;
    bool flag(String k, bool d) => v(k) is bool ? v(k) as bool : d;
    final off = v('Target Agent Node Offset');
    final stage = switch (v('Compute Stage')) {
      {'mVal': final int s} => s,
      final int s => s,
      _ => 1,
    };
    return LookAtSpec(
      hostNode: str('Host Agent Node', 'head'),
      targetAgent: str('Target Agent', ''),
      targetNode: str('Target Agent Node', 'LookHere'),
      targetOffset: off is List && off.length >= 3
          ? Vector3(
              (off[0] as num).toDouble(),
              (off[1] as num).toDouble(),
              (off[2] as num).toDouble(),
            )
          : null,
      stage: stage,
      constraints: [
        for (final c in (v('Constraints') as List? ?? const []).cast<Map>())
          LookAtConstraint.fromJson(c.cast()),
      ],
      maxPerSecond: num0('Maximum Per Second Angle Increment', 300),
      rotateHostNode: flag('Rotate Host Node', true),
      usePrivateNode: flag('Use Private Node', true),
      xAxis: AxisSource.fromJson(v('X Axis Chore')),
      yAxis: AxisSource.fromJson(v('Y Axis Chore')),
    );
  }
}

const _deg = 57.2957764;

/// 0x826c50 on the animated path: the target direction [d] in the host
/// node's frame (forward +Z, +X yaw positive, +Y pitch positive) → the
/// constrained, rate-limited and normalised axis positions.
LookAtSolution solveLookAt(
  Vector3 d,
  List<LookAtConstraint> constraints, {
  double maxPerSecond = 0,
  LookAtSolution? previous,
  double dt = 0,
}) {
  var h = math.sqrt(d.x * d.x + d.z * d.z);
  if (h * h - 1e-20 < 0) h = 1;
  var c = d.z / h;
  if (1 - c < 0) c = 1;
  final sign = d.x > 0 ? 1.0 : (d.x < 0 ? -1.0 : 0.0);
  var yaw = sign * libm.acos(c.clamp(-1.0, 1.0)) * _deg;
  var l = d.length;
  if (l * l - 1e-20 < 0) l = 1;
  final pitch = libm.asin((d.y / l).clamp(-1.0, 1.0)) * _deg;
  while (yaw < -180) {
    yaw += 360;
  }
  while (yaw > 180) {
    yaw -= 360;
  }

  // The constraint whose range is nearest wins, per axis; its fixed offset is
  // added. No winner: 0 within ±90.
  (double, double, double) pick(
    double a,
    double Function(LookAtConstraint) lo,
    double Function(LookAtConstraint) hi,
    double Function(LookAtConstraint) offset,
  ) {
    LookAtConstraint? best;
    var bestDist = double.infinity;
    var bestValue = 0.0;
    for (final k in constraints) {
      final mn = lo(k), mx = hi(k);
      if (mn == mx) continue;
      final double dist, value;
      if (a >= mn && a <= mx) {
        dist = 0;
        value = a;
      } else {
        dist = a < mn ? mn - a : a - mx;
        value = a.clamp(mn, mx);
      }
      if (dist < bestDist) {
        bestDist = dist;
        best = k;
        bestValue = value;
      }
    }
    if (best == null) return (0, -90, 90);
    return (bestValue + offset(best), lo(best), hi(best));
  }

  var (yawC, minLR, maxLR) = pick(
    yaw,
    (k) => k.minLR,
    (k) => k.maxLR,
    (k) => k.lrOffset,
  );
  var (pitchC, minUp, maxUp) = pick(
    pitch,
    (k) => k.minUp,
    (k) => k.maxUp,
    (k) => k.udOffset,
  );
  if (maxPerSecond != 0 && previous != null) {
    final step = maxPerSecond * dt;
    yawC = yawC.clamp(previous.yawC - step, previous.yawC + step);
    pitchC = pitchC.clamp(previous.pitchC - step, previous.pitchC + step);
  }
  double norm(double a, double mn, double mx) {
    final v = a < 0
        ? (mn == 0 ? 0.0 : (a - mn) / (-mn) - 1)
        : (mx == 0 ? 1.0 : a / mx);
    return v.clamp(-1.0, 1.0);
  }

  return LookAtSolution(
    yaw,
    pitch,
    yawC,
    pitchC,
    norm(yawC, minLR, maxLR),
    norm(pitchC, minUp, maxUp),
  );
}

/// The Rotate Host Node value's rotation (0x829410): `Quaternion::SetEuler`
/// (0x675c90) of X = −pitchC, Y = yawC, Z = 0 (degrees → radians by
/// ±0.0174532924), i.e. qY(yawC)·qX(−pitchC), as `[x, y, z, w]`.
List<double> lookAtHostRotation(LookAtSolution s) {
  final bx = -s.pitchC * 0.0174532924 / 2, hy = s.yawC * 0.0174532924 / 2;
  final sx = libm.sin(bx), cx = libm.cos(bx);
  final sy = libm.sin(hy), cy = libm.cos(hy);
  final q = [cy * sx, sy * cx, -sy * sx, cy * cx];
  final n = math.sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
  return [for (final v in q) v / n];
}

/// An axis chore's time for position [x]: (x + 1)/2 of its length.
double axisTime(double x, double length) => (x + 1) / 2 * length;
