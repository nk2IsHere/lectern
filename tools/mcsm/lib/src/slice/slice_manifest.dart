part of 'slice_job.dart';

extension _SliceManifest on SliceRun {
  void _manifest() {
    final ep = this.ep, menu = this.menu;
    // The mesh files as written, by their path in lower case: a mesh the
    // walk reached first through another spelling (obj_TNTsuper.prop's for
    // the agent's obj_TNTSuper.d3dmesh) is written under that one, and
    // Telltale's names don't depend on case, so an agent's outputs name the
    // file there is (a case-sensitive volume finds it, and the scene
    // instances it).
    final meshFiles = <String, String>{
      for (final a in assets)
        if (a['kind'] == 'mesh' && a['status'] == 'converted')
          for (final o in (a['outputs'] as List).cast<String>())
            o.toLowerCase(): o,
    };
    String meshFile(String m) {
      final p = 'meshes/${safeFileName(_stem(m))}.glb';
      return meshFiles[p.toLowerCase()] ?? p;
    }

    manifest = <String, Object?>{
      'slice': sliceName,
      'season': inst.profile.season,
      'scene': main,
      'converter': '3g-r2',
      'profile': profile?.toJson(),
      'warnings': warnings,
      'agents': [
        for (final a in g.agents)
          {
            'name': a.name,
            'kind': a.kind.name,
            'scene': ?a.scene,
            'attachAgent': a.attachAgent,
            'attachNode': hex64(a.attachNode),
            'rotation': a.rotation,
            'translation': a.translation,
            'startVisible': a.startVisible,
            'meshes': [
              for (final (m, v) in a.meshes) {'mesh': m, 'visible': v},
            ],
            'skeleton': a.skeleton,
            'meshProp': a.meshProp,
            'props': a.props,
            'parents': [
              for (final p in a.localProps.parents) input.nameOf(p) ?? hex64(p),
            ],
            'localKeys': {
              for (final g in a.localProps.groups)
                for (final (k, v) in g.entries)
                  hex64(k): {
                    'type': g.typeName,
                    'value': metaToJson(v, names: recordNames),
                  },
            },
            // Effective values (whole prop chain) where the .fscene needs
            // them; every other agent carries the props its scene sets on it
            // (the runtime reads the rest through `props`).
            'keys': {
              for (final MapEntry(key: crc, value: v)
                  in (const {
                            AgentKind.light,
                            AgentKind.camera,
                            AgentKind.scene,
                          }.contains(a.kind)
                          ? chain.flatten(a.localProps)
                          : chain.flattenLocal(a.localProps))
                      .entries)
                recordNames.nameOf(crc) ?? hex64(crc): metaToJson(
                  v.value,
                  names: recordNames,
                ),
            },
            'outputs': rigOf.containsKey(agentKey(a))
                ? {'rig': rigOf[agentKey(a)]}
                : {
                    'meshes': [for (final (m, _) in a.meshes) meshFile(m)],
                    // The other members of a mesh's Lua-built family (its
                    // "D3D Mesh" can be set to them at run time).
                    if (_altMeshes(a.meshes.map((m) => m.$1), meshFamilies)
                        case final alt when alt.isNotEmpty)
                      'altMeshes': [for (final m in alt) meshFile(m)],
                  },
          },
      ],
      'scenes': [
        for (final (sc, kind) in [
          if (ep == null)
            (main, null)
          else
            for (final s in ep.scenes) (s, '3d'),
          for (final a in addedScenes)
            if (input.vfs.resolve(a) != null)
              (
                a,
                ep == null
                    ? null
                    : a.toLowerCase().startsWith('logic')
                    ? 'logic'
                    : 'ui',
              ),
        ])
          {
            'name': sc,
            'renderPriority': () {
              for (final a in g.agents) {
                if (a.kind == AgentKind.scene &&
                    a.name.toLowerCase() == sc.toLowerCase()) {
                  return chain
                      .lookup(a.localProps, 'Scene Render Priority')
                      ?.value;
                }
              }
              return null;
            }(),
            'kind': ?kind,
            // UI scenes are drawn from their own assets too: each gets its
            // .fscene.
            if (kind == '3d' || kind == 'ui') 'fscene': _fscenePath(sc),
          },
      ],
      'files': {
        for (final e in g.files.entries) e.key: (e.value.toList()..sort()),
        // The install's archives: files of the Archives directory location,
        // so resources to the game. Menu_Main.lua asks
        // ResourceExists("MCSM_pc_PC_DLOG_J101_data.ttarch2") on PC and
        // shows "Critical Patch Required" when it is false.
        'ttarch2': [
          for (final f
              in Directory(inst.archivesDir).existsSync()
                  ? Directory(inst.archivesDir).listSync()
                  : const <FileSystemEntity>[])
            if (f is File && f.path.toLowerCase().endsWith('.ttarch2'))
              f.uri.pathSegments.last,
        ]..sort(),
      },
      'assets': assets,
      'references': [
        for (final r in g.references)
          {
            'ref': r.ref,
            'kind': r.kind,
            'from': r.from,
            if (eventPaths[r.ref] case final String path) 'event': path,
          },
      ],
      'unresolved': [
        for (final u in g.unresolved)
          {'ref': u.ref, 'kind': u.kind, 'from': u.from, 'reason': u.reason},
      ],
      // Files from the main menu's boot ([MenuFiles]): the game loads each
      // only while its set is enabled.
      if (menu != null)
        'setFiles': () {
          final walked = {
            for (final fs in g.files.values)
              for (final f in fs) f.toLowerCase(),
          };
          final held = {
            for (final MapEntry(:key, :value) in menu.sets.entries)
              if (walked.contains(key.toLowerCase())) key: value,
          };
          return {
            for (final set in {...held.values}.toList()..sort())
              set: [
                for (final MapEntry(:key, :value) in held.entries)
                  if (value == set) key,
              ]..sort(),
          };
        }(),
    };
  }
}
