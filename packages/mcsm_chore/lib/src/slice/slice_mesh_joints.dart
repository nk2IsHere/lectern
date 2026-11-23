// The joints an agent's meshes keep in its run-time skeleton.
part of 'slice_index.dart';

extension SliceIndexMeshJoints on SliceIndex {
  /// Per joint of [sk], whether [agent]'s run-time skeleton keeps it: a joint
  /// some mesh of the agent names in its bone list, its mirror joint, or an
  /// ancestor of either.
  /// Minecraft2.exe poses only those; a clip's channel for any other joint
  /// (the wrists, the heels, Jesse's jaw) is skipped and the joint keeps its
  /// rest transform under its parent (formats/s2/frame.md "Skeletons keep
  /// their meshes' joints"). Null when no mesh of the agent names a joint of
  /// [sk] (the agent then keeps every joint). Cached per agent entry.
  List<bool>? meshJoints(SliceAgent agent, SkeletonData sk) {
    final cached = _meshJoints[agent];
    if (cached != null && identical(cached.$1, sk)) return cached.$2;
    return _newMeshJoints(agent, sk);
  }

  // alloc-cold: once per agent and skeleton (the miss path apart: a local
  // function gives its whole function a context on every call, hits too)
  List<bool>? _newMeshJoints(SliceAgent agent, SkeletonData sk) {
    final named = <String>{};
    for (final m in (agent.json['meshes'] as List?) ?? const []) {
      final mesh = m is Map ? m['mesh'] : null;
      if (mesh is! String) continue;
      named.addAll(_meshBones(SliceIndex._stem(mesh)));
    }
    final n = sk.joints.length;
    final keep = List<bool>.filled(n, false);
    var any = false;
    void up(int j) {
      for (var k = j; k >= 0 && k < n && !keep[k]; k = sk.joints[k].parent) {
        keep[k] = true;
      }
    }

    for (var j = 0; j < n; j++) {
      final name = sk.joints[j].name;
      if (!named.contains(_jointSymbol(name))) continue;
      any = true;
      up(j);
      // Its mirror joint too: JesseMale's meshes name wrist_R alone, and
      // the exe keeps both wrists.
      up(sk.joints[j].mirror ?? -1);
    }
    final out = !any || keep.every((k) => k) ? null : keep;
    _meshJoints[agent] = (sk, out);
    return out;
  }

  /// [stem]'s bone list as a worker read it from the mesh's head (a
  /// scene's mesh heads read ahead of its add), so the first poses of the
  /// scene's agents read no head on the sim ([_meshBones] reads the same).
  void seedMeshBones(String stem, Set<String> bones) =>
      _meshBoneSets[lowerName(stem)] ??= bones;

  static String _jointSymbol(String name) =>
      _hex16.hasMatch(name) ? name : symbolOf(name);

  static final _hex16 = RegExp(r'^[0-9a-f]{16}$');

  // alloc-cold: once per mesh
  /// A converted mesh's bone list (16-hex symbols; T3MeshData's LOD bones as
  /// the streams mesh's extras carry them), empty when the slice has no
  /// such mesh.
  Set<String> _meshBones(String stem) => _meshBoneSets[lowerName(stem)] ??= () {
    final f = _find('meshes', '$stem.glb');
    if (f == null) return const <String>{};
    final r = f.openSync();
    try {
      final head = r.readSync(20);
      final len = ByteData.sublistView(head).getUint32(12, Endian.little);
      final json = jsonDecode(utf8.decode(r.readSync(len))) as Map;
      return {
        for (final m in (json['meshes'] as List? ?? const []).cast<Map>())
          for (final b
              in ((m['extras'] as Map?)?['bones'] as List?) ?? const [])
            if (b is String) b,
      };
    } on Object {
      return const <String>{};
    } finally {
      r.closeSync();
    }
  }();
}
