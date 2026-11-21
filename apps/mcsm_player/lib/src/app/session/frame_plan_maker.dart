import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart' show pulledDir;

import 'plan_maker.dart';

/// The exe passes' frame plan (S2's slices) built from a replica
/// [GameView]: the frame source the
/// checks compare with the oracle over the replica, and the frame builder
/// with what it keeps from frame to frame. The player runs it on its UI
/// isolate (an inline sim) or on the build isolate over a replica kept in
/// step with the UI's (BuildIsolate).
class FramePlanMaker implements PlanMaker {
  FramePlanMaker(this.view, ShaderIndex index, {RenderPrefs? prefs})
    : builder = FrameBuilder(index, prefs: prefs ?? const RenderPrefs())
        // The pulled passes (pulledDir, as RenderHost decides them) take
        // their opaque batches as kept rows (the own-renderer design, R0c).
        ..rows = pulledDir(File(index.dir).parent.path) != null,
      source = RuntimeFrameSource(
        view.runtime,
        // A hidden shown scene (the pause menu's SceneHide) draws no 3D
        // view: the frame is its UI scenes alone.
        cameraView: () => view.shownHidden ? null : view.shownCamera,
        // The drawn UI scenes with the draw answers' cameras, and their
        // texts as the player lays them out (S2's UI views).
        uiScenes: () => uiSceneViews(view.slice, [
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
        enlightenOf: () => view.enlightenMaps,
        dustersOf: () => view.dusterRequests,
        probeShOf: (name) => switch (view.findAgent(name)) {
          final a? => view.probeSH[a.data.index],
          null => null,
        },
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
  BuiltPlan make(double step, double? aspect, [(int, int)? window]) {
    if (window != null) {
      builder.fitWindow(window.$1, window.$2);
    } else if (aspect != null) {
      builder.fitBackBuffer(aspect);
    }
    source
      ..scene = view.bottomScene
      ..step = step;
    final plan = builder.build(source);
    return BuiltPlan(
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
    final rest = builder
        .warmScene(source, skip: skip, post: _firstFrame)
        ?.next();
    return [...early, ...?rest];
  }

  /// Each scene's background warm-up (FrameBuilder.warmScene) until its
  /// switch, by lower-case file, each over a source and memos of its own: the
  /// drawn frames' source caches the shown scene's agents for the frame's
  /// time, and the hidden scene's agents share names with the shown
  /// scene's.
  final _warms = <String, SceneWarm>{};

  /// The next of [scene]'s draws to make ready before it shows, listed
  /// until [budgetMs] has passed (at least one agent's), and whether every
  /// agent is listed: while the game has it open (added and not shown, or
  /// shown, after its switch) its agents as the game has them, from the
  /// shown camera, or the slice's camera while none shows; while the game
  /// has not opened it yet (a scene it is about to open), its agents as the
  /// slice gives them (SliceFrameSource); its agents count as seen, so the
  /// scene's first frames list no draws of theirs (a draw the game's setup
  /// changed is made ready by the warm-up after the open, or loads at its
  /// record).
  @override
  AheadChunk warmNext(String scene, double budgetMs) {
    final key = scene.toLowerCase();
    if (!view.active.any((s) => s.name.toLowerCase() == key)) {
      final w =
          _ahead[key] ??
          builder.warmScene(
            SliceFrameSource(view.slice, scene, prefs: () => source.prefs),
            own: true,
            post: _firstFrame,
          );
      if (w == null) return (const [], true, const []);
      _ahead[key] = w;
      final draws = w.next(budgetMs: budgetMs);
      // Listed whole: its keys and memos go.
      if (w.done) _ahead.remove(key);
      return (draws, w.done, w.takeComputes());
    }
    // Opened since: its own warm-up begins.
    _ahead.remove(key);
    var w = _warms[key];
    if (w == null) {
      final own = _OpenWarmSource(
        view.runtime,
        // A hidden shown scene (the pause menu's SceneHide) draws no 3D
        // view: the frame is its UI scenes alone.
        cameraView: () => view.shownHidden ? null : view.shownCamera,
        scene: scene,
        step: 0,
      );
      final made = builder.warmScene(own, own: true, post: _firstFrame);
      if (made == null) return (const [], true, const []);
      _warms[key] = w = made;
    }
    final draws = w.next(budgetMs: budgetMs);
    return (draws, w.done, w.takeComputes());
  }

  /// Each listing of a scene the game has not opened yet ([warmNext]), by
  /// lower-case file, until it is listed whole or opens.
  final _ahead = <String, SceneWarm>{};

  /// The memory census's line (MCSM_MEM_LOG).
  // alloc-cold: a diagnostics line now and then.
  String get census =>
      '${builder.census}; warms ${_warms.length}, ahead ${_ahead.length}, '
      'active ${view.active.length}';

  /// A prediction given back: its listing, if any, goes, so a later one
  /// lists the scene anew.
  @override
  void forgetAhead(String scene) => _ahead.remove(scene.toLowerCase());
}

/// An open scene's warm-up source: the shown camera, or the slice's camera
/// while none shows (a scene added under a menu or a black-out), so a
/// warm-up never ends with nothing listed for want of a camera.
class _OpenWarmSource extends RuntimeFrameSource {
  _OpenWarmSource(
    super.runtime, {
    required super.cameraView,
    super.scene,
    super.step,
  });

  @override
  CameraState? get camera => super.camera ?? SliceFrameSource.camera0;
}

/// MCSM_FIRST_FRAME=off: a scene's listing ahead leaves out its
/// FX_PostColor draws (the before, to compare; the runner's half is
/// FrameRunner.warmSome).
final _firstFrame = Platform.environment['MCSM_FIRST_FRAME'] != 'off';
