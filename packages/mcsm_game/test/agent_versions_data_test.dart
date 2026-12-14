@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:test/test.dart';

/// The frame source's agent numbers and versions over BeaconTown's free
/// walk: every agent has its own number, a world that holds bit for bit
/// keeps its place version and one that moved gets a new one, and an
/// agent without a skeleton keeps its pose version.
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = SliceOverlays.playable(slice)
      ? false
      : 'no Ep201 slice at $slice';

  test('numbers and versions follow the agents\' worlds and poses', () {
    late final GameSession g;
    g = GameSession(
      slice,
      log: (_) {},
      time: () => fixedTimeSeed + g.clock.floor(),
    );
    g.bootDebugEntry(
      g.bootEpisodeSet,
      'BeaconTown',
      "LogicSet('1 - Jump To Beacontown Freewalk', true)",
    );
    for (var i = 0; i < 600; i++) {
      g.tick();
    }
    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: () => const CameraView('cam_cutsceneChore', 50),
      scene: 'adv_beaconTown.scene',
    );
    final agents = source.agents;
    expect({for (final a in agents) a.id}.length, agents.length);
    expect(agents.every((a) => a.id >= 0), isTrue);
    final worlds = [for (final a in agents) Float32List.fromList(a.world)];
    final places = [for (final a in agents) a.placeVersion];
    final poses = [for (final a in agents) a.poseVersion];
    for (var i = 0; i < 30; i++) {
      g.tick();
    }
    final now = source.agents;
    expect(identical(now, agents), isTrue, reason: 'the same agents');
    var held = 0, moved = 0;
    for (var i = 0; i < now.length; i++) {
      final a = now[i];
      final bits = Int32List.sublistView(a.world);
      final had = Int32List.sublistView(worlds[i]);
      var same = true;
      for (var k = 0; k < 16; k++) {
        if (bits[k] != had[k]) same = false;
      }
      if (same) {
        held++;
        expect(a.placeVersion, places[i], reason: '${a.name} held');
      } else {
        moved++;
        expect(a.placeVersion, isNot(places[i]), reason: '${a.name} moved');
      }
      if (a.bones == null) {
        expect(a.poseVersion, poses[i], reason: '${a.name} has no pose');
      }
    }
    expect(held, greaterThan(0));
    expect(moved, greaterThan(0));
  }, skip: skip);
}
