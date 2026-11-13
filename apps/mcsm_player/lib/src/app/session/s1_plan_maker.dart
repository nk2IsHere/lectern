import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';

import 's2_plan_maker.dart';

/// S1's frame plan built from a replica [GameView] on this isolate (the
/// renderer merge's M3): the runtime frame source over the replica with
/// the slice's particle emitters, the shown scene's look ([LookFrame]: its
/// lights, keys and probes) and S1's builder (TtFrameBuilder). The 3D frame
/// only, so far: S1's UI scenes are not in its plans yet.
class S1PlanMaker implements PlanMaker {
  S1PlanMaker._(this.view, this.slice, this.builder, this.source, this._fx)
    : _fxAt = view.runtime.time;

  static Future<S1PlanMaker> open(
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
    )..particleEmitters = particles;
    return S1PlanMaker._(view, slice, TtFrameBuilder(slice), source, particles);
  }

  final GameView view;
  final String slice;
  final TtFrameBuilder builder;
  final RuntimeFrameSource source;
  final RuntimeParticles _fx;

  /// The game time the emitters were last stepped to (from the session's
  /// start: a capture builds only its shots).
  double _fxAt;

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
    return LookFrame(
      view.runtime.slice,
      valueOf,
      sceneName: scene,
      probes: peek.probeFile == null
          ? null
          : ProbeSet.load(slice, peek.probeFile!),
    );
  });

  @override
  S2Built make(double step, double? aspect, [(int, int)? window]) {
    if (window != null) {
      builder
        ..width = window.$1
        ..height = window.$2;
    } else if (aspect != null) {
      builder
        ..width = (720 * aspect).round()
        ..height = 720;
    }
    // The emitters on the game's frames, as the look's particle binding
    // steps them: the game time since the last build, a 60 Hz frame at a
    // time (a skipped build's frames carried in would stretch the streaks).
    final now = view.runtime.time;
    var dt = now - _fxAt;
    _fxAt = now;
    while (dt > 1e-9) {
      final s = math.min(dt, 1 / 60);
      _fx.step(s);
      dt -= s;
    }
    source
      ..scene = view.bottomScene
      ..step = step;
    return S2Built(builder.build(source, _frame(source.scene)));
  }

  @override
  List<DrawPlan> sceneDraws(String scene) => const [];

  @override
  (List<DrawPlan>, bool) warmNext(String scene, double budgetMs) =>
      (const [], true);

  @override
  set prefs(RenderPrefs prefs) {}
}
