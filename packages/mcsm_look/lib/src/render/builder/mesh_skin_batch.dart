part of 'mesh_skinning.dart';

/// Our renderer's batched skinning (the own-renderer design, R0d): every
/// skinned mesh of a frame in one dispatch of `mcsm/skin_batch.comp`, with
/// CS_ApplySkinning's arithmetic per vertex, when the slice carries it.
/// Each mesh's vertices are skinned at a place of its own in one output
/// buffer that stays its own from frame to frame (so its draws keep their
/// stream offsets and stay kept); its source vertices sit once per mesh in
/// one source buffer; the frame's palettes and object rows go in one texel
/// buffer bound by role.
const skinBatchShader = 'mcsm/skin_batch.comp';

/// The batch's output buffer: every skinned mesh's vertices at its base.
const skinBatchOut = 'skin:batch';

/// Whether the frame skins in one dispatch (the slice has the program).
bool _batched(BuildFrame f) =>
    f.index.shaders.containsKey(skinBatchShader) &&
    f.context.programOrNull('CS_ApplySkinning') != null;

/// The batch's buffers kept by the builder: source vertices per mesh, an
/// output place per agent and mesh, and last frame's tables.
final class _SkinPool {
  final sourceAt = Expando<int>('s2 batch skinning source base');
  final outAt = <String, Map<String, int>>{};
  Uint8List sources = Uint8List(1 << 16);
  int sourceBytes = 0;

  /// The sources as bound: a new object whenever they grew, so the plan
  /// codec sends them again.
  Uint8List sourceView = Uint8List(0);
  int outBytes = 0;

  /// Each batch's tables, dispatch and role, kept from frame to frame: the
  /// main view's and each UI view's (addUiViews skins a view's meshes in
  /// a batch of its own), by the batch's first agent.
  final kept = <String, _KeptBatch>{};
}

final class _KeptBatch {
  _KeptBatch(String key) : role = FrameRole('skin batch $key');
  final FrameRole role;

  /// The palettes and object rows, written in place each frame (a plan's
  /// role bytes are copied when it is sent, before the next frame is
  /// built): a new buffer a frame was megabytes of garbage a second.
  Float32List texels = Float32List(0);
  Uint8List? meshes, groups;
  DispatchPlan? plan;

  /// The sources view [plan] binds.
  Uint8List? planSources;
}

_SkinPool _pool(BuildFrame f) =>
    (f.memory.passMemo['skin batch'] ??= _SkinPool()) as _SkinPool;

/// [d]'s mesh's place in the batch's output (bytes), made on its first
/// use, [stride] bytes a vertex.
int _batchOut(BuildFrame f, MeshDraw d, int stride) {
  final pool = _pool(f);
  return (pool.outAt[d.agent.name] ??= {})[d.stem] ??= _newOut(pool, d, stride);
}

// The miss path in a function of its own: an inline closure capturing
// locals gives the caller a context on every call, hits included (perf).
int _newOut(_SkinPool pool, MeshDraw d, int stride) {
  final at = pool.outBytes;
  pool.outBytes += d.mesh.vertexCount * stride;
  return at;
}

/// [d]'s mesh's source vertices' place in the batch's sources (bytes),
/// appended on the mesh's first use.
int _batchSource(_SkinPool pool, MeshDraw d) =>
    pool.sourceAt[d.mesh] ??= _newSource(pool, d);

// The miss path in a function of its own: an inline closure capturing
// locals gives the caller a context on every call, hits included (perf).
int _newSource(_SkinPool pool, MeshDraw d) {
  final (_, src) = d.mesh.vertexBuffer(0);
  final at = pool.sourceBytes;
  final end = at + ((src.length + 3) & ~3);
  if (end > pool.sources.length) {
    var size = pool.sources.length;
    while (size < end) {
      size *= 2;
    }
    pool.sources = Uint8List(size)..setRange(0, at, pool.sources);
  }
  pool.sources.setRange(at, at + src.length, src);
  pool.sourceBytes = end;
  pool.sourceView = Uint8List.sublistView(pool.sources, 0, end);
  return at;
}

/// The frame's one skinning dispatch over [all], or null when none poses.
DispatchPlan? _finishBatched(BuildFrame f, List<_Skinned> all, String id) {
  final pool = _pool(f);
  final posed = <(_Skinned, Float32List, Uint8List)>[];
  var floats = 0;
  for (final s in all) {
    final d = s.draw;
    final palette = d.agent.bones?.call(d.mesh.bones);
    if (palette == null) {
      f.context.warnings.add('${d.agent.name}/${d.stem}: no skeleton pose');
      continue;
    }
    posed.add((s, palette, drawObjectBlock(f, d)));
    floats += palette.length + 12;
  }
  if (posed.isEmpty) return null;
  final keep = pool.kept[posed.first.$1.draw.agent.name] ??= _KeptBatch(
    posed.first.$1.draw.agent.name,
  );
  // The palettes, then each mesh's object rows: BufferObject's world matrix,
  // its first member (three vec4s).
  if (keep.texels.length < floats) keep.texels = Float32List(floats * 2);
  final texels = keep.texels;
  final rows = Uint32List(posed.length * 12);
  final groups = <int>[];
  var at = 0;
  for (final (i, (s, palette, _)) in posed.indexed) {
    final d = s.draw;
    final n = d.mesh.vertexCount;
    final (srcStride, _) = d.mesh.vertexBuffer(0);
    texels.setAll(at, palette);
    rows
      ..[i * 12] = _batchSource(pool, d) >> 2
      ..[i * 12 + 1] = s.base >> 2
      ..[i * 12 + 2] = n
      ..[i * 12 + 3] = s.normals
      ..[i * 12 + 4] = srcStride
      ..[i * 12 + 5] = s.stride
      ..[i * 12 + 6] = at >> 2
      ..[i * 12 + 8] = groups.length;
    for (var g = 0; g < (n + 63) >> 6; g++) {
      groups.add(i);
    }
    at += palette.length;
  }
  for (final (i, (_, _, object)) in posed.indexed) {
    rows[i * 12 + 7] = at >> 2;
    final bytes = ByteData.sublistView(object);
    for (var k = 0; k < 12 && k * 4 + 4 <= object.length; k++) {
      texels[at + k] = bytes.getFloat32(k * 4, Endian.little);
    }
    at += 12;
  }
  f.context.buffer(skinBatchOut, pool.outBytes);
  final rowBytes = rows.buffer.asUint8List();
  final groupBytes = Uint32List.fromList(groups).buffer.asUint8List();
  // The tables as last frame's objects while they hold byte for byte (most
  // frames keep the same skinned set), so the dispatch is kept too.
  final meshes = _same(keep.meshes, rowBytes) ? keep.meshes! : rowBytes;
  final groupTable = _same(keep.groups, groupBytes) ? keep.groups! : groupBytes;
  final palettes = f.context.role(
    keep.role,
    Uint8List.sublistView(texels, 0, floats),
  );
  final had = keep.plan;
  if (had != null &&
      identical(meshes, keep.meshes) &&
      identical(groupTable, keep.groups) &&
      identical(keep.planSources, pool.sourceView)) {
    return had;
  }
  keep
    ..meshes = meshes
    ..groups = groupTable
    ..planSources = pool.sourceView;
  return keep.plan = DispatchPlan(
    'skin batch',
    id,
    [groups.length, 1, 1],
    StageResources(
      textures: {
        'sSkinningBuffer': BufferTexture(palettes, 'R32G32B32A32_FLOAT'),
      },
      storage: {
        'RawSkinMeshes': InlineBuffer(meshes),
        'RawSkinGroups': InlineBuffer(groupTable),
        'RawSkinSources': InlineBuffer(pool.sourceView),
        'RawSkinOut': BufferRef(skinBatchOut),
      },
    ),
  );
}

bool _same(Uint8List? a, Uint8List b) {
  if (a == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
