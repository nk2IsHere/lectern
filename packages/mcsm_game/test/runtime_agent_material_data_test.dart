@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// An agent the game makes at run time inherits its mesh's material runtime
/// keys as a scene agent does: the pause menu's legend button
/// (`ui_legendButton.prop`, made by Menu_Add) has
/// `material_ui_base - Move Mesh`, which LegendButton.lua's Resize sets to
/// centre its frame on the label (formats/s2/materials.md "Runtime
/// properties") [ORACLE2 ep201 BeaconTown free walk, the pause menu's
/// Settings: the frame round the icon and label].
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = (overlayGameFile(slice, 'manifest.json') != null)
      ? false
      : 'no Ep201 slice at $slice';

  test('AgentCreate from a mesh prop gives the agent its material keys', () {
    late final GameSession g;
    g = GameSession(
      slice,
      log: (_) {},
      time: () => fixedTimeSeed + g.clock.floor(),
    );
    g.bootDebugEntry(g.bootEpisodeSet, 'PreviouslyOnMC201', null);
    g.controls.focused = true;
    for (var i = 0; i < 3; i++) {
      g.tick();
    }
    final out = <Object?>[];
    for (final v in g.lua.sm.doString('''
      local a = AgentCreate("mcsm_test_legend", "ui_legendButton.prop")
      return tostring(a ~= nil), tostring(AgentHasProperty(a, "material_ui_base - Move Mesh"))
    ''')) {
      out.add(v);
    }
    expect(out.map((v) => '$v'), ['true', 'true']);
  }, skip: skip);
}
