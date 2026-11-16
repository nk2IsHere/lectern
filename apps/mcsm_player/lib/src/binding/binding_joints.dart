// Joint values written into the agents' joint nodes, from the map form or
// a packed pose.
part of 'scene_binding.dart';

extension _BindingJoints on SceneBinding {
  /// Writes joint value [v] into [n] (its last write [w], if any).
  _JointWrite _writeJoint(
    _AgentNodes a,
    Node n,
    Vector3 scale,
    _JointWrite? w,
    JointValue v,
  ) {
    final slot = w ?? (_writes[n] = _JointWrite());
    if (identical(n.parent, a.node)) {
      // The unscaled matrix is written in place while the agent's base map
      // still holds it (perf: a new matrix per root joint each frame; most
      // rigs hang every joint off the agent node).
      var m = slot.base;
      if (m != null && identical(a.base[n], m)) {
        SceneBinding._setMirrored(m, v, scale);
      } else {
        m = slot.base = SceneBinding._mirrored(v, scale);
        a.base[n] = m;
      }
      n.localTransform = a.scaled(m);
    } else if (slot.own case final own? when identical(n.localTransform, own)) {
      // The node still holds the matrix this binding gave it: written in
      // place, then assigned again (the setter marks it stale).
      SceneBinding._setMirrored(own, v, scale);
      n.localTransform = own;
    } else {
      n.localTransform = slot.own = SceneBinding._mirrored(v, scale);
    }
    slot
      ..hold(v)
      ..written.setFrom(n.localTransform);
    jointWrites++;
    return slot;
  }

  /// A packed pose (from the sim isolate): the same joints in the same order
  /// as its map form, but each joint's node, scale and write record are
  /// looked up once per agent and skeleton, and an unchanged joint is
  /// compared straight from the packed floats; only a changed one builds a
  /// [JointValue] (perf: thousands of joints a frame).
  void _applyPacked(
    String agent,
    _AgentNodes a,
    PackedPose pose,
    PoseKeys keys, [
    Set<Node> skip = const {},
  ]) {
    if (!identical(a.packedKeys, keys)) {
      a
        ..packedKeys = keys
        ..packedNodes = [for (final j in keys.names) a.joints[j]]
        ..packedScales = [for (final j in keys.names) a.scales[j]]
        ..packedWrites = List.filled(keys.names.length, null);
    }
    final d = pose.data;
    final nodes = a.packedNodes, writes = a.packedWrites;
    final count = pose.floats ~/ 7;
    for (var i = 0, o = 0; i < count; i++, o += 7) {
      final n = nodes[i];
      if (n == null) {
        _once('$agent: no joint node ${keys.names[i]}');
        continue;
      }
      // A joint the shared skeleton's copy writes this frame anyway.
      if (skip.isNotEmpty && skip.contains(n)) continue;
      final w = writes[i] ??= _writes[n];
      if (w != null && w.valid) {
        final h = w.value;
        if (h[4] == d[o + 4] &&
            h[5] == d[o + 5] &&
            h[6] == d[o + 6] &&
            h[0] == d[o] &&
            h[1] == d[o + 1] &&
            h[2] == d[o + 2] &&
            h[3] == d[o + 3] &&
            n.localTransform == w.written) {
          continue;
        }
      }
      // One scratch value for every joint: _writeJoint reads it and keeps
      // copies (perf: two Float32Lists and three objects per changed joint).
      final v = _packedValue;
      v.rotation.setValues(d[o], d[o + 1], d[o + 2], d[o + 3]);
      v.translation.setValues(d[o + 4], d[o + 5], d[o + 6]);
      writes[i] = _writeJoint(a, n, a.packedScales[i]!, w, v);
    }
  }

  static final _packedValue = JointValue(
    Quaternion(0, 0, 0, 1),
    Vector3.zero(),
  );
}
