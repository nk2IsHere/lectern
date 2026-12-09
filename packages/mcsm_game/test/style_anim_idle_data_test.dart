@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A style guide's idle can be an animation: LLUNA-BODY's are all `.anm`
/// (formats/s2/chores.md "Style idles"). Lluna's body idle plays at −600 as
/// her other style idles do, so the pose under a cutscene's clips is her
/// standing idle when they fade, not the rest pose.
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = !(overlayGameFile(slice, 'manifest.json') != null)
      ? 'no Ep201 slice at $slice'
      : false;

  test('Lluna\'s StandA body idle loops at -600', () {
    final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed)
      ..bootDebugEntry('Minecraft201', 'RivalTown', null);
    for (var i = 0; i < 300; i++) {
      g.tick();
    }
    final idles = [
      for (final l in g.runtime.engine.clipLayers)
        if (l.agent == 'Lluna' && l.controller.priority == -600)
          (l.anm, l.controller.looping),
    ];
    expect(idles, [('skM5_idle_llunaStandA.anm', true)]);
  }, skip: skip);
}
