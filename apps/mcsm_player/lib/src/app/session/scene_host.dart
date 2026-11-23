import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_scene/prismarine_scene.dart' show loadPace;

/// One 3D scene in the player. The renderer draws the frame from the game's
/// state and the slice, so a host holds no nodes, meshes or textures. An
/// episode slice has one per 3D scene, a single-scene slice one for its main
/// scene.
class SceneHost {
  SceneHost._(this.sceneFile);

  /// The scene's file (`adv_forestStage.scene`).
  final String sceneFile;

  /// Whether the host has been applied once (a host is shown only then:
  /// no frame of a half-mounted scene).
  bool applied = false;

  /// [sceneFile]'s host. Its agents' manifest entries are decoded on a
  /// worker first. [episode]: the slice tags every 3D agent with its scene
  /// and the host takes that scene's entries, otherwise every agent.
  static Future<SceneHost> load(
    GameView game,
    String sceneFile, {
    required bool episode,
  }) async {
    final slice = game.runtime.slice;
    final lower = sceneFile.toLowerCase();
    final entries = episode
        ? [
            for (final e in slice.allAgents)
              if ((e.scene ?? slice.sceneName ?? '').toLowerCase() == lower) e,
          ]
        : slice.agents.toList();
    await slice.prefetchAgentJson(entries, spawn: true);
    if (loadPace() case final p?) await p;
    return SceneHost._(sceneFile);
  }

  /// Drops the host.
  void dispose() {}
}
