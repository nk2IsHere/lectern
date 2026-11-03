part of 'slice_job.dart';

extension _SliceRigs on SliceRun {
  void _skeletons() {
    // Skeletons.
    for (final s in (g.files['skl'] ?? const <String>{}).toList()..sort()) {
      asset(s, 'skeleton', () {
        final skl = skeleton(s);
        final rel = 'skeletons/${safeFileName(_stem(s))}.json';
        write(
          rel,
          utf8.encode(
            jsonText({
              'joints': [
                for (final j in skl.joints)
                  {
                    'name': syms.nameOf(j.name) ?? hex64(j.name),
                    'parent': j.parentIndex,
                    'localPos': j.localPos,
                    'localQuat': j.localQuat,
                    'animTranslationScale': j.animTranslationScale,
                    'resourceGroups': j.resourceGroups,
                    // Where a mirrored resource writes this joint's value
                    // (Skeleton::Entry mMirrorBoneIndex; −1: none).
                    'mirror': j.mirrorBoneIndex,
                  },
              ],
            }),
          ),
        );
        return [rel];
      });
    }
  }

  void _rigs() {
    // Rigs: one per (mesh-list prop, skeleton) among character agents.
    chain = PropChain((crc) {
      final n = syms.nameOf(crc);
      final r = n == null ? null : input.root(n);
      return r is MetaPropertySet ? r : null;
    });
    final rigs = <String, SliceAgent>{};
    for (final a in g.agents) {
      if (a.kind != AgentKind.character) continue;
      // Named after the prop that sets the meshes; scene-set meshes are per agent.
      var key = safeFileName(_stem(a.meshProp ?? 'agent_${a.name}'));
      final first = rigs[key];
      if (first != null && first.skeleton != a.skeleton) {
        key = '${key}__${safeFileName(_stem(a.skeleton!))}';
      }
      rigs.putIfAbsent(key, () => a);
      rigOf[agentKey(a)] = 'rigs/$key.glb';
      rigMeshes.addAll(a.meshes.map((m) => m.$1.toLowerCase()));
    }
    for (final MapEntry(key: key, value: a) in rigs.entries) {
      asset(a.meshProp ?? a.name, 'rig', () {
        // Rig visibility = the prop's own defaults; per-agent overrides live in the manifest.
        final prop = a.meshProp == null
            ? null
            : input.root(a.meshProp!) as MetaPropertySet?;
        final glb = convertRigS1(
          skeleton(a.skeleton!),
          [
            for (final (m, _) in a.meshes)
              RigMesh(
                _stem(m),
                MeshS1.fromMeta(need(m)),
                visible:
                    (prop == null
                            ? null
                            : chain
                                  .lookup(prop, 'Mesh ${_stem(m)} - Visible')
                                  ?.value)
                        as bool? ??
                    true,
              ),
          ],
          name: key,
          textures: bind,
          names: syms,
        );
        checkGlb(glb);
        write('rigs/$key.glb', glb);
        return ['rigs/$key.glb'];
      }, extra: {'skeleton': a.skeleton, 'agent': a.name});
    }
  }

  void _meshes() {
    // Rigid meshes: every closure mesh not only used by rigs.
    final rigidUse = {
      for (final a in g.agents)
        if (!rigOf.containsKey(agentKey(a)))
          for (final (m, _) in a.meshes) m.toLowerCase(),
    };
    for (final m in (g.files['d3dmesh'] ?? const <String>{}).toList()..sort()) {
      final low = m.toLowerCase();
      if (rigMeshes.contains(low) && !rigidUse.contains(low)) continue;
      asset(m, 'mesh', () {
        final glb = convertMeshS1(
          MeshS1.fromMeta(need(m)),
          textures: bind,
          names: syms,
        );
        checkGlb(glb);
        final rel = 'meshes/${safeFileName(_stem(m))}.glb';
        write(rel, glb);
        return [rel];
      });
    }
  }
}
