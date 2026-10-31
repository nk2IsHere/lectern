@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

/// A Lua runtime error's text names its chunk and line ("x.lua:12: …").
final _luaError = RegExp(r'\.lua:\d+:|attempt to|bad typed value|not found$');

void main() {
  test(
    'boot reaches the treehouse: its scene, logic and UI scenes, ForestTreehouse()',
    () {
      final log = <String>[];
      final s = GameSession(slicePath, log: log.add, timeSeed: fixedTimeSeed)
        ..boot();
      for (var i = 0; i < 200; i++) {
        s.tick();
      }
      // ui_action: QTE_UI_Init's SceneAdd at agent setup (qte_montage;
      // REPORT-sp4f-montage Q2), in the slice since 4f.
      expect(s.scenes.active.map((x) => x.name), {
        'adv_forestTreehouse.scene',
        'logic.scene',
        'ui_action.scene',
        'ui_overlay.scene',
        'ui_dialog.scene',
        'ui_inventory.scene',
        'ui_subtitle.scene',
        // Reticle.lua's Callback_OnGameSceneOpen adds it (REPORT-input).
        'ui_reticle.scene',
      });
      // ForestTreehouse() starts the scene's dialog.
      expect(s.apiCalls['DlgRun'], 1);
      expect(s.dlg.instanceIds, hasLength(1));
      expect(
        log.where((l) => l.startsWith('ScriptError') && _luaError.hasMatch(l)),
        isEmpty,
      );
    },
    skip: sliceSkip,
  );
}
