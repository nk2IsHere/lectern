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

/// Every animation-valued WalkAnimator base layer in Ep101 (the animals'
/// and monsters' idles and faces: pigs, chickens, chicks, sheep, squids,
/// zombies, creepers, endermen, the Skeleton …) plays its clip on its owner
/// (0x6dd5e6, 0x6dd9fa, 0x6de3aa): the slicer has each clip for the
/// owner's skeleton, and nothing is logged.
void main() {
  test(
    'Ep101: every animation-valued base layer loops its clip on its owner',
    () {
      final rt = Runtime(SliceIndex(episodePath));
      final played = <String>{};
      var slots = 0;
      for (final a in rt.slice.allAgents) {
        if (a.kind != 'character') continue;
        // Name-only lookups answer this entry (two scenes can share a name).
        rt.slice.liveAgent = (n) => n == a.name.toLowerCase() ? a : null;
        for (final k in Runtime.baseLayerKeys) {
          final v = rt.slice.agentValueOf(a, k);
          final anm = Runtime.baseLayerAnim(v);
          if (anm == null) continue;
          slots++;
          final h = rt.startBaseLayer(a.name, k, v);
          expect(h, isNotNull, reason: '${a.scene} ${a.name} $k $anm');
          final l = rt.engine.clipLayers.last;
          expect((l.agent, l.anm), (a.name, anm));
          expect(h!.controller.looping, isTrue);
          expect(h.length, greaterThan(0));
          expect(h.priority, k == 'Walk Animation - Idle Face' ? -1001 : -1000);
          played.add('${a.name.replaceAll(RegExp(r'\d+$'), '')}:$anm');
          h.kill();
        }
      }
      rt.slice.liveAgent = null;
      expect(slots, greaterThanOrEqualTo(169));
      expect(rt.log.lines.where((l) => l['type'] == 'warning'), isEmpty);
      expect(rt.engine.clipLayers, isEmpty);
      expect(
        played,
        containsAll([
          'Pig:skM5_idle_pigStandA.anm',
          'Pig:pig_face_default.anm',
          'Chicken:skM0_idle_chickenStandA.anm',
          'Chicken:chicken_face_default.anm',
          'Creeper:skM0_idle_creeperStandA.anm',
        ]),
      );
    },
    skip: File('$episodePath/manifest.json').existsSync()
        ? false
        : 'no episode slice at $episodePath',
  );
}
