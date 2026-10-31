@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

/// The treehouse's two triggers (REPORT-freewalk Q6b): Jesse overlaps both
/// from a few frames into the scene; at free walk the camera trigger has
/// pushed cam_nav_treeHouse and the chore trigger's depth thread runs.
void main() {
  test('both treehouse triggers enter early; free walk on the nav camera', () {
    final out = <String>[];
    final s = GameSession(
      slicePath,
      log: (_) {},
      timeSeed: fixedTimeSeed,
      onNewLua: (ctx) => ctx.vm.globals.set(
        'rec',
        LuaNative((L) {
          final n = L.getTop();
          out.add(
            [for (var i = 1; i <= n; i++) L.toLString(i) ?? 'nil'].join(' '),
          );
          return 0;
        }, 'rec'),
      ),
    )..boot();
    int? open;
    final entered = <String, int>{};
    for (var i = 0; i < 4900; i++) {
      s.tick();
      open ??=
          s.runtime.log.lines.any(
            (l) =>
                l['type'] == 'scene_open' &&
                l['scene'] == 'adv_forestTreehouse.scene',
          )
          ? s.frame
          : null;
      for (final t in s.triggers) {
        if (t.inside.any((a) => a.name == 'Jesse')) {
          entered.putIfAbsent(t.agent.name, () => s.frame);
        }
      }
    }
    s.runMain('''
      local scene = AgentGetScene("cam_nav_treeHouse")
      rec(AgentGetName(Camera_GetSceneCamera(scene)),
        AgentFind("trigger_chore_cam_nav_treeHouse").mChoreThread ~= nil,
        ThreadIsRunning(AgentFind("trigger_chore_cam_nav_treeHouse").mChoreThread))
    ''');
    // ignore: avoid_print
    print('open $open entered $entered out $out');
    expect(open, isNotNull);
    expect(entered.keys, [
      'trigger_cam_nav_treeHouse',
      'trigger_chore_cam_nav_treeHouse',
    ]);
    for (final f in entered.values) {
      expect(f - open!, inInclusiveRange(1, 6));
    }
    expect(out, ['cam_nav_treeHouse true true']);
  }, skip: sliceSkip);
}
