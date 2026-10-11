// Probe: where the sword would be if our runtime attached it as the exe does
// (obj_swordWooden → Jesse's wrist_R, local = the sword's absoluteNode), and
// where our player actually puts it today (a scene root, local = the same
// absoluteNode, i.e. near the world origin). Also tests whether the attached
// sword lies inside cam_olivia_OTS's view cone at t = 9, 10.5, 12 s.
//
// Everything is in the Telltale frame (no flutter mirror). World of a joint =
// mover ∘ pose locals up the skeleton parent chain (both from rt.states).
//
// Run from the repo root:
//   dart run research/2026-10-11/sp3f/probe_sword_world.dart [slice dir]
import 'dart:math' as math;

import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

// vector_math's Quaternion.rotated rotates by the conjugate, so everything
// goes through standard rotation matrices (Matrix4.compose).
Matrix4 m4(JointValue v) =>
    Matrix4.compose(v.translation, v.rotation, Vector3.all(1));

String v3(Vector3 v) =>
    '(${v.x.toStringAsFixed(3)}, ${v.y.toStringAsFixed(3)}, ${v.z.toStringAsFixed(3)})';

Future<void> main(List<String> args) async {
  final slice = args.isNotEmpty
      ? args.first
      : '/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse';
  final rt = Runtime(SliceIndex(slice));
  final task = rt.scheduler.start(() => runD1(rt));
  final sk = rt.slice.skeleton('skM1_jesse')!;
  Matrix4 jointWorld(String agent, String joint) {
    final s = rt.states[agent]!;
    var i = sk.indexOf(joint)!;
    final chain = <int>[];
    while (i >= 0) {
      chain.add(i);
      i = sk.joints[i].parent;
    }
    var w = m4(s.mover!);
    for (final j in chain.reversed) {
      w = w * m4(s.pose[sk.joints[j].name]!);
    }
    return w;
  }

  final wristR = symbolOf('wrist_R'); // 35f49fbb806ff800
  final head = symbolOf('head');
  const at = [3.0, 9.0, 10.5, 12.0];
  var next = 0;
  while (!task.isDone && rt.time < 15) {
    await rt.tick(1 / 60);
    if (next < at.length && rt.time >= at[next] - 1e-9) {
      next++;
      final gripV = rt.states['obj_swordWooden']!.mover!;
      final grip = gripV.translation;
      final wristM = jointWorld('Jesse', wristR);
      final swordM = wristM * m4(gripV);
      final wrist = wristM.getTranslation();
      final sword = swordM.getTranslation();
      final h = jointWorld('Jesse', head).getTranslation();
      final tip = swordM.transformed3(Vector3(0, 0, 0.5)); // 0.5 m along the sword's +Z
      print('t=${rt.time.toStringAsFixed(2)} camera=${rt.camera.current?.agent}');
      print('  Jesse wrist_R world      ${v3(wrist)}');
      print('  sword (attached) world   ${v3(sword)}  '
          '(|sword-wrist| = ${(sword - wrist).length.toStringAsFixed(3)} m)');
      print('  sword (ours, root) world ${v3(grip)}  '
          '(${(grip - wrist).length.toStringAsFixed(2)} m from the hand)');
      print('  sword +Z 0.5 m point     ${v3(tip)}');
      print('  Jesse head world         ${v3(h)}');
      final cam = rt.states['cam_olivia_OTS']?.mover;
      if (cam != null) {
        for (final fwdZ in [1.0, -1.0]) {
          final f = cam.rotation.asRotationMatrix().transformed(Vector3(0, 0, fwdZ));
          double ang(Vector3 p) {
            final d = (p - cam.translation)..normalize();
            return math.acos(d.dot(f).clamp(-1.0, 1.0)) * 180 / math.pi;
          }

          print('  cam_olivia_OTS fwd=${fwdZ > 0 ? '+Z' : '-Z'}: angle to head '
              '${ang(h).toStringAsFixed(1)}°, to wrist '
              '${ang(wrist).toStringAsFixed(1)}°, to attached sword '
              '${ang(sword).toStringAsFixed(1)}°, to its +Z 0.5 m point '
              '${ang(tip).toStringAsFixed(1)}°, to our sword '
              '${ang(grip).toStringAsFixed(1)}°');
        }
      }
    }
  }
}
