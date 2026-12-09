@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _ep102 =
    Platform.environment['MCSM_EP102_SLICE'] ??
    convertedSlice('ep102_male', season: 's1');

/// Footsteps2 against the exe (see formats/telltale/sound-runtime.md,
/// "Footsteps (Footsteps2)"): the Magnus courtyard opening entered from the
/// debug menu plays Griefer5's default bank `FS_Stone_Walk_multi_03`
/// (83b86f0ae664d249) at volume 0.5 every 0.2 s, heels alternating;
/// Griefer6/7/11 step too but their banks are empty, so nothing plays
/// [ORACLE ep102 MagnusCourtyard opening].
void main() {
  test('Magnus courtyard opening: Griefer5 steps every 0.2 s with its bank, '
      'empty banks play nothing', () {
    final s = GameSession(_ep102, log: (_) {}, timeSeed: fixedTimeSeed)
      ..bootDebugScene(
        'Minecraft102',
        'MagnusCourtyard',
        logic: {'2 - Went To Magnus With Axel': true},
      )
      ..controls.focused = true;
    final steps = <Map<String, Object?>>[];
    while (s.runtime.time < 4) {
      s.tick(1 / 30);
      steps.addAll(
        s.runtime.footsteps.map(
          (f) => {
            'agent': f.agent,
            'event': f.event,
            'volume': f.volume,
            't': s.runtime.time,
          },
        ),
      );
    }
    final g5 = [
      for (final f in steps)
        if (f['agent'] == 'Griefer5') f,
    ];
    expect(g5.length, greaterThanOrEqualTo(15));
    for (final f in g5) {
      expect(f['event'], '83b86f0ae664d249');
      expect(f['volume'], closeTo(0.5, 1e-6));
    }
    for (var i = 1; i < g5.length; i++) {
      final dt = (g5[i]['t']! as double) - (g5[i - 1]['t']! as double);
      expect(dt, closeTo(0.2, 0.05));
    }
    expect(steps.where((f) => '${f['agent']}'.startsWith('Griefer6')), isEmpty);
  }, skip: Directory(_ep102).existsSync() ? null : 'no ep102 slice');
}
