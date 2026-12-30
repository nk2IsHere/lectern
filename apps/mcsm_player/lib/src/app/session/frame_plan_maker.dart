import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show MemoryRoom;

import 'game_cursor.dart';
import 'plan_maker.dart';

/// The exe passes' frame plan (S2's slices) built from a replica
/// [GameView]: the frame source the
/// checks compare with the oracle over the replica, and the frame builder
/// with what it keeps from frame to frame. The player runs it on its UI
/// isolate (an inline sim) or on the build isolate over a replica kept in
/// step with the UI's (BuildIsolate).
class FramePlanMaker implements PlanMaker {
  FramePlanMaker(this.view, ShaderIndex index, {RenderPrefs? prefs})
    : passes = EffectPasses(index, prefs: prefs ?? const RenderPrefs())
        // The pulled passes (slicePulledSource, as RenderHost decides them)
        // take their opaque batches as kept rows (the own-renderer design,
        // R0c).
        ..rows = slicePulledSource(File(index.dir).parent.path) != null,
      source = RuntimeFrameSource(
        view.runtime,
        changes: view.changes,
        // A hidden shown scene (the pause menu's SceneHide) draws no 3D
        // view: the frame is its UI scenes alone.
        cameraView: () => view.shownHidden ? null : view.shownCamera,
        // The drawn UI scenes with the draw answers' cameras, and their
        // texts as the player lays them out (S2's UI views).
        // The scenes the UI draws in their place are left out.
        uiScenes: () => uiSceneViews(view.slice, [
          for (final s in view.drawn)
            (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
        ], (name) => view.cameras[name.toLowerCase()]),
        cursorOf: () => gameCursorOf(view),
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

  /// Minecraft2.exe's passes, and the one builder over them.
  final EffectPasses passes;
  late final builder = FrameBuilder(passes);
  final RuntimeFrameSource source;

  @override
  set prefs(RenderPrefs prefs) => builder.prefs = prefs;

  @override
  set hostHidden(Set<String> agents) =>
      source.hostHidden = agents.isEmpty ? null : agents.contains;

  @override
  set cameraShift(CameraShift? shift) => source.shift = shift;

  /// The replica's current frame with a game step of [step] (a skipped
  /// frame's carried in), sized to a [window] of that many pixels when
  /// known (real time), else its back buffer shaped for a window of
  /// [aspect] around the 1280 × 720 view (captures).
  @override
  BuiltPlan make(double step, double? aspect, [(int, int)? window]) {
    if (window != null) {
      passes.fitWindow(window.$1, window.$2);
    } else if (aspect != null) {
      passes.fitBackBuffer(aspect);
    }
    if (view.slice.agentEpoch != _agentEpoch) {
      final sw = Stopwatch()..start();
      _agentsChanged();
      passes.timings['agentsChanged'] = sw.elapsedMicroseconds / 1000;
    } else {
      passes.timings['agentsChanged'] = 0;
    }
    source
      ..scene = view.shownHidden ? _hiddenShown() : view.bottomScene
      ..step = step
      ..moveCamera();
    final plan = builder.build(source);
    return BuiltPlan(
      plan,
      potential: plan == null ? const [] : passes.potentialDraws,
      warnings: passes.warnings,
      timings: {...passes.timings},
      lookEntry: passes.look?.passes.entry,
    );
  }

  /// The shown 3D scene while the pause menu's SceneHide hides it, as
  /// firstDrawn3dScene finds it with no 3D scene drawn. Its emitters go on
  /// over the menu's frames and keep their particles.
  String? _hiddenShown() {
    final active = view.active;
    for (var i = 0; i < active.length; i++) {
      if (isHosted3d(view.slice, active[i].name)) return active[i].name;
    }
    return view.bottomScene;
  }

  // alloc-cold: once per change of the live agents.
  /// The live agents changed ([SliceIndex.agentEpoch]): when a scene
  /// closed, what the builder and the frame source keep for the agents that
  /// left goes, and so does the closed scene's warm-up, so a scene opened
  /// again is listed anew (its loads were let go after the close).
  void _agentsChanged() {
    _agentEpoch = view.slice.agentEpoch;
    final scenes = {for (final s in view.active) s.name.toLowerCase()};
    final closed = _scenes.any((s) => !scenes.contains(s));
    _scenes = scenes;
    if (!closed) {
      _live.addAll(view.liveNames);
      return;
    }
    final now = {...view.liveNames};
    final left = _live.difference(now);
    _live = now;
    _warms.removeWhere((scene, _) => !scenes.contains(scene));
    // MCSM_FREE=off keeps the closed scenes' agents (GameSession.free).
    if (left.isEmpty || !GameSession.free) return;
    final stems = <String>{};
    source.meshesOf(left, stems);
    final n = passes.forgetAgents(left);
    source.forgetAgents(left);
    forgotten += left.length;
    forgottenMemos += n;
    _forgetMeshes(stems);
  }

  // alloc-cold: once per scene close or prediction given back.
  /// Lets go of the builder's reads of meshes [stems] that no live agent,
  /// open scene's warm-up or listing ahead still draws.
  void _forgetMeshes(Set<String> stems) {
    if (stems.isEmpty) return;
    final kept = <String>{};
    source.meshesOf(const {}, kept, others: true);
    for (final w in _warms.values) {
      kept.addAll(w.meshStems);
    }
    for (final w in _ahead.values) {
      kept.addAll(w.meshStems);
    }
    for (final s in _aheadStems.values) {
      kept.addAll(s);
    }
    forgottenMeshes += passes.assets.forgetMeshes(stems.difference(kept));
  }

  /// The meshes of each scene listed whole ahead of its open, until it
  /// opens or is given back ([forgetAhead]).
  final _aheadStems = <String, Set<String>>{};

  int _agentEpoch = -1;
  var _scenes = <String>{};
  var _live = <String>{};

  /// Agents forgotten and their memo entries so far (the memory census).
  int forgotten = 0, forgottenMemos = 0, forgottenMeshes = 0;

  /// What every agent of [scene] could draw, shown or hidden
  /// (EffectPasses.sceneDraws): what its background warm-up has not
  /// listed yet, when one began ([warmNext]), then the agents it left out
  /// (made since it began, or found by a name the shown scene held then).
  /// With [budgetMs] the agents left out are listed until it has passed, at
  /// least one agent's. The next call goes on from there.
  @override
  (List<DrawPlan>, bool) sceneDraws(String scene, {double? budgetMs}) {
    final key = scene.toLowerCase();
    final out = <DrawPlan>[];
    var rest = _rests[key];
    if (rest == null) {
      var skip = const <String>{};
      if (_warms.remove(key) case final w?) {
        out.addAll(w.next());
        skip = w.listed;
      }
      _restSkipped = skip.length;
      source
        ..scene = scene
        ..step = 0;
      rest = passes.warmScene(source, skip: skip, post: true);
      if (rest == null) return (out, true);
    } else {
      source
        ..scene = scene
        ..step = 0;
    }
    out.addAll(rest.next(budgetMs: budgetMs));
    if (rest.done) {
      _rests.remove(key);
      restLine = _restLine(scene, rest.listed);
    } else {
      _rests[key] = rest;
    }
    return (out, rest.done);
  }

  /// Each switch's listing of the agents a warm-up left out
  /// ([sceneDraws] with a budget), by lower-case file, until it is done.
  final _rests = <String, SceneWarm>{};

  /// The agents that the warm-up of the scene of the last [sceneDraws] had
  /// listed.
  int _restSkipped = 0;

  /// The log line of the last [sceneDraws] that finished, until taken.
  String? restLine;

  // alloc-cold: once per scene switch.
  String _restLine(String scene, Set<String> listed) {
    final some = listed.take(8).join(', ');
    return 'switch listing of $scene: ${listed.length} agents after '
        '$_restSkipped that its warm-up listed${some.isEmpty ? '' : ', $some'}';
  }

  /// Each scene's background warm-up (EffectPasses.warmScene) until its
  /// switch, by lower-case file, each over a source and a frame memory of
  /// its own (its key memos the frames', which check each agent's property
  /// set): the drawn frames' source caches the shown scene's agents for the
  /// frame's time, and the hidden scene's agents share names with the
  /// shown scene's.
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
          passes.warmScene(
            SliceFrameSource(view.slice, scene, prefs: () => source.prefs),
            own: true,
            post: true,
          );
      if (w == null) return (const [], true, const []);
      _ahead[key] = w;
      final draws = w.next(budgetMs: budgetMs);
      // Listed whole: its keys and memos go; its meshes' reads stay until
      // it opens or is given back.
      if (w.done) {
        _ahead.remove(key);
        _aheadStems[key] = w.meshStems;
      }
      return (draws, w.done, w.takeComputes());
    }
    // Opened since: its own warm-up begins, past the agents a listing ahead
    // of the open got to (the menu's key art, 13,600 of its 17,400 draws
    // listed when the game opened it): listed again they held its switch
    // ~7 s. The warm-up after the switch lists them as the game set them
    // up, as after a listing ahead made whole.
    final before = _ahead.remove(key);
    _aheadStems.remove(key);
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
      final listed = before?.listed ?? const <String>{};
      // Its key memos in the frames' (the agents are the game's, read
      // through the same property sets): the scene's first plan finds what
      // the listing read, as a steady frame finds the last frame's.
      final made = passes.warmScene(
        own,
        own: true,
        memos: true,
        skip: listed,
        post: true,
      );
      if (made == null) return (const [], true, const []);
      // Counted as listed, so the switch's last listing (sceneDraws) skips
      // them too.
      made.listed.addAll(listed);
      _warms[key] = w = made;
    }
    final draws = w.next(budgetMs: budgetMs);
    return (draws, w.done, w.takeComputes());
  }

  /// The check of free memory for [readHidden]. The reads hold the
  /// vertices of agents that may never show.
  final _room = MemoryRoom(minFreeMb: 512);

  // alloc-cold: once per scene switch.
  /// Reads, in [scene]'s switch's hold, the skinned vertices of its hidden
  /// agents that their first visible frame's skinning would read, while
  /// there is memory to spare. Returns a log line.
  @override
  String? readHidden(String scene) {
    final key = scene.toLowerCase();
    if (!view.active.any((s) => s.name.toLowerCase() == key)) return null;
    if (!_room.deep) {
      return 'hidden agents of $scene not read ahead: ${_room.why}';
    }
    final sw = Stopwatch()..start();
    final (meshes, bytes) = passes.readHidden(
      RuntimeFrameSource(view.runtime, cameraView: () => null, scene: scene),
    );
    return 'hidden agents of $scene read ahead: $meshes skinned meshes, '
        '${bytes >> 10} KB, ${(sw.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms';
  }

  /// Each listing of a scene the game has not opened yet ([warmNext]), by
  /// lower-case file, until it is listed whole or opens.
  final _ahead = <String, SceneWarm>{};

  // alloc-cold: a diagnostics line now and then.
  /// The memory census's line (MCSM_MEM_LOG).
  String get census =>
      '${passes.census}; warms ${_warms.length}, ahead ${_ahead.length}, '
      'active ${view.active.length}, forgotten $forgotten agents '
      '($forgottenMemos memos), $forgottenMeshes meshes';

  // alloc-cold: once per prediction given back.
  /// A prediction given back: its listing, if any, goes, so a later one
  /// lists the scene anew, and so do the reads of the meshes only it drew.
  // alloc-cold: once per scene switch.
  @override
  void markSeen(String scene) {
    final key = scene.toLowerCase();
    if (!view.active.any((s) => s.name.toLowerCase() == key)) return;
    passes.markSeen(
      RuntimeFrameSource(view.runtime, cameraView: () => null, scene: scene),
    );
  }

  @override
  void forgetAhead(String scene) {
    final key = scene.toLowerCase();
    final stems = _aheadStems.remove(key) ?? _ahead[key]?.meshStems;
    _ahead.remove(key);
    if (stems != null) _forgetMeshes(stems);
  }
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
