import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart' show pulledDir;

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
  final FramePlan? plan;
  final List<DrawPlan> potential;
  final List<String> warnings;
  final Map<String, double> timings;
}

/// What a look host builds its plans with: S2's maker, or S1's
/// (s1_plan_maker.dart) on the same runner.
abstract interface class PlanMaker {
  /// The replica's current frame (S2PlanMaker.make).
  S2Built make(double step, double? aspect, [(int, int)? window]);

  /// What every agent of [scene] could draw (S2PlanMaker.sceneDraws).
  List<DrawPlan> sceneDraws(String scene);

  /// The next of [scene]'s draws to make ready (S2PlanMaker.warmNext).
  (List<DrawPlan>, bool) warmNext(String scene, double budgetMs);

  /// The run's own render settings anew.
  set prefs(RenderPrefs prefs);
}

/// S2's frame plan built from a replica [GameView]: the frame source the
/// checks compare with the oracle over the replica, and the frame builder
/// with what it keeps from frame to frame. The player runs it on its UI
/// isolate (an inline sim) or on the build isolate over a replica kept in
/// step with the UI's (S2BuildIsolate).
class S2PlanMaker implements PlanMaker {
  S2PlanMaker(this.view, ShaderIndex index, {RenderPrefs? prefs})
    : builder = FrameBuilder(index, prefs: prefs ?? const RenderPrefs())
        // The pulled passes (pulledDir, as S2LookHost decides them) take
        // their opaque batches as kept rows (the own-renderer design, R0c).
        ..rows = pulledDir(File(index.dir).parent.path) != null,
      source = RuntimeFrameSource(
        view.runtime,
        // A hidden shown scene (the pause menu's SceneHide) draws no 3D
        // view: the frame is its UI scenes alone.
        cameraView: () => view.shownHidden ? null : view.shownCamera,
        // The drawn UI scenes with the draw answers' cameras, and their
        // texts as the player lays them out (S2's UI views).
        uiScenes: () => s2UiSceneViews(view.slice, [
          for (final s in view.active)
            (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
        ], (name) => view.cameras[name.toLowerCase()]),
        cursorOf: () => switch (view.cursorLook) {
          final look? when !view.cursorHidden => GameCursor(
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
  final FrameBuilder builder;
  final RuntimeFrameSource source;

  @override
  set prefs(RenderPrefs prefs) => builder.prefs = prefs;

  /// The replica's current frame with a game step of [step] (a skipped
  /// frame's carried in), sized to a [window] of that many pixels when
  /// known (real time), else its back buffer shaped for a window of
  /// [aspect] around the 1280 × 720 view (captures).
  @override
  S2Built make(double step, double? aspect, [(int, int)? window]) {
    if (window != null) {
      builder.fitWindow(window.$1, window.$2);
    } else if (aspect != null) {
      builder.fitBackBuffer(aspect);
    }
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
  /// (FrameBuilder.sceneDraws): what its background warm-up has not
  /// listed yet, when one began ([warmNext]), then the agents it left out
  /// (made since it began, or found by a name the shown scene held then).
  @override
  List<DrawPlan> sceneDraws(String scene) {
    final early = <DrawPlan>[];
    var skip = const <String>{};
    if (_warms.remove(scene.toLowerCase()) case final w?) {
      early.addAll(w.next());
      skip = w.listed;
    }
    source
      ..scene = scene
      ..step = 0;
    final rest = builder.warmScene(source, skip: skip)?.next();
    return [...early, ...?rest];
  }

  /// Each scene's background warm-up (FrameBuilder.warmScene) until its
  /// switch, by lower-case file, each over a source and memos of its own: the
  /// drawn frames' source caches the shown scene's agents for the frame's
  /// time, and the hidden scene's agents share names with the shown
  /// scene's.
  final _warms = <String, SceneWarm>{};

  /// The next of [scene]'s draws to make ready while it is added and not
  /// shown, listed until [budgetMs] has passed (at least one agent's), and
  /// whether every agent is listed. The first call begins the warm-up from
  /// the shown camera; no camera: nothing, done.
  @override
  (List<DrawPlan>, bool) warmNext(String scene, double budgetMs) {
    final key = scene.toLowerCase();
    var w = _warms[key];
    if (w == null) {
      final own = RuntimeFrameSource(
        view.runtime,
        // A hidden shown scene (the pause menu's SceneHide) draws no 3D
        // view: the frame is its UI scenes alone.
        cameraView: () => view.shownHidden ? null : view.shownCamera,
        scene: scene,
        step: 0,
      );
      w = builder.warmScene(own, own: true);
      if (w == null) return (const [], true);
      _warms[key] = w;
    }
    final draws = w.next(budgetMs: budgetMs);
    return (draws, w.done);
  }
}
