// SP3g research aid: run D1 headless on the footage's path (choice 1 at 19 s)
// and print the chore starts/ends and camera cuts with runtime and footage
// times (footage t = 253.59 + runtime t). Reads the converted slice only.
//   dart run research/2026-10-11/sp3g/la_d1log.dart
import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

Future<void> main() async {
  final rt = Runtime(SliceIndex(
      '/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse'));
  final task = rt.scheduler.start(() => runD1(rt, pick: const D1Pick(1, 19)));
  while (!task.isDone && rt.time < 120) {
    await rt.tick(1 / 60);
  }
  for (final l in rt.log.lines) {
    final type = l['type'];
    if (type != 'chore_start' &&
        type != 'chore_end' &&
        type != 'camera' &&
        type != 'line_start') {
      continue;
    }
    final t = l['t'] as double;
    print('${t.toStringAsFixed(3)}\t${(253.59 + t).toStringAsFixed(2)}\t$type\t'
        '${l['file'] ?? l['name'] ?? l['text']}\t${l['priority'] ?? l['speaker'] ?? ''}');
  }
}
