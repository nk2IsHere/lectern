import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';

import 's2_plan_maker.dart';

/// S1's frame plan built from a replica [GameView] on this isolate (the
/// renderer merge's M3): the runtime frame source over the replica with
/// the slice's particle emitters, the shown scene's look ([LookFrame]: its
/// lights, keys and probes) and S1's builder (TtFrameBuilder). The 3D frame
/// only, so far: S1's UI scenes are not in its plans yet.
class S1PlanMaker implements PlanMaker {
  S1PlanMaker._(this.view, this.slice, this.builder, this.source, this._fx);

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
    );
    final source = RuntimeFrameSource(
      view.runtime,
      // A hidden shown scene (the pause menu's SceneHide) draws no 3D view.
      cameraView: () => view.shownHidden ? null : view.shownCamera,
    )..particleEmitters = particles;
    return S1PlanMaker._(view, slice, TtFrameBuilder(slice), source, particles);
  }

  final GameView view;
  final String slice;
  final TtFrameBuilder builder;
  final RuntimeFrameSource source;
  final RuntimeParticles _fx;

  /// Each shown scene's look, made when it is first shown.
  final _frames = <String?, LookFrame>{};

  // S1's look keys: the agent's properties, then the slice's static values
  // (as the player's look reads them).
  Object? _valueOf(String agent, String key) =>
      view.runtime.properties(agent)[key] ??
      view.runtime.slice.agentValue(agent, key);

  LookFrame _frame(String? scene) => _frames.putIfAbsent(scene, () {
    final peek = SceneLook.read(view.runtime.slice, _valueOf, scene: scene);
    return LookFrame(
      view.runtime.slice,
      _valueOf,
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
    // The emitters on the game's step, as the look's particle binding
    // steps them.
    _fx.step(step);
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
