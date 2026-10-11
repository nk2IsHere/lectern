// SP3g research aid: trace an agent's mover (absolute mix, weight, additive)
// and its pose root joint during D1 on the footage's path. Prints yaw (deg,
// about +Y) and position every [step] seconds in [from, to].
//   dart run research/2026-10-11/sp3g/la_mover_trace.dart Olivia 41 56 0.25
import 'dart:math' as math;

import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

double yaw(Quaternion q) {
  final f = q.asRotationMatrix() * Vector3(0, 0, 1);
  return math.atan2(f.x, f.z) * 180 / math.pi;
}

Future<void> main(List<String> args) async {
  final agent = args[0];
  final from = double.parse(args[1]), to = double.parse(args[2]);
  final step = double.parse(args[3]);
  final rt = Runtime(SliceIndex(
      '/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse'));
  final task = rt.scheduler.start(() => runD1(rt, pick: const D1Pick(1, 19)));
  var next = from;
  while (!task.isDone && rt.time < to) {
    await rt.tick(1 / 60);
    if (rt.time < next - 1e-9) continue;
    next += step;
    final s = rt.states[agent];
    final m = s?.mover;
    final root = s?.pose.values.first;
    print('${rt.time.toStringAsFixed(2)}  mover '
        '${m == null ? '-' : '${yaw(m.rotation).toStringAsFixed(1)} '
            '(${m.translation.x.toStringAsFixed(2)}, ${m.translation.z.toStringAsFixed(2)})'}'
        ' w ${s?.moverWeight.toStringAsFixed(2)}'
        ' add ${s?.moverAdditive == null ? '-' : yaw(s!.moverAdditive!.rotation).toStringAsFixed(1)}'
        ' rootJoint ${root == null ? '-' : yaw(root.rotation).toStringAsFixed(1)}');
  }
}
