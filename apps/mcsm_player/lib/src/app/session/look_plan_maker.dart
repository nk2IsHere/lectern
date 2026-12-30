import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show MemoryRoom;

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
      sim: view.store,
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
    _fx.beginBuild();
    source
      ..scene = shown
      ..step = step
      ..uiScenes = (() => [for (final (n, c, _) in over) (n, c)])
      ..moveCamera();
    final views = [
      for (final (i, v) in source.uiViews.indexed)
        LookView(over[i].$1, v, ui: over[i].$3),
    ];
    builder.look
      ..shown = shown
      ..views = views;
    final plan = builder.build(source);
    return BuiltPlan(
      plan,
      warnings: builder.warnings.length == _warned ? const [] : _newWarnings(),
      lookEntry: builder.passes.look?.passes.entry,
    );
  }

  /// The number of the builder's warnings that a frame had already.
  int _warned = 0;

  // alloc-cold: a warning for the first time
  List<String> _newWarnings() {
    final out = [...builder.warnings.skip(_warned)];
    _warned = builder.warnings.length;
    return out;
  }

  @override
  (List<DrawPlan>, bool) sceneDraws(String scene, {double? budgetMs}) =>
      (const [], true);

  @override
  AheadChunk warmNext(String scene, double budgetMs) =>
      (const [], true, const []);

  @override
  void forgetAhead(String scene) {}

  @override
  void markSeen(String scene) {}

  /// Reads the rig files of a switched scene's agents in the switch's hold,
  /// while memory is not short. The skinning of their first drawn frames
  /// takes them.
  @override
  String? readHidden(String scene) {
    final key = scene.toLowerCase();
    if (!view.active.any((s) => s.name.toLowerCase() == key)) return null;
    if (!_room.deep) return 'rigs of $scene not read ahead: ${_room.why}';
    final sw = Stopwatch()..start();
    final (rigs, bytes) = builder.look.readRigs(view.runtime.slice, scene);
    return 'rigs of $scene read ahead: $rigs rigs, ${bytes >> 10} KB, '
        '${(sw.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms';
  }

  final _room = MemoryRoom(minFreeMb: 512);

  // Of the run's render settings S1's frame takes the render scale.
  @override
  set prefs(RenderPrefs prefs) => builder.prefs = prefs;

  @override
  set hostHidden(Set<String> agents) =>
      source.hostHidden = agents.isEmpty ? null : agents.contains;

  @override
  set cameraShift(CameraShift? shift) => source.shift = shift;
}
