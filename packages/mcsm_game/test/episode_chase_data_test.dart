@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The Ep101 episode slice: `$MCSM_EP101_SLICE`, or its place on the drive.
final episodePath =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

/// Episode M4 (REPORT-episode Q5): the chase scenes play on S1's own logic
/// with the group's route (apps/mcsm_player/tool/routes/ep101_chase.json)
/// and the autopilot — TownFairDestroyed from its debug-menu entry through
/// WildernessTile to SceneOpen(adv_theNetherArrival), with no death.
void main() {
  final route = File(
    '${Directory.current.path}/../../apps/mcsm_player/tool/routes/'
    'ep101_chase.json',
  ).readAsStringSync();
  final skip = File('$episodePath/manifest.json').existsSync()
      ? false
      : 'no episode slice at $episodePath';

  /// Runs [s] with [script] and the autopilot until [scene] opens or
  /// [limit] game seconds; the adv_ scenes opened, in order.
  List<String> play(GameSession s, String script, String scene, double limit) {
    s.controls.focused = true;
    final runner = InputScriptRunner(s, InputScript.parse(script));
    final pilot = Autopilot(s);
    bool open() => s.scenes.scene(scene)?.active ?? false;
    while (!open() && s.runtime.time < limit) {
      runner.beforeTick();
      pilot.beforeTick();
      s.tick(1 / 30);
    }
    return [
      for (final l in s.runtime.log.lines)
        if (l['type'] == 'scene_open' && '${l['scene']}'.startsWith('adv_'))
          '${l['scene']}',
    ];
  }

  void expectClean(GameSession s, List<String> log) {
    expect([
      for (final MapEntry(:key, :value) in s.lua.api.coverage().entries)
        if (!value.$2 && value.$1 > 0) key,
    ], isEmpty);
    expect(log.where((l) => l.contains('not implemented')), isEmpty);
    final chores = {
      for (final l in s.runtime.log.lines)
        if (l['type'] == 'chore_start') '${l['file']}',
    };
    // No failure branch was taken and nobody died.
    expect(chores.where((c) => c.toLowerCase().contains('_fail')), isEmpty);
    expect(
      s.runtime.log.lines.where(
        (l) => l['type'] == 'scene_open' && l['scene'] == 'ui_death.scene',
      ),
      isEmpty,
    );
  }

  test(
    'TownFairDestroyed (debug entry, Act 2) → WildernessTile → '
    'SceneOpen(adv_theNetherArrival) on the chase route',
    () {
      final log = <String>[];
      final s = GameSession(episodePath, log: log.add, timeSeed: fixedTimeSeed)
        ..bootDebugScene(
          'Minecraft101',
          'TownFairDestroyed',
          logic: {'Act': 2.0},
        );
      final opened = play(s, route, 'adv_theNetherArrival', 500);
      expect(opened, [
        'adv_townFairDestroyed.scene',
        'adv_wildernessTile.scene',
        'adv_theNetherArrival.scene',
      ]);
      expectClean(s, log);
      final chores = {
        for (final l in s.runtime.log.lines)
          if (l['type'] == 'chore_start') '${l['file']}',
      };
      // The player's beats: the climb, Petra grabbed, the portal lit,
      // Gabriel chosen.
      expect(
        chores,
        containsAll([
          'env_townFairDestroyed_cs_chickens_1.chore',
          'env_townFairDestroyed_use_handPetra_1.chore',
          'env_wildernessTile_use_portal_1.chore',
          'env_wildernessTile_cs_bigChoice_1.chore',
        ]),
      );
    },
    timeout: const Timeout(Duration(minutes: 15)),
    skip: skip,
  );

  // The shipped "Wilderness Tile - Tower" entry (cs_theTower): the tentacle
  // agent prompt (obj_logicalTentacle on a tentacle bone) by the autopilot.
  test(
    'WildernessTile - Tower (debug entry) → SceneOpen(adv_theNetherArrival)',
    () {
      final log = <String>[];
      final s = GameSession(episodePath, log: log.add, timeSeed: fixedTimeSeed)
        ..bootDebugScene(
          'Minecraft101',
          'WildernessTile',
          logic: {'Act': 2.0, '2 - Reached Tower': true},
        );
      const tower = '''[
        {"scene": "adv_wildernessTile", "at": 30.0, "aim": "obj_logicalPortal"},
        {"scene": "adv_wildernessTile", "at": 30.4, "key": "0x1080"},
        {"scene": "adv_wildernessTile", "at": 144.9, "aim": "Gabriel"},
        {"scene": "adv_wildernessTile", "at": 145.3, "key": "0x1080"}
      ]''';
      final opened = play(s, tower, 'adv_theNetherArrival', 300);
      expect(opened, [
        'adv_wildernessTile.scene',
        'adv_theNetherArrival.scene',
      ]);
      expectClean(s, log);
    },
    timeout: const Timeout(Duration(minutes: 10)),
    skip: skip,
  );
}
