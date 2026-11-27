import 'package:flutter/foundation.dart' show kDebugMode;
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
    // Our own programs load in a release build (RenderHost).
    final builder = FrameBuilder(
      LookPasses(slice)
        ..ownPrograms = !kDebugMode
        ..skinOnce = !kDebugMode && skinOnceCooked(slice),
    );
    return LookPlanMaker._(view, slice, builder, source, particles);
  }

  final GameView view;
  final String slice;
  final FrameBuilder builder;
  final RuntimeFrameSource source;
  final RuntimeParticles _fx;

  /// Each shown scene's look, made when it is first shown.
  final _frames = <String?, LookFrame>{};

  /// S1's look keys in [scene]: the agent's properties, then its static
  /// values, through its entry in that scene where the slice tags them (an
  /// episode's agents share names across scenes), as the player's look
  /// reads them.
  ValueOf _valuesIn(String? scene) {
    final slice = view.runtime.slice;
    return (agent, key) {
      final e = scene == null ? null : slice.agent(agent, scene: scene);
      return view.runtime.properties(agent, entry: e)[key] ??
          (e == null
              ? slice.agentValue(agent, key)
              : slice.agentValueOf(e, key));
    };
  }

  LookFrame _frame(String? scene) => _frames.putIfAbsent(scene, () {
    final valueOf = _valuesIn(scene);
    final peek = SceneLook.read(view.runtime.slice, valueOf, scene: scene);
    final index = view.runtime.slice;
    return LookFrame(
      index,
      valueOf,
      // An agent's look is re-read only when its property sets moved (the
      // slice's values are fixed), as the look's hosts re-read it.
      versionOf: (agent) => view.runtime
          .agentSet(
            agent,
            entry: scene == null ? null : index.agent(agent, scene: scene),
          )
          .deepVersion,
      sceneName: scene,
      probes: peek.probeFile == null
          ? null
          : ProbeSet.load(slice, peek.probeFile!),
    );
  });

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
    final active = [
      for (final s in view.active)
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
        LookView(over[i].$1, v, _frame(over[i].$1), ui: over[i].$3),
    ];
    builder.look
      ..shown = _frame(shown)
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

  // Of the run's render settings S1's frame takes the render scale.
  @override
  set prefs(RenderPrefs prefs) => builder.prefs = prefs;
}
