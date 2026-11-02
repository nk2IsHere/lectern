@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The Ep101 episode slice: `$MCSM_EP101_SLICE`, or its place on the drive.
final episodePath =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

/// Wilderness `cs_zombieDeathBlow2_1` keys the terrain meshes down for its
/// shot with transient absoluteNode values (flags 0x4100100): the Mover's
/// mixer +0x74 (0x7da840 at 0x7da99a), on top of the anchor for the frame
/// only (0x7daf10 step 4), emptied when the chore ends (0x7daad0). After the
/// shot the terrain is back at its scene placement (actors stand on it).
void main() {
  final skip = File('$episodePath/manifest.json').existsSync()
      ? false
      : 'no Ep101 slice at $episodePath';

  test('deathBlow2_1: meshesF at y −5 during the shot, back at −4 after; '
      'the foliage back at 0', () async {
    final rt = Runtime(SliceIndex(episodePath));
    const f = 'adv_wilderness_meshesF',
        g = 'adv_wilderness_meshesAFoliageGrass';
    expect(rt.world.local(f).translation.y, -4);
    final h = rt.playChore('env_wilderness_cs_zombieDeathBlow2_1.chore');
    var ended = false;
    h.controller.onStopped.add(() => ended = true);
    var t = 0.0;
    while (t < 1.0) {
      await rt.tick(1 / 30);
      t += 1 / 30;
    }
    expect(rt.world.local(f).translation.y, -5);
    expect(rt.world.local(f).translation.x, 134.5);
    expect(rt.world.local(g).translation.y, -1);
    for (var i = 0; i < 90 && !ended; i++) {
      await rt.tick(1 / 30);
    }
    expect(ended, isTrue);
    await rt.tick(1 / 30);
    expect(rt.world.local(f).translation.y, -4);
    expect(rt.world.local(f).translation.x, 134.5);
    expect(rt.world.local(g).translation.y, 0);
  }, skip: skip);
}
