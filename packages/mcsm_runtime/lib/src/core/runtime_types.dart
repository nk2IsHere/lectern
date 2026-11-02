// The scene view, the frame's sound requests and a manifest entry's keys.
part of 'runtime.dart';

/// The scene's agents (`SceneOpen`/`SceneGetAgents`/`AgentFind`).
class SceneView {
  SceneView(this._slice);
  final SliceIndex _slice;

  /// Hidden scenes don't render (`SceneHide`).
  bool hidden = false;

  /// Case-insensitive.
  SliceAgent? agent(String name) => _slice.agent(name);
  Iterable<SliceAgent> get agents => _slice.agents;

  /// The scene agent (`<scene>.scene`): the main scene's.
  String? get sceneAgent {
    final main = _slice.sceneName;
    if (main != null && _slice.agent(main) != null) {
      return _slice.agent(main)!.name;
    }
    for (final a in _slice.agents) {
      if (a.kind == 'scene') return a.name;
    }
    return null;
  }
}

/// One sound event Lua played by name (SoundPlayEventByName): the FMOD
/// [event] path, at [volume] (argument 2, default 1.0), from [agent]'s world
/// [position] (argument 4), or owned by the topmost shown scene with no
/// position when no agent is given. Argument 3 (a float, default 0) is
/// untraced (see formats/telltale/engine-api/scenes.md,
/// "SoundPlayEventByName").
final class LuaSound {
  const LuaSound(this.event, this.volume, {this.agent, this.position});
  final String event;
  final double volume;
  final String? agent;
  final List<double>? position;
}

/// One footstep (Footsteps2's play; see formats/telltale/sound-runtime.md,
/// "Footsteps (Footsteps2)"): [event] (a SoundEventName's
/// 16-hex Symbol) at the foot's world [position], at [volume]
/// (`Footsteps2 - Volume`), for [agent] in [scene].
final class FootstepSound {
  const FootstepSound(
    this.agent,
    this.scene,
    this.event,
    this.position,
    this.volume,
  );
  final String agent;
  final String scene;
  final String event;
  final List<double> position;
  final double volume;
}

/// A manifest agent entry's keys as [Runtime.fillAgentSet] puts them: its
/// typed `localKeys`, else its `keys` (types inferred).
Iterable<(int, PropValue)> manifestAgentKeys(Map<String, Object?> json) sync* {
  final local = (json['localKeys'] as Map?)?.cast<String, Object?>();
  if (local != null) {
    for (final MapEntry(:key, :value) in local.entries) {
      final v = value as Map;
      yield (
        PropertyStore.parseKey(key),
        PropValue(v['type'] as String, v['value']),
      );
    }
  } else {
    final keys = (json['keys'] as Map?)?.cast<String, Object?>() ?? {};
    for (final MapEntry(:key, :value) in keys.entries) {
      yield (keyOf(key), PropValue(inferPropType(value), value));
    }
  }
}
