@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

/// The treehouse free walk, played through the engine's own input path:
/// walking, the reticle on the chests and their verb icons, the trapdoor's
/// reveal and use, cs_letsRoll and cs_forestWalk (REPORT-freewalk Q7).
void main() {
  /// Free walk begins once the dialog ends (f ≈ 4777); [script] starts at
  /// frame 4900 (t ≈ 163.3 s at 1/30).
  GameSession play(
    String script,
    bool Function(GameSession s) until, {
    void Function(GameSession s)? each,
  }) {
    final s = GameSession(slicePath, log: (_) {}, timeSeed: fixedTimeSeed)
      ..boot()
      ..controls.focused = true;
    for (var i = 0; i < 4900; i++) {
      s.tick();
    }
    final r = InputScriptRunner(s, InputScript.parse(script));
    while (!until(s) && s.runtime.time < 230) {
      r.beforeTick();
      s.tick();
      each?.call(s);
    }
    return s;
  }

  test('W walks Jesse forward on the walk box', () {
    late Vec start;
    final s = play(
      '[{"at": 163.5, "hold": ["0x57", 1.0]}]',
      (s) => s.runtime.time > 165.5,
      each: (s) {
        if (s.frame == 4901) start = s.scenes.findAgent('Jesse')!.world.$1;
      },
    );
    final jesse = s.scenes.findAgent('Jesse')!;
    final end = jesse.world.$1;
    expect((end - start).length, greaterThan(2));
    expect(s.walkBoxesOf(jesse)!.findTri(end), greaterThanOrEqualTo(0));
    expect(end.y, closeTo(16, 0.01));
  }, skip: sliceSkip);

  test('the chests, the trapdoor and on into cs_forestWalk', () {
    const script = '''[
      {"at": 163.5, "aim": "obj_chestForestStageTreehouseB"},
      {"at": 164.0, "aim": "ui_reticle_icon1"},
      {"at": 164.3, "key": "0x1080"},
      {"at": 172.5, "hold": ["0x41", 1.2]},
      {"at": 174.5, "aim": "obj_chestForestStageTreehouseA"},
      {"at": 175.0, "aim": "ui_reticle_icon1"},
      {"at": 175.3, "key": "0x1080"},
      {"at": 182.5, "hold": ["0x44", 0.9]},
      {"at": 183.5, "hold": ["0x53", 1.4]},
      {"at": 185.0, "aim": "obj_logicalTrapDoor"},
      {"at": 186.0, "aim": "obj_logicalTrapDoor"},
      {"at": 186.5, "aim": "ui_reticle_icon1"},
      {"at": 186.8, "key": "0x1080"}
    ]''';
    bool started(GameSession s, String chore) => s.runtime.log.lines.any(
      (l) => l['type'] == 'chore_start' && l['file'] == chore,
    );
    bool? trapdoorShown;
    final s = play(
      script,
      (s) => started(s, 'env_forestTreehouse_cs_forestWalk_1.chore'),
      each: (s) {
        // Revealed once both chests are searched, before it is used.
        if (trapdoorShown == null && s.runtime.time >= 184) {
          final t = s.scenes.findAgent('obj_logicalTrapDoor')!;
          trapdoorShown =
              !t.hidden &&
              s.agentProps(t.name).get(symbolOfLua('Game Selectable'))?.value ==
                  true;
        }
      },
    );
    final order = [
      for (final l in s.runtime.log.lines)
        if (l['type'] == 'chore_start' &&
            (l['file'] as String).startsWith('env_forestTreehouse_'))
          l['file'],
    ];
    expect(
      order.skipWhile((f) => f != 'env_forestTreehouse_use_chestB_1.chore'),
      [
        'env_forestTreehouse_use_chestB_1.chore',
        'env_forestTreehouse_use_chestA_1.chore',
        'env_forestTreehouse_cs_letsRoll_1.chore',
        'env_forestTreehouse_cs_forestWalk_1.chore',
      ],
    );
    expect(trapdoorShown, isTrue);
    // The reveal swaps the chore trigger's chore: one restart (its key
    // callback is added once — PropertyHasKeyCallback's two-argument form).
    expect(
      s.runtime.log.lines.where(
        (l) =>
            l['type'] == 'chore_start' &&
            l['file'] ==
                'cam_nav_treeHouse_forestTreehouse_depthShowExit.chore',
      ),
      hasLength(1),
    );
    final lines = [
      for (final l in s.runtime.log.lines)
        if (l['type'] == 'line_start') l['text'],
    ];
    expect(lines, contains(startsWith('Shears. Definitely taking these.')));
    expect(lines, contains(startsWith('Hm. Flint and steel')));
  }, skip: sliceSkip);
}
