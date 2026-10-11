// Probe: run the D1 driver headless and print what our runtime gives the sword
// agent (and the other prop agents of interest) at a few times: mover, weight,
// additive mover, Runtime: Visible, Scene: Location Info. Also lists the
// engine problems that mention swords or agents without skeletons.
//
// Run from the repo root (uses the workspace package config):
//   dart run research/2026-10-11/sp3f/probe_sword_state.dart [slice dir]
// No game data is embedded here; it reads the converted slice on the drive.
import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

Future<void> main(List<String> args) async {
  final slice = args.isNotEmpty
      ? args.first
      : '/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse';
  final rt = Runtime(SliceIndex(slice));
  final task = rt.scheduler.start(() => runD1(rt));
  const watch = [
    'obj_swordWooden',
    'obj_redstonePile',
    'obj_standArmor',
    'obj_circuitRedstone',
    'obj_pumpkinForestTreehouseA',
  ];
  const at = [1.0, 3.0, 6.0, 8.4, 9.0, 10.5, 12.0, 14.0, 20.0, 26.0, 33.0, 40.0, 45.0];
  var next = 0;
  final everDriven = <String>{};
  while (!task.isDone && rt.time < 90) {
    await rt.tick(1 / 60);
    everDriven.addAll(rt.states.keys);
    if (next < at.length && rt.time >= at[next] - 1e-9) {
      print('--- t=${rt.time.toStringAsFixed(3)}  chores: '
          '${rt.engine.playing.map((c) => c.data.name).join(', ')}');
      for (final a in watch) {
        final s = rt.states[a];
        final p = rt.properties(a);
        String fmt(JointValue? v) => v == null
            ? '-'
            : 't=(${v.translation.x.toStringAsFixed(4)}, '
                  '${v.translation.y.toStringAsFixed(4)}, '
                  '${v.translation.z.toStringAsFixed(4)}) '
                  'q=(${v.rotation.x.toStringAsFixed(4)}, '
                  '${v.rotation.y.toStringAsFixed(4)}, '
                  '${v.rotation.z.toStringAsFixed(4)}, '
                  '${v.rotation.w.toStringAsFixed(4)})';
        print('  $a: driven=${s != null} mover=${fmt(s?.mover)} '
            'w=${s?.moverWeight.toStringAsFixed(3)} add=${fmt(s?.moverAdditive)} '
            'visible=${p['Runtime: Visible']} '
            'chorePropKeys=${s?.properties.keys.toList()}');
      }
      next++;
    }
  }
  print('=== agents ever in rt.states (${everDriven.length}):');
  print((everDriven.toList()..sort()).join(', '));
  print('=== engine problems mentioning sword/skeleton/lookAt (of ${rt.engine.problems.length}):');
  for (final p in rt.engine.problems) {
    final l = p.toLowerCase();
    if (l.contains('sword') || l.contains('skeleton') || l.contains('lookat') || l.contains('not in the slice')) {
      print('  $p');
    }
  }
}
