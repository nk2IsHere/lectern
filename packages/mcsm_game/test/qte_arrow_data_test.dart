@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:test/test.dart';

/// QuickTimeEvent_UI.lua's QTE_UI_Init makes the in-world arrows with
/// AgentCreate from ui_quicktimeEvent_arrowCurved.prop, whose mesh is
/// skinned to the prop's `Skeleton File`: the created agent takes that
/// skeleton, so its mesh is posed and drawn (the armour's arrow QTEs in the
/// night treasure room drew nothing without it).
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip =
      sliceGameFile(slice, 'scenes/adv_orderHallTreasureRoomNight201.fscene') !=
          null
      ? false
      : 'no Ep201 slice with the night treasure room at $slice';

  test('a created agent takes its prop\'s skeleton', () {
    final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed)
      ..bootDebugEntry('Minecraft201', 'OrderHallTreasureRoomNight201', null);
    const arrow = 'ui_quicktimeEventInWorld_arrowLeft';
    for (var i = 0; i < 30 && g.runtime.slice.agent(arrow) == null; i++) {
      g.tick();
    }
    g.tick();
    expect(g.runtime.slice.agent(arrow)?.skeleton, 'ui_quicktimeEvent_arrow');
    // A rigid one (the face button prompts) stays without.
    expect(
      g.runtime.slice.agent('ui_quicktimeEventInWorld_promptLeft')?.skeleton,
      isNull,
    );
    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: () => const CameraView('cam_cutsceneChore', 50),
      scene: 'adv_orderHallTreasureRoomNight201.scene',
    );
    final a = source.agents.firstWhere((a) => a.name == arrow);
    expect(a.meshes, ['ui_quicktimeEvent_arrow']);
    final joints = [
      for (final j
          in g.runtime.slice.skeleton('ui_quicktimeEvent_arrow')!.joints)
        j.name,
    ];
    expect(a.bones!(joints), isNotNull);
  }, skip: skip);
}
