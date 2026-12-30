import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart' show addFsceneMeshes;
import 'package:mcsm_paths/mcsm_paths.dart' show GameFile;
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

/// Where a mesh's editable form is: a GLB and, for a rig's GLB (several
/// meshes and a skin), the glTF mesh's name; null takes the GLB's own
/// editable mesh. [name] is the GLB as the scene asks for it (its stem, or
/// `rigs/<rig>`), which S1's primitives are named by: on a volume that keeps
/// case [file] can spell it otherwise (slice files' case lookup).
typedef MeshSource = ({GameFile file, String? mesh, String name});

/// Concatenates the batches of [meshes] (by stem) into one pool per vertex
/// layout (skinned meshes, with joints and weights, land in pools of their
/// own), written as GLBs into [outDir]. A mesh's primitives share its
/// vertices: they go in once, at the mesh's base vertex, and each primitive
/// keeps its own indices (relative to the mesh) as a range of the pool's
/// 32-bit index buffer.
///
/// The editable glTF mesh is the input, never the shipped `<name> streams`
/// copy; a mesh without one is listed in [skipped]. [fscene] (S1) packs each
/// primitive on vertices of its own as `fsceneVertices` does.
({List<CookedPool> pools, Map<String, List<CookedBatch>> meshes}) cookGeometry(
  Map<String, MeshSource> meshes,
  String outDir,
  List<String> skipped, {
  bool fscene = false,
}) {
  final pools = GeometryPools(generator: 'mcsm_convert');
  final batches = <String, List<CookedBatch>>{};
  final read = <GameFile, ({Map<String, Object?> json, Uint8List bin})>{};
  final stems = meshes.keys.toList()..sort();
  for (final stem in stems) {
    final src = meshes[stem]!;
    final glb = read[src.file] ??= readGlb(src.file.bytes());
    final j = glb.json;
    final mesh = [
      for (final m in (j['meshes'] as List?) ?? const [])
        if (src.mesh == null
            ? !((m as Map)['name'] as String? ?? '').endsWith(' streams')
            : (m as Map)['name'] == src.mesh)
          m,
    ].firstOrNull;
    if (mesh == null) {
      skipped.add(stem);
      continue;
    }
    final prims = (mesh['primitives']! as List).cast<Map<String, Object?>>();
    if (fscene) {
      addFsceneMeshes(pools, batches, glb, src.name, mesh: src.mesh);
      continue;
    }
    // Primitives of one mesh share one attribute set in our slices; the
    // pool is chosen by the first's layout and the vertices go in once.
    // The converter numbers TEXCOORD_n in each mesh's own set order and
    // names the shipped set in extras.uvSets (`uv<set>` → n); a pool's
    // streams are named by the shipped set (`UV<set>`), so two meshes whose
    // TEXCOORD_1 are different sets never share a stream.
    final uvSets = {
      for (final MapEntry(:key, :value)
          in (((mesh['extras'] as Map?)?['uvSets'] as Map?) ?? const {})
              .entries)
        'TEXCOORD_$value': 'UV${(key as String).substring(2)}',
    };
    final attrs = {
      for (final MapEntry(:key, :value)
          in (prims.first['attributes']! as Map).cast<String, int>().entries)
        (uvSets[key] ??
                (key.startsWith('TEXCOORD_') ? 'UV${key.substring(9)}' : key)):
            value,
    };
    final (:pool, :baseVertex) = pools.addVertices(j, glb.bin, attrs);
    final out = <CookedBatch>[];
    for (final p in prims) {
      final (:firstIndex, :indexCount) = pools.addIndices(
        pool,
        j,
        glb.bin,
        p['indices']! as int,
      );
      out.add(
        CookedBatch(
          pool: pool,
          firstIndex: firstIndex,
          indexCount: indexCount,
          baseVertex: baseVertex,
          material: (p['material'] as int?) ?? -1,
          startIndex:
              ((p['extras'] as Map?)?['telltale'] as Map?)?['mStartIndex']
                  as int? ??
              -1,
          sphere: _sphereOf(p),
        ),
      );
    }
    // The shadow batches (the shadow maps' own index buffer): the mesh's
    // extras name each one's indices and batch record.
    for (final s
        in ((mesh['extras'] as Map?)?['shadowBatches'] as List?) ?? const []) {
      final b = s as Map;
      final (:firstIndex, :indexCount) = pools.addIndices(
        pool,
        j,
        glb.bin,
        b['indices']! as int,
      );
      final t = b['telltale'] as Map?;
      out.add(
        CookedBatch(
          pool: pool,
          firstIndex: firstIndex,
          indexCount: indexCount,
          baseVertex: baseVertex,
          material: (b['material'] as int?) ?? -1,
          startIndex: t?['mStartIndex'] as int? ?? -1,
          sphere: _sphereOf({
            'extras': {'telltale': t},
          }),
          shadow: true,
        ),
      );
    }
    batches[stem] = out;
  }
  return (pools: pools.write(outDir), meshes: batches);
}

/// A primitive's bounding sphere from its T3MeshBatch extras (centre xyz,
/// radius), or an unknown one.
List<double> _sphereOf(Map<String, Object?> p) {
  final t = (p['extras'] as Map?)?['telltale'] as Map?;
  final s = t?['mBoundingSphere'] as Map?;
  final c = s?['mCenter'] as List?;
  final r = s?['mRadius'] as num?;
  if (c == null || r == null) return const [0, 0, 0, -1];
  return [for (final v in c) (v as num).toDouble(), r.toDouble()];
}
