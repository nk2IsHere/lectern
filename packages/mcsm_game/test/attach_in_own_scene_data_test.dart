@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Minecraft2.exe's Location Info finds its parent in its own scene first
/// (formats/s2/bindings.md "Scene swaps"): with the sea temple's interior
/// open, the centre added beside it hangs its `obj_swordPrismarineSoldier03`
/// on its own `Prismarine Soldiers03`, not on the interior's soldier of that
/// name, and keeps it there through the swap [ORACLE2 ep201 Sea Temple
/// Interior: data/evidence/origin/oracle/c.log].
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = !(overlayGameFile(slice, 'manifest.json') != null)
      ? 'no Ep201 slice at $slice'
      : false;

  test('the centre hangs its soldiers\' swords on its own soldiers', () {
    final g =
        GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed, dt: 1 / 30)
          ..bootDebugEntry(
            'Minecraft201',
            'SeaTempleInterior',
            "LogicSet('3 - Skip To Puzzleroom', true)",
          );
    for (var i = 0; i < 90; i++) {
      g.tick();
    }
    String lua(String c) => g.lua.sm.doString(c).join(' ');
    const centre = 'adv_seaTempleInteriorCenter.scene';
    const interior = 'adv_seaTempleInterior.scene';
    String parentScene() =>
        g.scenes
            .findAgentIn('obj_swordPrismarineSoldier03', centre)
            ?.parent
            ?.scene
            .name ??
        'none';
    lua(
      'ThreadStart(function() '
      'Game_PreloadAndAddScene("SeaTempleInteriorCenter", nil, nil) end)',
    );
    for (
      var i = 0;
      i < 300 && lua('return SceneIsActive("$centre")') != 'true';
      i++
    ) {
      g.tick();
    }
    expect(g.scenes.findAgentIn('Prismarine Soldiers03', interior), isNotNull);
    expect(parentScene(), centre);
    lua(
      'ThreadStart(function() '
      'Game_SwapScene("SeaTempleInteriorCenter.lua") end)',
    );
    for (var i = 0; i < 120; i++) {
      g.tick();
    }
    expect(lua('return SceneIsActive("$interior")'), 'false');
    expect(parentScene(), centre);
  }, skip: skip);
}
