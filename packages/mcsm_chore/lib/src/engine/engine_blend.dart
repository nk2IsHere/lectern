// S2's blend-graph layers: a graph's entries mix in the graph's own
// normalised mixers (every entry its own priority group, combined
// ΣW·v / ΣW), and that mix enters the agent's mixers under the graph's
// controller (see formats/s2/walk-animator.md "Mixing").
part of 'engine.dart';

extension ChoreEngineBlend on ChoreEngine {
  /// A blend layer's parts this frame, or null when it adds
  /// nothing: per joint the entries' samples averaged by their controllers'
  /// own contributions (rotations summed with the hemisphere flip and
  /// normalised), at the layer controller's own contribution.
  _Parts? _blendLayerParts(ClipLayer l, List<(String, Controller)> b) {
    final c = l.controller;
    if (c.contribution < 1e-5) return null;
    final w = c.ownContribution;
    final sk = _skeleton(l.agent);
    final layer = _layer(sk);
    if (!_wantJoints || sk == null) return layer.parts();
    final f = _frame, v = f.v, jl = layer.joints;
    // Per joint the running sums (qx, qy, qz, qw, tx, ty, tz, Σw) at
    // 8 × joint, the joints in the order in which they first came.
    final n = sk.joints.length;
    if (_blendSums.length < n * 8) {
      // alloc: a larger skeleton than any before, kept from then on
      _blendSums = Float64List(n * 8);
      // alloc: a larger skeleton than any before, kept from then on
      _blendSeen = Int32List(n);
    }
    final acc = _blendSums, seen = _blendSeen, order = _blendOrder..clear();
    if (++_blendStamp == 0x40000000) {
      seen.fillRange(0, seen.length, 0);
      _blendStamp = 1;
    }
    final stamp = _blendStamp;
    for (var e = 0; e < b.length; e++) {
      final (anm, ec) = b[e];
      final ew = ec.ownContribution;
      if (ec.contribution < 1e-5 || ew <= 0) continue;
      final clip = _clipFor(l.agent, anm);
      if (clip == null) continue;
      final (pose, _) = clip.bind(sk, sk.indexOfFn);
      for (var i = 0; i < pose.length; i++) {
        final cj = pose[i];
        final s = clip.sampleJointSlot(cj, ec.time, false, f), o = s * 8;
        final a = cj.joint * 8;
        if (seen[cj.joint] != stamp) {
          seen[cj.joint] = stamp;
          for (var k = 0; k < 8; k++) {
            acc[a + k] = 0;
          }
          order.add(cj.joint);
        }
        // The hemisphere flip against the first entry's rotation.
        final dot = acc[a + 7] == 0
            ? 1.0
            : acc[a] * v[o] +
                  acc[a + 1] * v[o + 1] +
                  acc[a + 2] * v[o + 2] +
                  acc[a + 3] * v[o + 3];
        final sq = dot < 0 ? -ew : ew;
        for (var k = 0; k < 4; k++) {
          acc[a + k] += sq * v[o + k];
        }
        for (var k = 4; k < 7; k++) {
          acc[a + k] += ew * v[o + k];
        }
        acc[a + 7] += ew;
      }
    }
    for (var i = 0; i < order.length; i++) {
      final j = order[i], a = j * 8;
      final sw = acc[a + 7];
      if (sw <= 0) continue;
      final len = math.sqrt(
        acc[a] * acc[a] +
            acc[a + 1] * acc[a + 1] +
            acc[a + 2] * acc[a + 2] +
            acc[a + 3] * acc[a + 3],
      );
      final s = f.slot(), o = s * 8;
      for (var k = 0; k < 4; k++) {
        v[o + k] = len > 0 ? acc[a + k] / len : (k == 3 ? 1 : 0);
      }
      for (var k = 4; k < 7; k++) {
        v[o + k] = acc[a + k] / sw;
      }
      f.addEntry(jl, j, s, c.priority, w, 1, false, w);
    }
    order.clear();
    return layer.parts();
  }
}
