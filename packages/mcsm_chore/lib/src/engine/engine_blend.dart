// S2's blend-graph layers: a graph's entries mix in the graph's own
// normalised mixers (every entry its own priority group, combined
// ΣW·v / ΣW), and that mix enters the agent's mixers under the graph's
// controller (see formats/s2/walk-animator.md "Mixing").
part of 'engine.dart';

extension ChoreEngineBlend on ChoreEngine {
  /// A blend layer's parts and priority this frame, or null when it adds
  /// nothing: per joint the entries' samples averaged by their controllers'
  /// own contributions (rotations summed with the hemisphere flip and
  /// normalised), at the layer controller's own contribution.
  (_Parts, int)? _blendLayerParts(ClipLayer l, List<(String, Controller)> b) {
    final c = l.controller;
    if (c.contribution < 1e-5) return null;
    final w = c.ownContribution;
    final sk = _skeleton(l.agent);
    final layer = _layer(sk);
    if (!_wantJoints || sk == null) return (layer.parts(), c.priority);
    final f = _frame, v = f.v, jl = layer.joints;
    // Per joint: the running sums (qx, qy, qz, qw, tx, ty, tz, Σw).
    final sums = <int, List<double>>{};
    for (final (anm, ec) in b) {
      final ew = ec.ownContribution;
      if (ec.contribution < 1e-5 || ew <= 0) continue;
      final clip = _clipFor(l.agent, anm);
      if (clip == null) continue;
      final (pose, _) = clip.bind(sk, sk.indexOfFn);
      for (final cj in pose) {
        final s = clip.sampleJointSlot(cj, ec.time, false, f), o = s * 8;
        final acc = sums[cj.joint] ??= List.filled(8, 0);
        // The hemisphere flip against the first entry's rotation.
        final dot = acc[7] == 0
            ? 1.0
            : acc[0] * v[o] +
                  acc[1] * v[o + 1] +
                  acc[2] * v[o + 2] +
                  acc[3] * v[o + 3];
        final sq = dot < 0 ? -ew : ew;
        for (var k = 0; k < 4; k++) {
          acc[k] += sq * v[o + k];
        }
        for (var k = 4; k < 7; k++) {
          acc[k] += ew * v[o + k];
        }
        acc[7] += ew;
      }
    }
    for (final MapEntry(key: j, value: acc) in sums.entries) {
      final sw = acc[7];
      if (sw <= 0) continue;
      final n = math.sqrt(
        acc[0] * acc[0] + acc[1] * acc[1] + acc[2] * acc[2] + acc[3] * acc[3],
      );
      final s = f.slot(), o = s * 8;
      for (var k = 0; k < 4; k++) {
        v[o + k] = n > 0 ? acc[k] / n : (k == 3 ? 1 : 0);
      }
      for (var k = 4; k < 7; k++) {
        v[o + k] = acc[k] / sw;
      }
      f.addEntry(jl, j, s, c.priority, w, 1, false, w);
    }
    return (layer.parts(), c.priority);
  }
}
