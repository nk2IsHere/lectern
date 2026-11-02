import 'dart:math' as math;

import 'package:mcsm_math/libm.dart' as libm;

import '../clip/quat.dart';
import '../model/model.dart';

/// One `CompressedPathBlockingValue::CompressedPathInfoKey` sample: whom the
/// walker faces from [time] on, and how fast it turns
/// (research/2026-10-14/REPORT-compressed-path-blocking.md §1).
class PathInfoKey {
  const PathInfoKey({
    required this.time,
    required this.tangent,
    required this.focusAgent,
    required this.focusBone,
    required this.focusOffset,
    required this.damping,
  });

  final double time;

  /// `mTangentMode` (0 is taken as 2 when the exe builds its two-key
  /// interpolator, 0x850258).
  final int tangent;

  /// `mFocusAgentName` / `mFocusAgentBoneName`: names, or 16 hex when the
  /// Symbol isn't resolved; null for the empty Symbol (no focus). Every S1
  /// key has none (168/168).
  final String? focusAgent, focusBone;

  /// `mFocusAgentOffset`, in the focus node's frame (0x84f0fd).
  final List<double> focusOffset;

  /// `mfDampingFactor` (per second; 12.5 on every S1 key and the default
  /// when there are none, 0xc42ee4).
  final double damping;
}

/// The world a path value reads while it evaluates (0x84f9b0, 0x84ee80): the
/// receiving agent's node and Mover, and focus agents. [ChoreEngine.pathWorld]
/// supplies it; without one the engine assumes unparented agents and tracks
/// the Mover rotation itself.
abstract interface class PathWorld {
  /// [agent]'s node as (local, world) when the value evaluates (last
  /// frame's: the Mover writes this frame's after the mix); null when the
  /// scene has no such agent or it has no node (0x84fa0f: no output).
  (PathTransform, PathTransform)? node(String agent);

  /// The rotation [agent]'s Mover holds after its last absolute mix
  /// (Mover+0x30, 0x8500af); null: none yet.
  List<double>? moverRotation(String agent);

  /// The world transform of [agent]'s node, or of its [bone] (a name or
  /// Symbol) when that is given and found (0x84ef57, 0x84f1aa); null when
  /// the scene has no such agent.
  PathTransform? focus(String agent, String? bone);
}

/// A rotation (x, y, z, w) and translation.
typedef PathTransform = ({List<double> rotation, List<double> translation});

/// A `CompressedPathBlockingValue` in a chore resource's control animation:
/// the chore editor's walk path (`pathDistanceNode`, kind 4, flags
/// 0x4080100). It is a `KeyframedValue<Transform>` (the path, baked at
/// 30 fps) that faces the agent along the path (or toward a focus agent)
/// with a damped turn (`ComputeValue` 0x84f9b0, vtable 0xc43cbc slot 8;
/// research/2026-10-14/REPORT-compressed-path-blocking.md §2).
class PathBlockingControl {
  PathBlockingControl(this.path, this.keys, this.agent);

  /// From the mirrored `CompressedPathBlockingValue` object.
  factory PathBlockingControl.fromJson(Map<String, Object?> v) {
    final base = v['Baseclass_KeyframedValue<Transform>'];
    if (base is! Map<String, Object?>) {
      throw const FormatException('CompressedPathBlockingValue without a base');
    }
    final info = (v['mCompressedPathInfoKeys'] as Map?)?['mSamples'] as List?;
    return PathBlockingControl(Control.fromKeyframed(base), [
      for (final s in (info ?? const []).cast<Map<String, Object?>>()) _key(s),
    ], _symbol(v['mAgentName']) ?? '');
  }

  static PathInfoKey _key(Map<String, Object?> s) {
    final v = s['mValue'] as Map;
    return PathInfoKey(
      time: (s['mTime'] as num).toDouble(),
      tangent: s['mTangentMode'] as int? ?? 0,
      focusAgent: _symbol(v['mFocusAgentName']),
      focusBone: _symbol(v['mFocusAgentBoneName']),
      focusOffset: [
        for (final x in (v['mFocusAgentOffset'] as List? ?? const [0, 0, 0]))
          (x as num).toDouble(),
      ],
      damping: (v['mfDampingFactor'] as num?)?.toDouble() ?? 12.5,
    );
  }

  /// A Symbol's name, its 16 hex when unresolved, null when empty.
  static String? _symbol(Object? s) {
    if (s is String) return s.isEmpty ? null : s;
    if (s is! Map) return null;
    final hex = s[r'$sym'] as String?;
    if (hex == null || hex == '0000000000000000') return null;
    final name = s['name'] as String?;
    return name == null || name.isEmpty ? hex : name;
  }

  /// The base `KeyframedValue<Transform>` (name `pathDistanceNode`, flags,
  /// the path samples).
  final Control path;

  /// `mCompressedPathInfoKeys`' samples.
  final List<PathInfoKey> keys;

  /// `mAgentName`: the chore agent the path belongs to (its own name, not
  /// remapped), a name or 16 hex.
  final String agent;

  String get name => path.name;
  int get flags => path.flags;
  int get kind => path.kind;
  bool get disabled => path.disabled;

  /// No path samples: the value writes nothing (0x84f9df).
  bool get isEmpty => path.values.isEmpty;

  /// The Telltale damping default (0xc42ee4).
  static const defaultDamping = 12.5;

  /// The value at [t] (0x84f9b0), or null when it writes nothing (no path
  /// samples; [node] null):
  /// - (Q, T) = the path at [t] (0x5bdde0);
  /// - Q' = the facing at [t] from Q's forward (+Z) and the info keys
  ///   ([facing]), with their damping D;
  /// - T += Q'·(conj(Qw)·(Tl − Tw)) for the agent's node (local, world)
  ///   [node] (0 for an unparented node);
  /// - Q = normalise(slerp([previous], Q', f)), f = [dt]·D, or 1 when that
  ///   exceeds 1 (0x8500eb..0x8501c9). [previous] is the Mover's rotation
  ///   after its last absolute mix; [dt] the frame's (0xdd3cec).
  PathTransform? evaluate(
    double t, {
    required (PathTransform, PathTransform)? node,
    required List<double>? previous,
    required double dt,
    PathTransform? Function(String agent, String? bone)? focus,
  }) {
    if (isEmpty || node == null) return null;
    final base = path.transformAt(t);
    if (base == null) return null;
    final forward = qrotate(base.rotation, const [0, 0, 1]);
    final (q, damping) = facing(t, base.translation, forward, focus: focus);
    // The parent correction (0x84fd77..0x84ff5f): only its translation
    // survives; its rotation is overwritten by the damped facing.
    final (local, world) = node;
    final wq = world.rotation;
    final m = qrotate(
      [-wq[0], -wq[1], -wq[2], wq[3]],
      [for (var k = 0; k < 3; k++) local.translation[k] - world.translation[k]],
    );
    final dm = qrotate(q, m);
    final translation = [
      for (var k = 0; k < 3; k++) base.translation[k] + dm[k],
    ];
    var f = dt * damping;
    if (1 - f < 0) f = 1;
    return (
      rotation: qnormalize(qslerp(previous ?? q, q, f)),
      translation: translation,
    );
  }

  /// Q' and its damping at [t] for a walker at [position] heading [forward]
  /// (0x84f6b0):
  /// - no info keys: lookRotation([forward]) (not normalised first), 12.5;
  /// - otherwise the key at or before [t] (the first before them all, the
  ///   last after) gives the damping. Before the first key, at or after
  ///   the last, or when the next key is within 1e-6 s or faces within
  ///   0.001 per component, it faces as that key alone; else the two keys'
  ///   facings interpolate as a two-key `KeyframedValue<Quaternion>`
  ///   (0x84b750, never reached by S1 data).
  (List<double>, double) facing(
    double t,
    List<double> position,
    List<double> forward, {
    PathTransform? Function(String agent, String? bone)? focus,
  }) {
    if (keys.isEmpty) {
      return (
        lookRotation(forward) ?? lookRotation(_normal(forward))!,
        defaultDamping,
      );
    }
    // 0x84af80: the last key at or before t, else the first.
    var lo = 0;
    for (var i = 1; i < keys.length && keys[i].time <= t; i++) {
      lo = i;
    }
    final k0 = keys[lo];
    List<double> face(PathInfoKey k) =>
        _focusRotation(k, position, forward, focus);
    if (lo >= keys.length - 1 || k0.time > t) return (face(k0), k0.damping);
    final k1 = keys[lo + 1];
    final q0 = face(k0);
    if (k0.time >= k1.time - 1e-6 && k1.time + 1e-6 >= k0.time) {
      return (q0, k0.damping);
    }
    final q1 = face(k1);
    if ([
      for (var c = 0; c < 4; c++) (q0[c] - q1[c]).abs(),
    ].every((d) => d <= 0.001)) {
      return (q0, k0.damping);
    }
    return (_twoKeys(k0, q0, k1, q1, t), k0.damping);
  }

  /// One key's facing (0x84ee80): toward the focus agent's node (or bone)
  /// ∘ offset when it resolves, else along [forward] (normalised).
  List<double> _focusRotation(
    PathInfoKey k,
    List<double> position,
    List<double> forward,
    PathTransform? Function(String agent, String? bone)? focus,
  ) {
    var dir = _normal(forward);
    final name = k.focusAgent;
    final target = name == null ? null : focus?.call(name, k.focusBone);
    if (target != null) {
      final o = qrotate(target.rotation, k.focusOffset);
      dir = _normal([
        for (var c = 0; c < 3; c++) o[c] + target.translation[c] - position[c],
      ]);
    }
    return lookRotation(dir) ?? const [0, 0, 0, 1];
  }

  /// A fresh two-sample `KeyframedValue<Quaternion>` (0x84c0d0, samples by
  /// 0x850240, evaluated at weight 1 by 0x84b750). INFERRED to follow the
  /// `KeyframedValue<Transform>` rotation rules (0x84b750 has their
  /// structure: 0x675b10 for linear, 0x677420 with reflected or mode-4/3
  /// ends): a mode-2 lo with a mode-1/2 hi slerps, a mode-1 lo holds,
  /// anything else is a Catmull-Rom.
  static List<double> _twoKeys(
    PathInfoKey k0,
    List<double> q0,
    PathInfoKey k1,
    List<double> q1,
    double t,
  ) {
    final lm = k0.tangent == 0 ? 2 : k0.tangent;
    final hm = k1.tangent == 0 ? 2 : k1.tangent;
    final u = ((t - k0.time) / (k1.time - k0.time)).clamp(0.0, 1.0);
    if (lm == 2 && (hm == 1 || hm == 2)) return qslerp(q0, q1, u);
    if (lm == 1) return q0;
    final p0 = lm == 4 || lm == 3 ? (lm == 4 ? q1 : q0) : qslerp(q1, q0, 2);
    final p3 = hm == 4 || hm == 3 ? (hm == 4 ? q0 : q1) : qslerp(q0, q1, 2);
    return qcatmullRom(p0, q0, q1, p3, u);
  }

  static List<double> _normal(List<double> v) {
    final n2 = v[0] * v[0] + v[1] * v[1] + v[2] * v[2];
    final s = n2 - 1e-20 < 0 ? 1.0 : 1 / math.sqrt(n2);
    return [v[0] * s, v[1] * s, v[2] * s];
  }

  /// The rotation that faces +Z along [dir] (0x677d10): yaw = atan2(x, z),
  /// pitch = −asin(y), no roll, as qY(yaw)·qX(pitch) normalised (0x675c90).
  /// Null when |dir| is outside [0.999999, 1.00000095] (the exe then leaves
  /// its output unwritten).
  static List<double>? lookRotation(List<double> dir) {
    final n = math.sqrt(dir[0] * dir[0] + dir[1] * dir[1] + dir[2] * dir[2]);
    if (n < 0.999999 || n > 1.00000095) return null;
    final yaw = libm.atan2(dir[0], dir[2]);
    final pitch = -libm.asin(dir[1].clamp(-1.0, 1.0));
    final c1 = libm.cos(pitch / 2), s1 = libm.sin(pitch / 2);
    final c2 = libm.cos(yaw / 2), s2 = libm.sin(yaw / 2);
    return qnormalize([s1 * c2, c1 * s2, -s1 * s2, c1 * c2]);
  }
}
