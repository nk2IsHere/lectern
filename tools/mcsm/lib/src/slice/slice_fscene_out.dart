part of 'slice_job.dart';

extension _SliceFsceneOut on SliceRun {
  SliceResult _fscenes() {
    // The .fscene, built from the manifest exactly as a reader would see it:
    // rig node indices from the rigs written above, joint indices from the
    // skeletons.
    final rigNodes = <String, Map<String, int>>{
      for (final a in assets)
        if (a['kind'] == 'rig' && a['status'] == 'converted')
          for (final o in (a['outputs'] as List).cast<String>())
            // A rig's S2 mesh streams sit in glbs of their own in meshes/.
            if (o.startsWith('rigs/') && o.endsWith('.glb'))
              o: {
                for (final (i, n)
                    in (readGlb(File('$dir/$o').readAsBytesSync()).json['nodes']
                            as List)
                        .cast<Map>()
                        .indexed)
                  if (n['name'] case final String name) name: i,
              },
    };
    final skeletonJoints = {
      for (final MapEntry(key: k, value: s) in skeletons.entries)
        k: {for (final (i, j) in s.joints.indexed) j.name: i},
    };
    // One per 3D scene of an episode, each from its own agents.
    final decoded = jsonDecode(jsonText(manifest)) as Map<String, Object?>;
    final index = SliceSceneIndex(decoded);
    for (final sc in [
      ...?ep?.scenes,
      if (ep == null) main,
      if (ep != null)
        for (final a in addedScenes)
          if (input.vfs.resolve(a) != null &&
              !a.toLowerCase().startsWith('logic'))
            a,
    ]) {
      asset(sc, 'scene', () {
        final doc = buildSliceScene(
          decoded,
          scene: sc,
          rigNodes: rigNodes,
          skeletonJoints: skeletonJoints,
          index: index,
        );
        final rel = _fscenePath(sc);
        write(rel, utf8.encode(writeFscene(doc)));
        return [rel];
      });
    }

    final failed = assets.where((a) => a['status'] != 'converted').length;
    write('manifest.json', utf8.encode(jsonText(manifest)));
    // The clip census: what the game can play that the slice lacks.
    final audit = sliceClipAudit(gaps: g.gaps, assets: assets, exists: written);
    write('audit.json', utf8.encode(jsonText(audit)));
    // The records join the manifest: an episode's folder holds its manifest
    // and its assets.
    foldSliceRecords(dir);
    return SliceResult(
      dir,
      assets.length - failed,
      failed,
      g.unresolved.length,
      clipGaps: audit['count'] as int,
      archive: archive,
    );
  }
}
