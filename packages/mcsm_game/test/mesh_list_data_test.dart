@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:test/test.dart';

/// An agent draws its `D3D Mesh` and every mesh of its `D3D Mesh List`:
/// the night treasure room's stand of Tim's armour sets the armour as its
/// mesh and a side piece as its list, and the exe draws both (formats/s2/
/// frame.md "Which batches draw").
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip =
      sliceGameFile(slice, 'scenes/adv_orderHallTreasureRoomNight201.fscene') !=
          null
      ? false
      : 'no Ep201 slice with the night treasure room at $slice';

  test('a stand draws its mesh and its mesh list', () {
    final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed)
      ..bootDebugEntry('Minecraft201', 'OrderHallTreasureRoomNight201', null);
    for (var i = 0; i < 3; i++) {
      g.tick();
    }
    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: () => const CameraView('cam_cutsceneChore', 50),
      scene: 'adv_orderHallTreasureRoomNight201.scene',
    );
    final byName = {for (final a in source.agents) a.name: a};
    expect(byName['obj_standArmorJ']!.meshes, [
      'obj_standArmorJ',
      'obj_standArmorJ_pasted',
    ]);
    // A list alone (a character) and a mesh alone (a stand) as before.
    expect(byName['obj_standArmorI']!.meshes, ['obj_standArmorI']);
    expect(byName['Jesse']!.meshes, isNotEmpty);
    expect(
      byName['Jesse']!.meshes.where((m) => m.startsWith('sk')),
      hasLength(byName['Jesse']!.meshes.length),
    );
  }, skip: skip);
}
