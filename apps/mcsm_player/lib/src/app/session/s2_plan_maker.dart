import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';

/// One frame's build: its plan (null when no camera shows), the draws of
/// agents new to it for the runner to make ready first, the builder's
/// warnings and CPU time per pass group.
final class S2Built {
  const S2Built(
    this.plan, {
    this.potential = const [],
    this.warnings = const [],
    this.timings = const {},
  });
  final S2FramePlan? plan;
  final List<S2DrawPlan> potential;
  final List<String> warnings;
  final Map<String, double> timings;
}

/// S2's frame plan built from a replica [GameView]: the frame source the
/// checks compare with the oracle over the replica, and the frame builder
/// with what it keeps from frame to frame. The player runs it on its UI
/// isolate (an inline sim) or on the build isolate over a replica kept in
/// step with the UI's (S2BuildIsolate).
class S2PlanMaker {
  S2PlanMaker(this.view, S2ShaderIndex index, {S2RenderPrefs? prefs})
    : builder = S2FrameBuilder(index, prefs: prefs ?? const S2RenderPrefs()),
      source = S2RuntimeFrameSource(
        view.runtime,
        cameraView: () => view.shownCamera,
        // The drawn UI scenes with the draw answers' cameras, and their
        // texts as the player lays them out (S2's UI views).
        uiScenes: () => s2UiSceneViews(view.slice, [
          for (final s in view.active)
            (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
        ], (name) => view.cameras[name.toLowerCase()]),
        cursorOf: () => switch (view.cursorLook) {
          final look? when !view.cursorHidden => S2Cursor(
            x: view.cursor.x,
            y: view.cursor.y,
            texture: look.texture,
            size: look.size,
            offsetX: look.offsetX,
            offsetY: look.offsetY,
            color: look.color,
          ),
          _ => null,
        },
        screenQuadsOf: () => view.screenQuads,
        textOf: (name) => switch (view.findAgent(name)) {
          final a? => view.resolveText(a),
          null => null,
        },
        lineOf: (name) => switch (view.findAgent(name)) {
          final a? => view.textLineOf(a),
          null => null,
        },
        texturesOf: (name) => switch (view.findAgent(name)) {
          final a? => view.textureOverridesOf(a),
          null => null,
        },
      );

  final GameView view;
  final S2FrameBuilder builder;
  final S2RuntimeFrameSource source;

  /// The replica's current frame with a game step of [step] (a skipped
  /// frame's carried in), its back buffer shaped for a window of [aspect]
  /// when known.
  S2Built make(double step, double? aspect) {
    if (aspect != null) builder.fitBackBuffer(aspect);
    source
      ..scene = view.bottomScene
      ..step = step;
    final plan = builder.build(source);
    return S2Built(
      plan,
      potential: plan == null ? const [] : builder.potentialDraws,
      warnings: builder.warnings,
      timings: {...builder.timings},
    );
  }

  /// What every agent of [scene] could draw, shown or hidden
  /// (S2FrameBuilder.sceneDraws).
  List<S2DrawPlan> sceneDraws(String scene) {
    source
      ..scene = scene
      ..step = 0;
    return builder.sceneDraws(source);
  }
}
