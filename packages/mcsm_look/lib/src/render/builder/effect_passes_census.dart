// The builder's memory census: what it keeps from frame to frame, counted
// for the player's memory log (MCSM_MEM_LOG).
part of 'effect_passes.dart';

extension FrameBuilderCensus on EffectPasses {
  // alloc-cold: a diagnostics line now and then.
  /// The sizes of what the builder keeps by agent and by mesh.
  String get census {
    final m = memory;
    var memo = 0;
    for (final s in m.agentMemo.values) {
      memo += s.length;
    }
    return 'agentMemo ${m.agentMemo.length} slots $memo entries, lights '
        '${m.lights.length}, objectStates ${m.objectStates.length}, '
        'lastWorld ${m._lastWorld.length}, passMemo ${m.passMemo.length}, '
        'seen ${_seen.length}, ${skinPoolCensus(m)}; assets: '
        '${assets.census}';
  }
}
