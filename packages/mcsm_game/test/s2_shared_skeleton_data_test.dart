@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:test/test.dart';

/// BeaconTown's crowd extras play no chores of their own: each names
/// another extra in `Render Share Skeleton With Agent` and is skinned by
/// that agent's pose (formats/telltale/scene.md "Render Share Skeleton With
/// Agent"). BeaconPerson25 shares BeaconPerson9's, which sits on a ledge.
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = (overlayGameFile(slice, 'scenes/adv_beaconTown.fscene') != null)
      ? false
      : 'no Ep201 slice with BeaconTown at $slice';

  test('a sharer is skinned by the named agent\'s pose', () {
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
    bool idles() => g.runtime.engine.playing.any(
      (c) => c.data.name == 'adv_beaconTown_beaconPerson9_idle.chore',
    );
    for (var i = 0; i < 3000 && !idles(); i++) {
      g.tick();
    }
    expect(idles(), isTrue, reason: 'BeaconPerson9\'s idle');
    g.tick();
    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: () => const CameraView('cam_cutsceneChore', 50),
      scene: 'adv_beaconTown.scene',
    );
    final byName = {for (final a in source.agents) a.name: a};
    final sharer = byName['BeaconPerson25']!,
        source9 = byName['BeaconPerson9']!;
    final stem = g.runtime.slice.agent('BeaconPerson9')!.skeleton!;
    final palette = [
      for (final j in g.runtime.slice.skeleton(stem)!.joints) j.name,
    ];
    final shared = sharer.bones!(palette)!, own = source9.bones!(palette)!;
    expect(shared, own);
    // Not the rest pose: some joint moves away from identity rows.
    var moved = false;
    for (var k = 0; k < palette.length && !moved; k++) {
      for (var c = 0; c < 12; c++) {
        final identity = c % 5 == 0 ? 1.0 : 0.0;
        if ((shared[k * 12 + c] - identity).abs() > 1e-3) moved = true;
      }
    }
    expect(moved, isTrue, reason: 'BeaconPerson9 sits');
  }, skip: skip);
}
