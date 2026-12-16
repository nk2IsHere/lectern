import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import 'game_cursor.dart';
import 'plan_maker.dart';

/// S1's frame plan built from a replica [GameView] on this isolate (the
/// renderer merge's M3): the runtime frame source over the replica with
/// the slice's particle emitters, the shown scene's look ([LookFrame]: its
/// lights, keys and probes) and S1's builder (LookPasses): the shown
/// 3D scene, then the UI scenes and other 3D scenes drawn over it.
class LookPlanMaker implements PlanMaker {
  LookPlanMaker._(this.view, this.slice, this.builder, this.source, this._fx) {
    // The emitters step on every game frame's own dt as this replica takes
    // it, paused or not, as the look's particle binding steps them (a
    // capture builds only its shots; the same steps keep the same random
    // draws).
    view.onApplied = (f) {
      _fx.frameApplied();
      if (f.dt > 0) _fx.step(f.dt);
    };
  }

  static Future<LookPlanMaker> open(
    GameView view,
    String slice, {
    void Function(String)? log,
  }) async {
    final particles = await RuntimeParticles.create(
      view.runtime,
      // A tagged entry (an episode scene's) is alive only as itself.
      (agent, entry) => entry.scene == null
          ? view.findAgent(agent) != null
          : view.isLive(entry),
      slice: slice,
      log: log,
      // Every scene's entries (an episode's share names); the live ones draw.
      agents: view.runtime.slice.allAgents,
    );
    final source = RuntimeFrameSource(
      view.runtime,
      changes: view.changes,
      // A hidden shown scene (the pause menu's SceneHide) draws no 3D view.
      cameraView: () => view.shownHidden ? null : view.shownCamera,
      // The texts as the game resolved them, and their lines' playback.
      textOf: (name) => switch (view.findAgent(name)) {
        final a? => view.resolveText(a),
        null => null,
      },
      lineOf: (name) => switch (view.findAgent(name)) {
        final a? => view.textLineOf(a),
        null => null,
      },
      // The Shader* texture calls.
      texturesOf: (name) => switch (view.findAgent(name)) {
        final a? => view.textureOverridesOf(a),
        null => null,
      },
      // The save indicator and the other screen overlays.
      screenQuadsOf: () => view.screenQuads,
      cursorOf: () => gameCursorOf(view),
    )..particleEmitters = particles;
    final builder = FrameBuilder(LookPasses(slice));
    return LookPlanMaker._(view, slice, builder, source, particles);
  }

  final GameView view;
  final String slice;
  final FrameBuilder builder;
  final RuntimeFrameSource source;
  final RuntimeParticles _fx;

  @override
  BuiltPlan make(double step, double? aspect, [(int, int)? window]) {
    if (window != null) {
      builder
        ..width = window.$1
        ..height = window.$2;
    } else if (aspect != null) {
      builder
        ..width = (720 * aspect).round()
        ..height = 720;
    }
    // The scenes the UI draws in their place are left out.
    final active = [
      for (final s in view.drawn)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ];
    // The shown 3D scene as the player picks it, then the UI scenes and the
    // other 3D scenes over it, each with its draw answer's camera.
    final shown = firstDrawn3dScene(view.slice, active);
    final over = layerSceneViews(
      view.slice,
      active,
      shown,
      (name) => view.cameras[name.toLowerCase()],
    );
    source
      ..scene = shown
      ..step = step
      ..uiScenes = (() => [for (final (n, c, _) in over) (n, c)]);
    final views = [
      for (final (i, v) in source.uiViews.indexed)
        LookView(over[i].$1, v, ui: over[i].$3),
    ];
    builder.look
      ..shown = shown
      ..views = views;
    return BuiltPlan(builder.build(source));
  }

  @override
  List<DrawPlan> sceneDraws(String scene) => const [];

  @override
  AheadChunk warmNext(String scene, double budgetMs) =>
      (const [], true, const []);

  @override
  void forgetAhead(String scene) {}

  @override
  void markSeen(String scene) {}

  @override
  String? readHidden(String scene) => null;

  // Of the run's render settings S1's frame takes the render scale.
  @override
  set prefs(RenderPrefs prefs) => builder.prefs = prefs;

  @override
  set hostHidden(Set<String> agents) =>
      source.hostHidden = agents.isEmpty ? null : agents.contains;
}
