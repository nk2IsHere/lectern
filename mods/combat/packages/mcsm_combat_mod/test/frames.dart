// The frames of a session for the tests, as the renderer gets them.
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';

/// The frame of [g] as the renderer of its season builds it.
FramePlan frameOf(GameSession g, String slice) {
  String? shown() => firstDrawn3dScene(g.runtime.slice, [
    for (final s in g.scenes.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ]);
  final source = RuntimeFrameSource(
    g.runtime,
    cameraView: () {
      final cam = g.scenes.scene(shown() ?? '')?.camera;
      if (cam == null) return null;
      final clip = cameraClipPlanes(g, cam);
      return CameraView(
        cam.name,
        cameraFov(g, cam),
        near: clip.near,
        far: clip.far,
      );
    },
    texturesOf: (n) => switch (g.scenes.findAgent(n)) {
      final a? => g.textureOverridesOf(a),
      null => null,
    },
  )..scene = shown();
  final FramePlan? plan;
  if (sliceEngine(slice) == TracedExe.minecraft2) {
    final passes = EffectPasses(ShaderIndex.load(slice)!)..rows = true;
    plan = FrameBuilder(passes).build(source);
  } else {
    final look = LookPasses(slice)..shown = source.scene;
    plan = FrameBuilder(look).build(source);
  }
  return plan!;
}
