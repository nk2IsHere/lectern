// The binding's per-agent records: an agent's nodes, a shared skeleton's
// joint pairs and a joint node's last write.
part of 'scene_binding.dart';

class _AgentNodes {
  _AgentNodes(this.node);
  final Node node;
  final joints = <String, Node>{};
  final scales = <String, Vector3>{};

  /// [joints], [scales] and the write records by joint index of a packed
  /// pose's skeleton ([packedKeys]).
  PoseKeys? packedKeys;
  List<Node?> packedNodes = const [];
  List<Vector3?> packedScales = const [];
  List<_JointWrite?> packedWrites = const [];

  /// Mesh nodes with their visibility key: (node, name, hash).
  final meshKeys = <(Node, String, String)>[];

  /// The agent's mesh nodes by lower-cased mesh stem (`<agent>/<stem>`), and
  /// whether it has alternates its "D3D Mesh" switches between (SP4f).
  final meshByStem = <String, Node>{};
  bool hasAltMeshes = false;

  /// The "D3D Mesh" stem shown instead of the meshes as loaded ("" none).
  String? shownMesh;

  /// Each drawable's visibility as the .fscene loaded it.
  final loaded = <Node, bool>{};

  /// The agent's own drawables (mesh nodes and leaves of its subtree, not
  /// attached agents'): `Runtime: Visible` hides these, never the node (the
  /// exe's visibility is per agent; attached agents draw on).
  final drawables = <Node>[];
  bool visible = true;

  /// The render scale and the unscaled local transforms of the agent's own
  /// direct child nodes it applies to.
  Vector3 renderScale = Vector3(1, 1, 1);
  final base = <Node, Matrix4>{};

  /// The source agent this agent shares a skeleton with and their joint
  /// pairs by name (SceneBinding._copySharedPoses), kept per source.
  (_AgentNodes, List<_SharePair>)? sharePairs;

  /// The joint nodes [sharePairs]' copy writes (pairs without a mesh on
  /// either side): while the share holds, the copy overwrites whatever the
  /// agent's own pose wrote there.
  Set<Node> shareCovered = const {};

  /// Each joint node's local transform as the rig loaded it: the skeleton's
  /// rest pose (the GLB's node TRS), and the rest globals built from it in
  /// the agent's frame.
  final rest = <Node, Matrix4>{};
  final _restGlobal = <Node, Matrix4>{};

  /// [n]'s rest transform in the agent's frame: its rest local through its
  /// joint parents' (a root joint's parent is the agent node).
  Matrix4 restGlobal(Node n) {
    final cached = _restGlobal[n];
    if (cached != null) return cached;
    final local = rest[n] ?? n.localTransform;
    final p = n.parent;
    final g = p != null && !identical(p, node) && rest.containsKey(p)
        ? restGlobal(p) * local
        : local.clone();
    return _restGlobal[n] = g;
  }

  Matrix4 scaled(Matrix4 m) =>
      renderScale.x == 1 && renderScale.y == 1 && renderScale.z == 1
      ? m
      : Matrix4.diagonal3(renderScale) * m;
}

/// A sharer's joint and the source's of the same name, with the rest
/// correction between the two skeletons (SceneBinding._copySharedPoses):
/// [correction] = R_src⁻¹ · R_sharer (rest globals in each agent's frame)
/// and the inverse of the joint parent's, null where the rests are equal.
final class _SharePair {
  _SharePair(this.sharer, this.source, this.correction, this.parentInverse);
  final Node sharer, source;
  final Matrix4? correction, parentInverse;
}

/// A joint node's last write ([SceneBinding.apply]): the value (rotation
/// x, y, z, w, translation x, y, z) and a copy of the matrix written, plus
/// the matrix the binding put on the node, rewritten in place while the node
/// still holds it.
final class _JointWrite {
  final value = Float32List(7);
  bool valid = false;
  final written = Matrix4.zero();
  Matrix4? own;

  /// A root joint's unscaled matrix this binding put in the agent's `base`
  /// map, rewritten in place while the map still holds it.
  Matrix4? base;

  /// Whether [v] equals the value last written (as `==` on its components).
  bool holds(JointValue v) {
    if (!valid) return false;
    final q = v.rotation, t = v.translation;
    return value[4] == t.x &&
        value[5] == t.y &&
        value[6] == t.z &&
        value[0] == q.x &&
        value[1] == q.y &&
        value[2] == q.z &&
        value[3] == q.w;
  }

  void hold(JointValue v) {
    final q = v.rotation, t = v.translation;
    value
      ..[0] = q.x
      ..[1] = q.y
      ..[2] = q.z
      ..[3] = q.w
      ..[4] = t.x
      ..[5] = t.y
      ..[6] = t.z;
    valid = true;
  }
}
