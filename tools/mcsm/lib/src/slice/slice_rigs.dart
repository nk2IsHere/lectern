part of 'slice_job.dart';

/// An S2 mesh: it carries its T3MeshData (meshes.md "D3DMesh, S2").
bool _isT3Mesh(MetaFile f) =>
    (f.root as MetaObject).extra.containsKey('meshData');

extension _SliceRigs on SliceRun {
  /// An S2 material's `Material - Blend Mode` through its prop chain (its
  /// parents are the material props), for the GLB's alpha mode.
  int? _blendMode(MetaPropertySet material) =>
      switch (chain.lookup(material, 'Material - Blend Mode')?.value) {
        final MetaObject e => e['mVal'] as int?,
        final int v => v,
        _ => null,
      };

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
        bool visible(String m) =>
            (prop == null
                    ? null
                    : chain.lookup(prop, 'Mesh ${_stem(m)} - Visible')?.value)
                as bool? ??
            true;
        final files = [for (final (m, _) in a.meshes) (m, need(m))];
        // S2 meshes carry their T3MeshData (meshes.md "D3DMesh, S2").
        final glb = files.any((x) => _isT3Mesh(x.$2))
            ? convertT3MeshRig(
                skeleton(a.skeleton!),
                [
                  for (final (m, f) in files)
                    T3RigMesh(
                      _stem(m),
                      T3Mesh.fromMeta(f),
                      visible: visible(m),
                    ),
                ],
                name: key,
                textures: bind,
                blendMode: _blendMode,
                names: CompositeSymbolNames([
                  syms,
                  for (final (_, f) in files)
                    MapSymbolNames(f.debugStrings ?? const []),
                ]),
              )
            : convertD3dMeshRig(
                skeleton(a.skeleton!),
                [
                  for (final (m, f) in files)
                    RigMesh(_stem(m), D3dMesh.fromMeta(f), visible: visible(m)),
                ],
                name: key,
                textures: bind,
                names: syms,
              );
        checkGlb(glb);
        write('rigs/$key.glb', glb);
        return ['rigs/$key.glb', ..._t3Streams(files)];
      }, extra: {'skeleton': a.skeleton, 'agent': a.name});
    }
  }

  Future<void> _meshes() async {
    // Rigid meshes: every closure mesh not only used by rigs.
    final rigidUse = {
      for (final a in g.agents)
        if (!rigOf.containsKey(agentKey(a)))
          for (final (m, _) in a.meshes) m.toLowerCase(),
    };
    final meshes = [
      for (final m in (g.files['d3dmesh'] ?? const <String>{}).toList()..sort())
        if (!rigMeshes.contains(m.toLowerCase()) ||
            rigidUse.contains(m.toLowerCase()))
          m,
    ];
    // A part without the textures reads their sampler states one by one
    // (_partTexture), on this isolate.
    if (onlyMaterials || onlyShaders) {
      for (final m in meshes) {
        asset(m, 'mesh', () {
          final f = need(m);
          final glb = _isT3Mesh(f)
              ? convertT3Mesh(
                  T3Mesh.fromMeta(f),
                  textures: bind,
                  names: fileSymbolNames(f, syms),
                  blendMode: _blendMode,
                )
              : convertD3dMesh(
                  D3dMesh.fromMeta(f),
                  textures: bind,
                  names: syms,
                );
          checkGlb(glb);
          final rel = 'meshes/${safeFileName(_stem(m))}.glb';
          write(rel, glb);
          return {
            rel,
            ..._t3Streams([(m, f)]),
          }.toList();
        });
      }
      return;
    }
    pool.share(sliceTextures, texInfo);
    await pooledAssets(
      meshes.length,
      source: (i) => meshes[i],
      kind: 'mesh',
      job: (i) => PoolJob('mesh', const [], meshes[i]),
    );
  }

  /// S2 meshes' vertex states as shipped, for S2's own shaders, added to
  /// `meshes/<stem>.glb` (mcsm_convert's withMeshStreams), a glb of their
  /// own for a rig's meshes; S1 meshes get none.
  List<String> _t3Streams(List<(String, MetaFile)> files) => [
    for (final (m, f) in files)
      if (_isT3Mesh(f))
        () {
          final rel = 'meshes/${safeFileName(_stem(m))}.glb';
          final glb = File('$dir/$rel');
          write(
            rel,
            withMeshStreams(
              glb.existsSync() ? glb.readAsBytesSync() : null,
              T3Mesh.fromMeta(f),
            ),
          );
          return rel;
        }(),
  ];
}
