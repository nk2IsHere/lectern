@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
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
      // ui_action: QTE_UI_Init's SceneAdd at agent setup (qte_montage), in
      // the slice.
      expect(s.scenes.active.map((x) => x.name), {
        'adv_forestTreehouse.scene',
        'logic.scene',
        'ui_action.scene',
        'ui_overlay.scene',
        'ui_dialog.scene',
        'ui_inventory.scene',
        'ui_subtitle.scene',
        // Reticle.lua's Callback_OnGameSceneOpen adds it.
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

  test("_system.lua's OverlayShowLoadingScreen(true) fades in GameApp.exe's "
      'loading screen, and the scene open hides it', () {
    final s = GameSession(slicePath, log: (_) {}, timeSeed: fixedTimeSeed)
      ..boot();
    // A slice cut before the walk took project_overlay.prop's overlays
    // has nothing to show.
    final has =
        (sliceGameFile(
          slicePath,
          'json/overlay/ui_loadingScreen.overlay.json',
        ) !=
        null);
    var most = 0.0, last = 0.0;
    for (var i = 0; i < 40; i++) {
      s.tick();
      last = s.screenOverlays.quads
          .where((q) => q.texture == null)
          .fold(0.0, (a, q) => a + q.color[3]);
      if (last > most) most = last;
    }
    // Called at the state's start (_system.lua) and on the scene open
    // (Callback.lua): bound, not stubs.
    expect(s.apiCalls['OverlayShowLoadingScreen'], greaterThanOrEqualTo(2));
    if (has) expect(most, greaterThan(0));
    expect(last, 0);
  }, skip: sliceSkip);
}
