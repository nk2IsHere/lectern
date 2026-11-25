@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The Ep101 episode slice: `$MCSM_EP101_SLICE`, or its place on the drive.
final episodePath =
    Platform.environment['MCSM_EP101_SLICE'] ??
    convertedSlice('ep101', season: 's1');

/// The WalkAnimator's animation-valued base layers on S1's own Lua: entered
/// as the debug menu enters TownFairDestroyed (Ep101's chickens: `Walk
/// Animation - Idle` skM0_idle_chickenStandA.anm, `- Idle Face`
/// chicken_face_default.anm), each chicken's idle and face loop their clips
/// on the chicken at −1000 / −1001, bound to its scene; nothing is logged for
/// them (see formats/telltale/chore.md, "Animations owned by props").
void main() {
  test(
    'TownFairDestroyed: the chickens\' idle and face clips play on them',
    () {
      final s = GameSession(episodePath, log: (_) {}, timeSeed: fixedTimeSeed)
        ..bootDebugScene('Minecraft101', 'TownFairDestroyed')
        ..controls.focused = true;
      GameAgent? chicken;
      while (s.runtime.time < 60) {
        s.tick(1 / 30);
        chicken = s.scenes.scene('adv_townFairDestroyed')?.active ?? false
            ? s.scenes.findAgent('Chicken01')
            : null;
        // Its layers play while it is shown (the scene starts it hidden and
        // shows it a few frames in, as the exe's debug start does).
        if (chicken != null && !chicken.hidden) break;
      }
      expect(chicken, isNotNull);
      final c = chicken!;
      s.tick(1 / 30);
      final idle = c.baseLayers['Walk Animation - Idle']!;
      final face = c.baseLayers['Walk Animation - Idle Face']!;
      expect(
        [(idle.file, idle.priority), (face.file, face.priority)],
        [
          ('skM0_idle_chickenStandA.anm', -1000),
          ('chicken_face_default.anm', -1001),
        ],
      );
      expect(
        {
          for (final l in s.runtime.engine.clipLayers)
            if (l.agent == 'Chicken01') l.anm,
        },
        containsAll([
          'skM0_idle_chickenStandA.anm',
          'chicken_face_default.anm',
        ]),
      );
      final t0 = idle.time;
      s.tick(1 / 30);
      expect(idle.time, isNot(t0));
      expect(s.runtime.states['Chicken01'], isNotNull);
      expect([
        for (final l in s.runtime.log.lines)
          if (l['type'] == 'warning' && '${l['what']}'.contains('.anm'))
            l['what'],
      ], isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 10)),
    skip: File('$episodePath/manifest.json').existsSync()
        ? false
        : 'no episode slice at $episodePath',
  );
}
