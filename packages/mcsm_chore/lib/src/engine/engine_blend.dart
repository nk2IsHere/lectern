// S2's blend-graph layers: a graph's entries mix in the graph's own
// normalised mixers (every entry its own priority group, combined
// ΣW·v / ΣW), and that mix enters the agent's mixers under the graph's
// controller (see formats/s2/walk-animator.md "Mixing").
part of 'engine.dart';

extension ChoreEngineBlend on ChoreEngine {
  /// A blend layer's parts this frame, or null when it adds nothing. Its
  /// records average per joint the entries' samples by their controllers'
  /// own contributions (rotations summed with the hemisphere flip and
  /// normalised), at the layer controller's own contribution.
  _Parts? _blendLayerParts(ClipLayer l, List<(String, Controller)> b) {
    final c = l.controller;
    if (c.contribution < 1e-5) return null;
    final w = c.ownContribution;
    final sk = _skeleton(l.agent);
    final layer = _layer(sk);
    final ops = layer.ops;
    if (!_wantJoints || sk == null || ops == null) return layer.parts();
    final a = ops.assets;
    ops.writeBlend(layer.joints, w, c.priority);
    for (var e = 0; e < b.length; e++) {
      final (anm, ec) = b[e];
      final ew = ec.ownContribution;
      if (ec.contribution < 1e-5 || ew <= 0) continue;
      final clip = _clipFor(l.agent, anm);
      if (clip == null) continue;
      final plan = a.plan(clip, sk, ChoreEngine._noMask, null);
      ops.writeBlendEntry(plan, a.planJoints(plan), ec.time, ew);
    }
    ops.writeBlendEnd(layer.joints);
    return layer.parts();
  }
}
