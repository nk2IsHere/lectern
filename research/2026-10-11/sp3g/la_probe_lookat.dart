// Probe (SP3g look-at research): play D1 headless with the runtime-generated
// look-at target agents (obj_lookAt<name>, obj_lookAt<name>Eyes) made visible
// to the chore engine, and evaluate the exe's look-at rule at chosen times.
//
// The exe creates the targets at scene open (ProceduralLookAt.lua
// GenerateLookAtTargets): obj_lookAt<name> attached to the character's root at
// `Eye Look-At Position` (0, 1.5, 1.5), obj_lookAt<name>Eyes attached to it at
// the origin. Chores drive both with blocking tracks (parent-local).
//
// Per character and time it prints, in the Telltale frame:
//  - the target locals (blocking value or the creation default),
//  - the head joint's world position and forward,
//  - stage 0 (head) and stage 2 (eyes) yaw/pitch and normalised x/y per
//    0x826c50 (Rotate Host Node false, Animated Lookats Active true),
//  - the axis-chore times and the head look clip's additive (head, root,
//    spine1) at those times,
//  - the eyes' x/y computed against the head with the head look-at applied
//    (unmasked) and without it (masked by a *_lookAtsOff blocker).
//
// Run from the repo root:
//   dart run research/2026-10-11/sp3g/la_probe_lookat.dart [slice] [t ...]
// Research aid: reads the converted slice only, writes nothing.
import 'dart:math' as math;

import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

/// A slice that also knows the runtime-generated look-at targets.
class LookAtSlice extends SliceIndex {
  LookAtSlice(super.root);
  final _extra = <String, SliceAgent>{};
  @override
  SliceAgent? agent(String name) {
    final a = super.agent(name);
    if (a != null) return a;
    final l = name.toLowerCase();
    if (!l.startsWith('obj_lookat')) return null;
    return _extra.putIfAbsent(l, () => SliceAgent(name, 'lookAt', null, {}));
  }
}

Matrix4 m4(JointValue v) =>
    Matrix4.compose(v.translation, v.rotation, Vector3.all(1));

String v3(Vector3 v) =>
    '(${v.x.toStringAsFixed(3)}, ${v.y.toStringAsFixed(3)}, ${v.z.toStringAsFixed(3)})';

const deg = 180 / math.pi;

/// Constraint (min/max left-right, min/max up).
typedef Lim = (double, double, double, double);

/// 0x828b96..0x8292f5 for one constraint, no rate limit: yaw/pitch in
/// degrees (yaw > 0 toward the host's +X, pitch > 0 up), then x/y in [-1, 1].
(double, double, double, double) solve(Vector3 d, Lim c) {
  final hl2 = d.x * d.x + d.z * d.z;
  final hl = hl2 - 1e-20 >= 0 ? math.sqrt(hl2) : 1.0;
  var dot = d.z / hl;
  if (1 - dot < 0) dot = 1;
  final sx = d.x == 0 ? 0.0 : (d.x > 0 ? 1.0 : -1.0);
  var yaw = sx * math.acos(dot) * deg;
  final l2 = d.x * d.x + d.y * d.y + d.z * d.z;
  final l = l2 - 1e-20 >= 0 ? math.sqrt(l2) : 1.0;
  final pitch = math.asin((d.y / l).clamp(-1.0, 1.0)) * deg;
  while (yaw < -180) {
    yaw += 360;
  }
  while (yaw > 180) {
    yaw -= 360;
  }
  final (minLR, maxLR, minUp, maxUp) = c;
  final cy = yaw.clamp(minLR, maxLR), cp = pitch.clamp(minUp, maxUp);
  double norm(double a, double lo, double hi) {
    double v;
    if (a < 0) {
      v = lo == 0 ? 0 : (a - lo) / -lo - 1;
    } else {
      v = hi == 0 ? 1 : a / hi;
    }
    return v.clamp(-1.0, 1.0);
  }

  return (cy, cp, norm(cy, minLR, maxLR), norm(cp, minUp, maxUp));
}

Future<void> main(List<String> args) async {
  final slicePath = args.isNotEmpty && !args.first.contains(RegExp(r'^[0-9.]+$'))
      ? args.first
      : '/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse';
  final at = [
    for (final a in args)
      if (RegExp(r'^[0-9.]+$').hasMatch(a)) double.parse(a),
  ];
  if (at.isEmpty) at.addAll([14.5, 17.5, 26, 29, 33, 37, 43, 48, 53]);
  final rt = Runtime(LookAtSlice(slicePath));
  // The footage's path: choice 1 at 19 s (REPORT-opening).
  final task = rt.scheduler.start(() => runD1(rt, pick: const D1Pick(1, 19)));
  final last = <String, JointValue>{};
  const chars = {
    // name: skeleton stem, head clip owner stem, head limits, eye limits
    'Jesse': ('skM1_jesse', (-170.0, 170.0, -80.0, 80.0), (-45.0, 45.0, -20.0, 20.0)),
    'Olivia': ('skM1_olivia', (-170.0, 170.0, -80.0, 80.0), (-45.0, 45.0, -25.0, 25.0)),
  };
  final hx = rt.slice.clip('skM1_jesse', 'skM1_minecraftGM_lookAtRightToLeft_add.anm');
  final hy = rt.slice.clip('skM1_jesse', 'skM1_minecraftGM_lookAtDownToUp_add.anm');
  var next = 0;
  at.sort();
  while (!task.isDone && next < at.length) {
    await rt.tick(1 / 60);
    for (final MapEntry(:key, :value) in rt.states.entries) {
      if (value.mover != null) last[key.toLowerCase()] = value.mover!;
    }
    if (rt.time < at[next] - 1e-9) continue;
    next++;
    print('=== t=${rt.time.toStringAsFixed(3)} camera=${rt.camera.current?.agent}');
    for (final MapEntry(key: c, value: (stem, headLim, eyeLim)) in chars.entries) {
      final s = rt.states[c];
      if (s == null || s.mover == null && last[c.toLowerCase()] == null) {
        print('  $c: no state');
        continue;
      }
      final sk = rt.slice.skeleton(stem)!;
      final charW = m4(s.mover ?? last[c.toLowerCase()]!);
      Matrix4 jointWorld(Map<String, JointValue> pose, String joint) {
        var i = sk.indexOf(joint)!;
        final chain = <int>[];
        while (i >= 0) {
          chain.add(i);
          i = sk.joints[i].parent;
        }
        var w = charW.clone();
        for (final j in chain.reversed) {
          w = w * m4(pose[sk.joints[j].name]!);
        }
        return w;
      }

      final la = last['obj_lookat${c.toLowerCase()}'];
      final le = last['obj_lookat${c.toLowerCase()}eyes'];
      final laL = la ?? JointValue(Quaternion.identity(), Vector3(0, 1.5, 1.5));
      final leL = le ?? JointValue.identity();
      final tgtW = charW * m4(laL);
      final eyeW = tgtW * m4(leL);
      final pHead = tgtW.transformed3(Vector3(0, -0.25, 0));
      final pEye = eyeW.transformed3(Vector3(0, -0.25, 0));
      final head = symbolOf('head');
      final hW = jointWorld(s.pose, head);
      Vector3 local(Matrix4 w, Vector3 p) {
        final r = w.getRotation();
        return r.transposed() * (p - w.getTranslation());
      }

      final fwd = hW.getRotation() * Vector3(0, 0, 1);
      double yawOf(Quaternion q) {
        final f = q.asRotationMatrix() * Vector3(0, 0, 1);
        return math.atan2(f.x, f.z) * deg;
      }
      final mv = s.mover ?? last[c.toLowerCase()]!;
      final rootJ = s.pose[sk.joints[0].name]!;
      print('    yaw: agent node ${yawOf(mv.rotation).toStringAsFixed(1)}  '
          'pose root joint ${yawOf(rootJ.rotation).toStringAsFixed(1)}  '
          'head world ${(math.atan2(fwd.x, fwd.z) * deg).toStringAsFixed(1)}');
      print('  $c root=${v3(charW.getTranslation())} '
          'lookAt=${la == null ? "default " : ""}${v3(laL.translation)} '
          'eyes=${le == null ? "default " : ""}${v3(leL.translation)}');
      print('    head=${v3(hW.getTranslation())} fwd=${v3(fwd)} '
          'target(head)=${v3(pHead)} target(eyes)=${v3(pEye)}');
      final (y0, p0, x0, yy0) = solve(local(hW, pHead), headLim);
      print('    stage0 head: yaw ${y0.toStringAsFixed(1)} pitch '
          '${p0.toStringAsFixed(1)} -> x ${x0.toStringAsFixed(3)} y '
          '${yy0.toStringAsFixed(3)}');
      // The head look clips at the axis-chore times (noMask chores: Time 0->1
      // over 2.6667 s, so clip time = (v + 1) / 2 * 2.6667).
      final tx = (x0 + 1) / 2 * 2.6666667, ty = (yy0 + 1) / 2 * 2.6666667;
      String ang(Quaternion q) {
        final a = 2 * math.acos(q.w.abs().clamp(0.0, 1.0)) * deg;
        final sgn = q.w < 0 ? -1 : 1;
        return '${a.toStringAsFixed(1)}deg@(${(q.x * sgn).toStringAsFixed(2)},'
            '${(q.y * sgn).toStringAsFixed(2)},${(q.z * sgn).toStringAsFixed(2)})';
      }

      final addPose = Map.of(s.pose);
      for (final j in sk.joints) {
        final ax = hx?.sample(j.name, tx, additive: true);
        final ay = hy?.sample(j.name, ty, additive: true);
        if (ax == null && ay == null) continue;
        final i = sk.indexOf(j.name)!;
        var acc = JointValue.identity();
        final ops = sk.jointOps[i];
        if (ax != null) acc = ops.combineAdditive(acc, ax);
        if (ay != null) acc = ops.combineAdditive(acc, ay);
        addPose[j.name] = ops.applyAdditive(s.pose[j.name]!, acc);
      }
      for (final n in ['root', 'spine1', 'head']) {
        final ax = hx?.sample(symbolOf(n), tx, additive: true);
        final ay = hy?.sample(symbolOf(n), ty, additive: true);
        print('    clip add $n: X(t=${tx.toStringAsFixed(3)}) '
            '${ax == null ? "-" : ang(ax.rotation)}  Y(t=${ty.toStringAsFixed(3)}) '
            '${ay == null ? "-" : ang(ay.rotation)}');
      }
      final hW2 = jointWorld(addPose, head);
      final fwd2 = hW2.getRotation() * Vector3(0, 0, 1);
      print('    head with look-at applied: fwd=${v3(fwd2)} '
          '(yaw change ${(math.atan2(fwd2.x, fwd2.z) * deg - math.atan2(fwd.x, fwd.z) * deg).toStringAsFixed(1)} deg)');
      for (final (label, w) in [('masked head', hW), ('head look-at on', hW2)]) {
        final (ye, pe, xe, yye) = solve(local(w, pEye), eyeLim);
        final f = 0.2870478 + (0.7211201 - 0.2870478) * (xe + 1) / 2;
        final g = 0.4071428 + (0.5999992 - 0.4071428) * (yye + 1) / 2;
        print('    stage2 eyes ($label): yaw ${ye.toStringAsFixed(1)} pitch '
            '${pe.toStringAsFixed(1)} -> x ${xe.toStringAsFixed(3)} y '
            '${yye.toStringAsFixed(3)}; eye clips at RightLeft '
            '${(f * 2).toStringAsFixed(3)} s, DownUp ${(g * 2).toStringAsFixed(3)} s');
      }
    }
  }
}
