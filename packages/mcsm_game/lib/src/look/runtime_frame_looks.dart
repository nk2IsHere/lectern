part of 'runtime_frame_source.dart';

/// The property sets of the agents that the looks of one scene read, by
/// agent name, for the slice's agent epoch and snapshot reads that resolved
/// them.
final class _LookSets {
  int epoch = -1, reads = -1;
  // alloc: once per scene's looks
  final sets = <String, PropSet>{};
}

extension _LookReads on RuntimeFrameSource {
  /// [agent]'s property set as the look of [scene] reads it, the set of the
  /// scene's entry of the agent. A set is found once while the slice's names
  /// resolve the same, and an entry's set is never made again.
  PropSet _lookSet(String agent, String? scene) {
    final slice = runtime.slice;
    if (!slice.namesCacheable) return _lookSetNow(agent, scene);
    // alloc: once per scene's looks
    final c = _lookSets[scene] ??= _LookSets();
    if (c.epoch != slice.agentEpoch || c.reads != slice.snapReads) {
      c
        ..sets.clear()
        ..epoch = slice.agentEpoch
        ..reads = slice.snapReads;
    }
    return c.sets[agent] ??= _lookSetNow(agent, scene);
  }

  PropSet _lookSetNow(String agent, String? scene) => runtime.agentSet(
    agent,
    entry: scene == null ? null : runtime.slice.agent(agent, scene: scene),
  );
}
