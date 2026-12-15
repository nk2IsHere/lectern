import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView, SliceIndex;

/// A replica of a headless session as the player's build isolate holds it
/// with an isolate sim: a [GameView] fed each frame's snapshot and draw
/// answer, its log a replica of the sim's. S1's plans built over it
/// ([source]) and S2's ([frameSource]) read what the player's build isolate
/// reads.
class LookReplica {
  LookReplica(GameSession game)
    : this._(game, FrameExtractor(game, shareLog: false));

  /// The replica reads the anchors and the poses from the sim's frame store
  /// when the extractor writes one, as the build isolate does.
  LookReplica._(this.game, this._extractor)
    : view = GameView(
        SliceIndex(game.slice.root),
        store: _extractor.simStore == null ? null : SimStoreReader(),
      ) {
    // One isolate: the replica's touches and log lines reach the game at
    // once.
    view.onInput = (op) => applyInput(game, [op]);
  }

  final GameSession game;
  final GameView view;
  final FrameExtractor _extractor;

  /// Applies the game's frame to the replica: its snapshot, then the draw
  /// answer for the scenes the player hosts (the shown 3D scene, every
  /// active UI scene and the other shown 3D scenes).
  void mirror() {
    view.apply(_extractor.extract());
    final active = [
      for (final s in game.scenes.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ];
    final shown = firstDrawn3dScene(game.runtime.slice, active);
    view.applyDraw(
      _extractor.extractDraw(
        DrawRequest(
          shown,
          {
            for (final s in active)
              if (s.name.toLowerCase().startsWith('ui_') || !s.hidden)
                s.name.toLowerCase(),
          }..remove(shown?.toLowerCase()),
        ),
      ),
    );
  }

  /// The active scenes as the replica has them.
  List<({String name, bool hidden, int renderPriority})> active() => [
    for (final s in view.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ];

  /// The camera view of scene [name] from the draw answer.
  CameraView? cameraOf(String name) => view.cameras[name.toLowerCase()];

  /// The frame source over the replica, as the player's S1 plan maker makes
  /// it.
  RuntimeFrameSource source() => RuntimeFrameSource(
    view.runtime,
    changes: view.changes,
    cameraView: () => view.shownHidden ? null : view.shownCamera,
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
    screenQuadsOf: () => view.screenQuads,
  );

  /// The frame source over the replica, as the player's S2 plan maker
  /// makes it, without the player's cursor.
  RuntimeFrameSource frameSource() => RuntimeFrameSource(
    view.runtime,
    changes: view.changes,
    cameraView: () => view.shownHidden ? null : view.shownCamera,
    uiScenes: () => uiSceneViews(view.slice, [
      for (final s in view.drawn)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ], cameraOf),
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
    screenQuadsOf: () => view.screenQuads,
    enlightenOf: () => view.enlightenMaps,
    dustersOf: () => view.dusterRequests,
    probeShOf: (name) => switch (view.findAgent(name)) {
      final a? => view.probeSH[a.data.index],
      null => null,
    },
  );
}
