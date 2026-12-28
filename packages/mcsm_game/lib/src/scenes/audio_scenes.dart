// The game's scenes for the audio bridge, shared by
// the player, its snapshot shadow and the tools.
import 'package:mcsm_audio/mcsm_audio.dart' show AudioScenes;

import '../session/session.dart';

/// The game's scenes for the audio bridge's pause rules.
class GameAudioScenes implements AudioScenes {
  GameAudioScenes(this.game);
  final GameSession game;

  @override
  String? sceneOf(String agent) => game.scenes.findAgent(agent)?.scene.name;

  @override
  double timeScale(String scene) =>
      game.scenes.sceneExact(scene)?.timeScale ?? 1;

  @override
  String? get bottom => game.scenes.bottomScene?.name;

  @override
  bool drifting(String scene) =>
      game.musicDrift.any((d) => d.toLowerCase() == scene.toLowerCase());

  @override
  String? get camera => game.scenes.bottomScene?.camera?.name;

  @override
  String? get script => game.currentScript;
}
