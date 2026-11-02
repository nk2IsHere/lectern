// Shared skeletons: the sharer's joints take the source's pose, with the
// rest correction between the two skeletons.
part of 'scene_binding.dart';

extension _BindingSharedPoses on SceneBinding {
  /// The joints of [agent] (node set [a]) that [_copySharedPoses] will
  /// overwrite at the end of this apply, or none when that isn't settled
  /// yet: the agent shares a skeleton (`Render Share Skeleton With Agent`)
  /// whose source has a node and pairs here, and its properties didn't
  /// change since the last apply (so its share can't change in this one).
  /// Its own pose isn't written there (perf4: ~60 % of TownFairHall's joint
  /// writes were crowd joints the copy then replaced, each with a new
  /// matrix); the copy leaves the same values either way.
  Set<Node> _settledShareCover(
    String agent,
    _AgentNodes a,
    int Function(String agent)? versionOf,
  ) {
    if (!_shareScanned || versionOf == null || a.shareCovered.isEmpty) {
      return const {};
    }
    final lower = lowerName(agent);
    final source = _shareSource[lower];
    if (source == null) return const {};
    if (versionOf(agent) != _seenVersion[lower]) return const {};
    final s = _agent(source), pairs = a.sharePairs;
    if (s == null || pairs == null || !identical(pairs.$1, s)) return const {};
    return a.shareCovered;
  }

  void _readShare(String agent, PropertyLookup props) {
    final lower = lowerName(agent);
    if (props(agent, 'Render Share Skeleton With Agent') case final String s
        when s.isNotEmpty && lowerName(s) != lower) {
      _shareSource[lower] = s;
    } else {
      _shareSource.remove(lower);
    }
  }

  static final _shareScratch = Matrix4.zero();

  /// Each sharer's mesh is skinned by the source's skeleton instance, as
  /// 0x6a8910 does: the mesh's bone palette (0x69ff30, entries of 0x38
  /// bytes: bone Symbol, box, sphere, vertex count; no bind matrix) finds
  /// each bone in the source's skeleton by Symbol (0x68d8d0), so a vertex
  /// moves by the source joint's world times the inverse of the source
  /// skeleton's rest, at the sharer's own placement. Our rigs skin with the
  /// sharer's own inverse binds (its skeleton's rest), so each sharer joint
  /// takes the source joint's transform times R_src⁻¹ · R_sharer (local:
  /// C_parent⁻¹ · L_src · C): the same skinning matrices. With equal rests
  /// that is the source's local itself. Ep104's crowd at the beacon shares
  /// generic skeletons with Gill (GenericMale01), Aiden (GenericMale03) and
  /// Maya (GenericFemale04), whose eye and lid joints sit 6 cm higher than
  /// the generics': copied as locals, their lids closed over the eyes and
  /// the pupils sank behind the face (run 20261025-082517 dumps 13, 14).
  /// The root joints keep the sharer's own render scale. A source without a
  /// node here (not in this scene) or without a skeleton leaves the sharer
  /// on its own pose, as 0x6a84a0 falls back.
  void _copySharedPoses() {
    for (final MapEntry(key: sharer, value: source) in _shareSource.entries) {
      final a = _agent(sharer), s = _agent(source);
      if (a == null || s == null) continue;
      // The joints both have by name (an agent's joint map never changes;
      // perf: a name test and a lookup per joint per frame).
      var pairs = a.sharePairs;
      if (pairs == null || !identical(pairs.$1, s)) {
        final corrections = <Node, Matrix4?>{};
        final list = <_SharePair>[];
        // Pre-order (the walk's): a joint's parent comes before it.
        for (final MapEntry(key: name, value: dn) in a.joints.entries) {
          if (name.contains('/')) continue;
          final sn = s.joints[name];
          if (sn == null) continue;
          final rs = s.restGlobal(sn), rd = a.restGlobal(dn);
          final Matrix4? c = _sameMatrix(rs, rd)
              ? null
              : (Matrix4.inverted(rs)..multiply(rd));
          corrections[dn] = c;
          final pc = identical(dn.parent, a.node)
              ? null
              : corrections[dn.parent];
          list.add(
            _SharePair(dn, sn, c, pc == null ? null : Matrix4.inverted(pc)),
          );
        }
        pairs = a.sharePairs = (s, list);
        a.shareCovered = {
          for (final p in list)
            if (p.sharer.mesh == null && p.source.mesh == null) p.sharer,
        };
      }
      for (final pair in pairs.$2) {
        final dn = pair.sharer, sn = pair.source;
        if (dn.mesh != null || sn.mesh != null) continue;
        final c = pair.correction, pi = pair.parentInverse;
        final Matrix4 want;
        if (identical(dn.parent, a.node) && identical(sn.parent, s.node)) {
          final src = s.base[sn] ?? sn.localTransform;
          final m = c == null ? src.clone() : src * c;
          a.base[dn] = m;
          want = a.scaled(m);
        } else if (c == null && pi == null) {
          want = sn.localTransform;
        } else {
          final m = _shareScratch..setFrom(pi ?? sn.localTransform);
          if (pi != null) m.multiply(sn.localTransform);
          if (c != null) m.multiply(c);
          want = m;
        }
        if (dn.localTransform == want) continue;
        final own = _shareOwn[dn] ??= Matrix4.zero();
        own.setFrom(want);
        dn.localTransform = own;
      }
    }
  }

  static bool _sameMatrix(Matrix4 a, Matrix4 b) {
    for (var i = 0; i < 16; i++) {
      if (a.storage[i] != b.storage[i]) return false;
    }
    return true;
  }
}
