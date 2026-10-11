// Probe v2 (SP3g look-at research): play D1 headless (the footage's path,
// choice 1 at 19 s) and evaluate the exe's look-at rule per character, now
// with the skeleton additive masks and the WalkAnimator's eyes priority.
//
// Rule (REPORT-lookat.txt §2): per Procedural_LookAt resource of the
// character's `Walk Animation - Eyes` chore (played by the WalkAnimator at
// priority -598, 0x6de4ec):
//  - target P = obj_lookAt<Name>[Eyes] world * (0, -0.25, 0);
//  - head (stage 0): d = head joint frame^-1 * P; yaw/pitch (0x828b96..);
//    clamp to [-170,170] x [-80,80]; x = yaw/170, y = pitch/80;
//    X/Y axis chores at (v+1)/2 * 2.6667 s; their additive clips are added
//    on top of the pose, scaled per joint by the additive masks of higher
//    priority entries (Π (1 - a·c·groupWeight), REPORT-chores §5);
//  - eyes (stage 2): the same against the head joint frame WITH the head
//    look-at applied, limits [-45,45] x [-20,20] (Olivia [-25,25]);
//    pupil slide from jesse_eyes_look*_add.anm at the eye chores' Time window.
//
// Prints, per time and character: the target, x/y, the mask factors on the
// Root/head/eye joints, the head's world yaw change, and how far (degrees) the
// head forward and the eye gaze miss the other character's face.
//
// Run from the repo root:
//   dart run research/2026-10-11/sp3g/la_probe_lookat2.dart [t ...]
// Research aid: reads the converted slice and the eye-curve dumps only.
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

const slicePath =
    '/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse';
const curveDir = '/Volumes/external/mcsm-data/research/2026-10-11/sp3g/lookat';

/// The WalkAnimator plays `Walk Animation - Eyes` at -598 (0x6de4ec ->
/// Chore::Play -> controller SetPriority 0x6edbdd). Masks in roots above it
/// apply to the look-at layers.
const eyesPriority = -598;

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

/// The same slice with every clip's additive layer removed: its runtime's
/// poses are the absolute (non-additive) mix, i.e. what SklNode "current"
/// (node+0x00/+0x10) holds and what stage 0 (0x824e00) measures from.
class AbsoluteSlice extends LookAtSlice {
  AbsoluteSlice(super.root);
  @override
  Clip? clip(String stem, String anm) {
    final c = super.clip(stem, anm);
    c?.additive.clear();
    return c;
  }
}

Matrix4 m4(JointValue v) =>
    Matrix4.compose(v.translation, v.rotation, Vector3.all(1));
String v3(Vector3 v) =>
    '(${v.x.toStringAsFixed(3)}, ${v.y.toStringAsFixed(3)}, ${v.z.toStringAsFixed(3)})';
const deg = 180 / math.pi;
typedef Lim = (double, double, double, double);

/// Solve (0x828b96..0x829366), one constraint, no rate limit.
(double, double, double, double) solve(Vector3 d, Lim c) {
  final hl2 = d.x * d.x + d.z * d.z;
  final hl = hl2 - 1e-20 >= 0 ? math.sqrt(hl2) : 1.0;
  var dot = d.z / hl;
  if (1 - dot < 0) dot = 1;
  final sx = d.x == 0 ? 0.0 : (d.x > 0 ? 1.0 : -1.0);
  var yaw = sx * math.acos(dot.clamp(-1.0, 1.0)) * deg;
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
  final cy = minLR == maxLR ? 0.0 : yaw.clamp(minLR, maxLR);
  final cp = minUp == maxUp ? 0.0 : pitch.clamp(minUp, maxUp);
  double norm(double a, double lo, double hi) {
    final v = a < 0
        ? (lo == 0 ? 0.0 : (a - lo) / -lo - 1)
        : (hi == 0 ? 1.0 : a / hi);
    return v.clamp(-1.0, 1.0);
  }

  return (cy, cp, norm(cy, minLR, maxLR), norm(cp, minUp, maxUp));
}

/// eye_L translation track from a la_anmdump curve file: (t, value) pairs.
List<(double, Vector3)> eyeCurve(String file) {
  final line = File(
    '$curveDir/$file',
  ).readAsLinesSync().firstWhere((l) => RegExp(r'^\s+eye_l\s+T ').hasMatch(l));
  return [
    for (final m in RegExp(
      r't=([0-9.]+):\(([-0-9.]+),([-0-9.]+),([-0-9.]+)\)',
    ).allMatches(line))
      (
        double.parse(m[1]!),
        Vector3(
          double.parse(m[2]!),
          double.parse(m[3]!),
          double.parse(m[4]!),
        ),
      ),
  ];
}

Vector3 sampleCurve(List<(double, Vector3)> c, double t) {
  if (t <= c.first.$1) return c.first.$2;
  for (var i = 0; i + 1 < c.length; i++) {
    final (t0, v0) = c[i];
    final (t1, v1) = c[i + 1];
    if (t <= t1) {
      final u = (t - t0) / (t1 - t0);
      return v0 + (v1 - v0) * u;
    }
  }
  return c.last.$2;
}

Future<void> main(List<String> args) async {
  final at = [for (final a in args) double.parse(a)];
  if (at.isEmpty) {
    at.addAll([2.5, 5.5, 8.5, 11.0, 12.9, 13.5, 14.5, 16.0, 17.5, 19.0]);
    at.addAll([21.0, 24.0, 26.0, 29.0, 33.0, 37.0, 43.0, 48.0, 53.0]);
  }
  at.sort();
  final slice = LookAtSlice(slicePath);
  final rt = Runtime(slice);
  final task = rt.scheduler.start(() => runD1(rt, pick: const D1Pick(1, 19)));
  final rtAbs = Runtime(AbsoluteSlice(slicePath));
  rtAbs.scheduler.start(() => runD1(rtAbs, pick: const D1Pick(1, 19)));
  // The Mover's anchor per agent, as the player binding keeps it
  // (scene_binding.dart / 0x7daf10): lerp toward the absolute mix by its
  // weight, then compose the additive mover part.
  final last = <String, JointValue>{};
  JointValue initial(String agent) {
    final a = slice.agent(agent);
    final t = (a?.json['translation'] as List?)?.cast<num>();
    final q = (a?.json['rotation'] as List?)?.cast<num>();
    if (agent.toLowerCase().startsWith('obj_lookat')) {
      return agent.toLowerCase().endsWith('eyes')
          ? JointValue.identity()
          : JointValue(Quaternion.identity(), Vector3(0, 1.5, 1.5));
    }
    return JointValue(
      q == null
          ? Quaternion.identity()
          : Quaternion(q[0].toDouble(), q[1].toDouble(), q[2].toDouble(),
              q[3].toDouble()),
      t == null
          ? Vector3.zero()
          : Vector3(t[0].toDouble(), t[1].toDouble(), t[2].toDouble()),
    );
  }

  JointValue blend(JointValue a, JointValue b, double w) {
    final qa = a.rotation, qb = b.rotation;
    final d = qa.x * qb.x + qa.y * qb.y + qa.z * qb.z + qa.w * qb.w;
    final s1 = d < 0 ? -w : w, s0 = 1 - w;
    final q = Quaternion(s0 * qa.x + s1 * qb.x, s0 * qa.y + s1 * qb.y,
        s0 * qa.z + s1 * qb.z, s0 * qa.w + s1 * qb.w)
      ..normalize();
    return JointValue(q, a.translation + (b.translation - a.translation) * w);
  }

  const chars = {
    'Jesse': ('skM1_jesse', (-45.0, 45.0, -20.0, 20.0), 'Olivia'),
    'Olivia': ('skM1_olivia', (-45.0, 45.0, -25.0, 25.0), 'Jesse'),
  };
  const headLim = (-170.0, 170.0, -80.0, 80.0);
  final rl = eyeCurve('curve_jesse_eyes_lookRightLeft_add.anm.txt');
  final du = eyeCurve('curve_jesse_eyes_lookDownUp_add.anm.txt');
  var next = 0;
  while (!task.isDone && next < at.length) {
    await rt.tick(1 / 60);
    await rtAbs.tick(1 / 60);
    for (final MapEntry(:key, :value) in rt.states.entries) {
      final k = key.toLowerCase();
      if (value.mover == null && value.moverAdditive == null) continue;
      var next = last[k] ?? initial(key);
      if (value.mover case final m?) {
        next = value.moverWeight >= 0.99999 ? m : blend(next, m, value.moverWeight);
      }
      if (value.moverAdditive case final add?) {
        next = const JointOps().applyAdditive(next, add);
      }
      last[k] = next;
    }
    if (rt.time < at[next] - 1e-9) continue;
    next++;
    print(
      '=== t=${rt.time.toStringAsFixed(3)} (footage '
      '${(253.59 + rt.time).toStringAsFixed(2)}) camera=${rt.camera.current?.agent}',
    );
    // Each character's head world position after its own look-at, for the
    // other's miss angle (computed in a first pass).
    final headAfter = <String, Vector3>{};
    final report = <String, List<String>>{};
    for (final pass in [0, 1]) {
      for (final MapEntry(key: c, value: (stem, eyeLim, other))
          in chars.entries) {
        final s = rt.states[c];
        final mv = last[c.toLowerCase()] ?? s?.mover;
        if (s == null || mv == null) continue;
        final sk = rt.slice.skeleton(stem)!;
        final charW = m4(mv);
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

        Vector3 local(Matrix4 w, Vector3 p) =>
            w.getRotation().transposed() * (p - w.getTranslation());

        // Masks: Π (1 - a·c·g_j) over additive-masking animation entries of
        // roots above the eyes chore's priority, nested group weights
        // multiplied along the path.
        final n = sk.joints.length;
        final mask = List<double>.filled(n, 1);
        final maskers = <String>{};
        void walkInst(ChoreInst ci, List<double> outer, String path) {
          for (final ai in ci.agents) {
            if (ai.sceneAgent.toLowerCase() != c.toLowerCase()) continue;
            for (final b in ai.bindings) {
              final w = b.contribution;
              if (w < 1e-5) continue;
              final gm = groupMask(b.resource.groupInclude, sk);
              if (gm.drop) continue;
              final gw = [
                for (var j = 0; j < n; j++) outer[j] * (gm.weights?[j] ?? 1),
              ];
              if (b.resource.kind == ResourceKind.chore && b.nested != null) {
                walkInst(b.nested!, gw, '$path>${b.resource.file}');
              } else if (b.resource.kind == ResourceKind.animation) {
                final a = 1 - b.additiveMix;
                if (a <= 1e-6) continue;
                for (var j = 0; j < n; j++) {
                  mask[j] *= 1 - (a * w * gw[j]).clamp(0.0, 1.0);
                }
                maskers.add(
                  '${b.resource.file}@${path.split('>').last}'
                  '(a${a.toStringAsFixed(2)} c${w.toStringAsFixed(2)})',
                );
              }
            }
          }
        }

        for (final r in rt.engine.playing) {
          if (r.controller.priority <= eyesPriority) continue;
          walkInst(r, List<double>.filled(n, 1), '${r.data.name}');
        }
        final headJ = symbolOf('head');
        final iHead = sk.indexOf(headJ)!, iRoot = 0;
        final iEye = sk.indexOf(symbolOf('eye_l'));

        final la = last['obj_lookat${c.toLowerCase()}'];
        final le = last['obj_lookat${c.toLowerCase()}eyes'];
        final laL = la ?? JointValue(Quaternion.identity(), Vector3(0, 1.5, 1.5));
        final leL = le ?? JointValue.identity();
        final tgtW = charW * m4(laL);
        final eyeW = tgtW * m4(leL);
        final pHead = tgtW.transformed3(Vector3(0, -0.25, 0));
        final pEye = eyeW.transformed3(Vector3(0, -0.25, 0));

        final hW = jointWorld(s.pose, headJ);
        // Stage 0 measures from the absolute pose (no additive layers).
        final absPose = rtAbs.states[c]?.pose ?? s.pose;
        final hWabs = jointWorld(absPose, headJ);
        final (y0, p0, x0, yy0) = solve(local(hWabs, pHead), headLim);
        final (yF, pF, _, _) = solve(local(hW, pHead), headLim);
        // Additive clips acting on this character now (full runtime).
        final adds = <String>{};
        void walkAdd(ChoreInst ci) {
          for (final ai in ci.agents) {
            for (final b in ai.bindings) {
              if (b.nested != null) walkAdd(b.nested!);
              if (ai.sceneAgent.toLowerCase() != c.toLowerCase()) continue;
              if (b.resource.kind != ResourceKind.animation) continue;
              if (b.contribution < 1e-3 || b.resource.file == null) continue;
              final cl = rt.slice.clip(stem, b.resource.file!);
              final hasHead = cl != null &&
                  (cl.additive.containsKey(headJ) ||
                      cl.additive.containsKey(sk.joints[0].name));
              if (hasHead) {
                adds.add('${b.resource.file}(c${b.contribution.toStringAsFixed(2)})');
              }
            }
          }
        }

        for (final r in rt.engine.playing) {
          walkAdd(r);
        }
        final tx = (x0 + 1) / 2 * 2.6666667, ty = (yy0 + 1) / 2 * 2.6666667;
        final hx = rt.slice.clip(
          stem,
          'skM1_minecraftGM_lookAtRightToLeft_add.anm',
        );
        final hy = rt.slice.clip(stem, 'skM1_minecraftGM_lookAtDownToUp_add.anm');
        final addPose = Map.of(s.pose);
        for (final (i, j) in sk.joints.indexed) {
          final ax = hx?.sample(j.name, tx, additive: true);
          final ay = hy?.sample(j.name, ty, additive: true);
          if (ax == null && ay == null) continue;
          final ops = sk.jointOps[i];
          var acc = JointValue.identity();
          if (ax != null) acc = ops.combineAdditive(acc, ax);
          if (ay != null) acc = ops.combineAdditive(acc, ay);
          acc = ops.scaleAdditive(acc, mask[i]);
          addPose[j.name] = ops.applyAdditive(s.pose[j.name]!, acc);
        }
        final hW2 = jointWorld(addPose, headJ);
        final f1 = hW.getRotation() * Vector3(0, 0, 1);
        final f2 = hW2.getRotation() * Vector3(0, 0, 1);
        final yawChange =
            (math.atan2(f2.x, f2.z) - math.atan2(f1.x, f1.z)) * deg;
        final headPos = hW2.getTranslation();
        if (pass == 0) {
          // Face point: head joint + 0.25 up (approx. eye height).
          headAfter[c] = hW2.transformed3(Vector3(0, 0.25, 0.1));
          continue;
        }
        final otherFace = headAfter[other];
        double miss(Vector3 fwd, Vector3 from) {
          if (otherFace == null) return double.nan;
          final to = (otherFace - from)..normalize();
          return math.acos(fwd.normalized().dot(to).clamp(-1.0, 1.0)) * deg;
        }

        final (ye, pe, xe, yye) = solve(local(hW2, pEye), eyeLim);
        final fx = 0.2870478 + (0.7211201 - 0.2870478) * (xe + 1) / 2;
        final fy = 0.4071428 + (0.5999992 - 0.4071428) * (yye + 1) / 2;
        final eyeMask = iEye == null ? 1.0 : mask[iEye];
        final slide =
            (sampleCurve(rl, fx * 2) + sampleCurve(du, fy * 2)) * eyeMask;
        // Gaze: head-local direction toward the eye target, clamped.
        final gy = ye / deg, gp = pe / deg;
        final gazeLocal = Vector3(
          math.sin(gy) * math.cos(gp),
          math.sin(gp),
          math.cos(gy) * math.cos(gp),
        );
        final gaze = hW2.getRotation() * gazeLocal;
        // Screen directions: the camera looks along its +Z, up +Y, and
        // screen-right is its -X (checked on the footage: Olivia left / Jesse
        // right in the cam_olivia_OTS shot at 17.5 s; Olivia right at 53 s).
        final camName = rt.camera.current?.agent;
        final camW = camName == null
            ? null
            : m4(last[camName.toLowerCase()] ?? initial(camName));
        String scr(Vector3 v) {
          if (camW == null) return '?';
          final l = camW.getRotation().transposed() * v;
          return 'scr(${l.x <= 0 ? "R" : "L"}${l.x.abs().toStringAsFixed(3)},'
              '${l.y >= 0 ? "U" : "D"}${l.y.abs().toStringAsFixed(3)},'
              '${l.z >= 0 ? "away" : "toward"}${l.z.abs().toStringAsFixed(2)})';
        }

        final iPivot = sk.indexOf(symbolOf('eyepivot_l'));
        final pivotRot = iPivot == null
            ? hW2.getRotation()
            : jointWorld(addPose, sk.joints[iPivot].name).getRotation();
        final camLine =
            '    screen: head at ${camW == null ? '?' : scr(headPos - camW.getTranslation())}; '
            'head fwd ${scr(f1)} -> ${scr(f2)}; pupil slide '
            '${scr(pivotRot * slide)}';
        report[c] = [
          '  $c: lookAt local ${la == null ? "default " : ""}${v3(laL.translation)}'
              ' eyes local ${le == null ? "default " : ""}${v3(leL.translation)}',
          '    (full-pose yaw ${yF.toStringAsFixed(1)} pitch ${pF.toStringAsFixed(1)}; '
              'head/root additive clips: ${adds.isEmpty ? 'none' : adds.join(', ')})',
          '    head(stage0, absolute pose) yaw ${y0.toStringAsFixed(1)} pitch ${p0.toStringAsFixed(1)}'
              ' -> x ${x0.toStringAsFixed(3)} y ${yy0.toStringAsFixed(3)}'
              ' (clip t ${tx.toStringAsFixed(3)}/${ty.toStringAsFixed(3)})'
              '  mask root ${mask[iRoot].toStringAsFixed(2)} head ${mask[iHead].toStringAsFixed(2)}'
              ' eye ${eyeMask.toStringAsFixed(2)}',
          '    head world yaw change ${yawChange.toStringAsFixed(1)} deg;'
              ' head fwd misses $other face by ${miss(f1, headPos).toStringAsFixed(1)}'
              ' (no look-at) -> ${miss(f2, headPos).toStringAsFixed(1)} deg (look-at)',
          '    eyes(stage2) yaw ${ye.toStringAsFixed(1)} pitch ${pe.toStringAsFixed(1)}'
              ' -> x ${xe.toStringAsFixed(3)} y ${yye.toStringAsFixed(3)};'
              ' anim t ${(fx * 2).toStringAsFixed(3)}/${(fy * 2).toStringAsFixed(3)};'
              ' pupil slide (${slide.x.toStringAsFixed(4)}, ${slide.y.toStringAsFixed(4)});'
              ' gaze misses $other face by ${miss(gaze, headPos).toStringAsFixed(1)} deg',
          camLine,
          if (maskers.isNotEmpty) '    masks: ${maskers.join(', ')}',
        ];
      }
    }
    for (final c in chars.keys) {
      if (report[c] case final r?) r.forEach(print);
    }
  }
}
