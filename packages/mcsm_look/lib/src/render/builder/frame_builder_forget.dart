// What the builder keeps per agent let go once the agent left the game: a
// closed scene's agents' memos go with the scene, as the exe destroys the
// scene's agents and their render objects at its close.
part of 'frame_builder.dart';

extension FrameBuilderForget on FrameBuilder {
  /// Forgets what the builder keeps for the agents in [left] (lower-case
  /// names; agents a scene's close took out of the game): their key memos
  /// (meshes, materials, kept draws), light memos, BufferObject states and
  /// last worlds. They count as unseen again, so a scene opened again lists
  /// its agents' draws anew: the loads they had are let go after the close
  /// (the player's release). How many memo entries went.
  // alloc-cold: once per scene close.
  int forgetAgents(Set<String> left) {
    if (left.isEmpty) return 0;
    bool gone(String name) => left.contains(name.toLowerCase());
    final m = memory;
    var n = 0;
    for (final slot in m.agentMemo.values) {
      final before = slot.length;
      slot.removeWhere((name, _) => gone(name));
      n += before - slot.length;
    }
    m.lights.removeWhere((name, _) => gone(name));
    m.objectStates.removeWhere((name, _) => gone(name));
    m._lastWorld.removeWhere((name, _) => gone(name));
    _seen.removeWhere(gone);
    forgetSkinPlaces(m, gone);
    return n;
  }
}
