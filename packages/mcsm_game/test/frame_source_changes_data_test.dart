@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView, SliceIndex;
import 'package:test/test.dart';

/// A replica's frame source that makes only the changed agents' values
/// gives the values of a source that makes every agent's, over BeaconTown's
/// free walk.
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = SliceOverlays.playable(slice)
      ? false
      : 'no Ep201 slice at $slice';

  test('the changed agents\' walk gives every agent\'s values', () {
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
    final extractor = FrameExtractor(g);
    final view = GameView(
      SliceIndex(g.slice.root),
      store: extractor.simStore == null ? null : SimStoreReader(),
    );
    view.onInput = (op) => applyInput(g, [op]);
    RuntimeFrameSource source(SnapshotChanges? changes) => RuntimeFrameSource(
      view.runtime,
      cameraView: () => const CameraView('cam_cutsceneChore', 50),
      scene: 'adv_beaconTown.scene',
      changes: changes,
    );
    final changed = source(view.changes), every = source(null);
    var compared = 0, made = 0;
    for (var i = 0; i < 700; i++) {
      g.tick();
      view.apply(extractor.extract());
      if (i < 600) continue;
      final a = changed.agents, b = every.agents;
      expect(a.length, b.length);
      for (var k = 0; k < a.length; k++) {
        final x = a[k], y = b[k];
        final why = '${x.name} at frame $i';
        expect(x.name, y.name, reason: why);
        expect(x.keysVersion, y.keysVersion, reason: why);
        expect(identical(x.keysSet, y.keysSet), isTrue, reason: why);
        expect(x.visible, y.visible, reason: why);
        expect(x.meshes, y.meshes, reason: why);
        expect(x.text, y.text, reason: why);
        expect(
          Int32List.sublistView(x.world),
          Int32List.sublistView(y.world),
          reason: why,
        );
        expect(x.position, y.position, reason: why);
        expect(x.rotation, y.rotation, reason: why);
        if (x.madeAt == changed.walks) made++;
        compared++;
      }
    }
    expect(compared, greaterThan(0));
    // Most agents keep their values from one walk to the next: about a
    // quarter are made again a frame in this walk, most of them posed agents
    // whose pose records are new each frame.
    expect(made, lessThan(compared ~/ 3));
  }, skip: skip);
}
