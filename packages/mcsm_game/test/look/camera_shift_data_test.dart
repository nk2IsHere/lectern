@Tags(['slicedata'])
library;

import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// A scene whose light is baked draws with the camera that a mod or a
/// developer moved, not with that of the camera's agent.
void main() {
  final slice = convertedSlice('ep101_male', season: 's1');

  test('a moved camera shows in the plan', () async {
    final g = GameSession(
      slice,
      timeSeed: fixedTimeSeed,
      dt: 1 / 60,
      log: (_) {},
    )..controls.focused = true;
    g.bootDebugEntry(g.bootEpisodeSet, 'ForestTreehouse', null);
    while (g.runtime.time < 1) {
      g.tick(1 / 60);
    }
    final shown = firstDrawn3dScene(g.runtime.slice, [
      for (final s in g.scenes.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ])!;
    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: () {
        final cam = g.scenes.scene(shown)?.camera;
        if (cam == null) return null;
        final clip = cameraClipPlanes(g, cam);
        return CameraView(
          cam.name,
          cameraFov(g, cam),
          near: clip.near,
          far: clip.far,
        );
      },
      step: 1 / 60,
    )..scene = shown;
    final builder = FrameBuilder(LookPasses(slice))..look.shown = shown;

    // The camera's transform is at the start of the block of the vertices.
    Float32List transform(CameraShift? shift) {
      source
        ..shift = shift
        ..moveCamera();
      final plan = builder.build(source)!;
      for (final p in plan.passes) {
        if (p is! RenderPassPlan || p.name != 'main') continue;
        for (final d in p.allDraws) {
          if (d.vertexResources.blocks['FrameInfo'] case final b?) {
            return Float32List.fromList(
              Float32List.sublistView(plan.block(b), 0, 64),
            );
          }
        }
      }
      throw StateError('no draw with the camera');
    }

    final own = transform(null), at = source.camera!;
    CameraPose pose(double up) => CameraPose.fromList([
      at.position[0],
      at.position[1] + up,
      at.position[2],
      ...at.rotation,
      0,
    ]);
    expect(transform(CameraShift(free: pose(0))), own);
    expect(transform(CameraShift(free: pose(3))), isNot(own));
    expect(transform(const CameraShift(up: 3)), isNot(own));
    expect(transform(null), own);
  }, skip: SliceOverlays.playable(slice) ? null : 'no slice at $slice');
}
