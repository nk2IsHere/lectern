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
  _KeptBatch(String key)
    : role = FrameRole('skin batch $key'),
      meshRole = FrameRole('skin batch meshes $key'),
      groupRole = FrameRole('skin batch groups $key');
  final FrameRole role;

  /// The mesh and group tables, bound by role from this batch's own
  /// scratch, so a skinned set that changes (a mouth mesh toggling with
  /// lip sync) leaves the dispatch as it was and copies no table (perf:
  /// both tables copied on a quarter of the frames).
  final FrameRole meshRole, groupRole;
  Uint32List rows = Uint32List(256), groups = Uint32List(1024);
  int groupCount = -1;

  /// The palettes and object rows, written in place each frame (a plan's
  /// role bytes are copied when it is sent, before the next frame is
  /// built): a new buffer a frame was megabytes of garbage a second.
  Float32List texels = Float32List(0);
  DispatchPlan? plan;

  /// The sources view [plan] binds.
  Uint8List? planSources;
}

/// The batch's places let go when an agent that had one left the game
/// ([gone]: a scene's close): the places are made on first use and never
/// reused, so the pool starts over and the next frame places the agents
/// that draw then (their draws made anew once, as at a scene's first frame).
/// Whether it started over.
// alloc-cold: once per scene close.
bool forgetSkinPlaces(FrameMemory memory, bool Function(String agent) gone) {
  final pool = memory.passMemo['skin batch'];
  if (pool is! _SkinPool || !pool.outAt.keys.any(gone)) return false;
  memory.passMemo.remove('skin batch');
  return true;
}

/// The pool's size, for the builder's census: its places, the source
/// vertices' bytes and the output's.
// alloc-cold: a diagnostics line now and then.
String skinPoolCensus(FrameMemory memory) =>
    switch (memory.passMemo['skin batch']) {
      final _SkinPool p =>
        'skin places ${p.outAt.length} agents, sources ${p.sourceBytes >> 20} '
            'MB, out ${p.outBytes >> 20} MB',
      _ => 'skin places none',
    };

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
  // The posed meshes and the tables in kept scratch, the tables copied only
  // when they differ from the kept ones (perf: a record per mesh, the
  // tables, a groups list and a view per mesh a frame).
  final skinned = _posed..clear(), palettes0 = _palettes..clear();
  final objects = _objects..clear();
  var floats = 0;
  for (var i = 0; i < all.length; i++) {
    final s = all[i];
    final d = s.draw;
    final palette = d.agent.bones?.call(d.mesh.bones);
    if (palette == null) {
      f.context.warnings.add('${d.agent.name}/${d.stem}: no skeleton pose');
      continue;
    }
    skinned.add(s);
    palettes0.add(palette);
    objects.add(drawObjectBlock(f, d));
    floats += palette.length + 12;
  }
  if (skinned.isEmpty) return null;
  final n0 = skinned.length;
  final keep = pool.kept[skinned[0].draw.agent.name] ??= _KeptBatch(
    skinned[0].draw.agent.name,
  );
  // The palettes, then each mesh's object rows: BufferObject's world matrix,
  // its first member (three vec4s).
  if (keep.texels.length < floats) keep.texels = Float32List(floats * 2);
  final texels = keep.texels;
  if (keep.rows.length < n0 * 12) keep.rows = Uint32List(n0 * 24);
  final rows = keep.rows..fillRange(0, n0 * 12, 0);
  var groupCount = 0;
  var at = 0;
  for (var i = 0; i < n0; i++) {
    final s = skinned[i], palette = palettes0[i];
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
      ..[i * 12 + 8] = groupCount;
    final g = (n + 63) >> 6;
    if (keep.groups.length < groupCount + g) {
      keep.groups = Uint32List((groupCount + g) * 2)..setAll(0, keep.groups);
    }
    keep.groups.fillRange(groupCount, groupCount + g, i);
    groupCount += g;
    at += palette.length;
  }
  final objectFloats = _objectFloats, objectBytes = _objectBytes;
  for (var i = 0; i < n0; i++) {
    final object = objects[i];
    rows[i * 12 + 7] = at >> 2;
    final len = object.length < 48 ? object.length : 48;
    objectBytes.setRange(0, len, object);
    for (var k = 0; k < 12 && k * 4 + 4 <= object.length; k++) {
      texels[at + k] = objectFloats[k];
    }
    at += 12;
  }
  f.context.buffer(skinBatchOut, pool.outBytes);
  final meshes = f.context.role(
    keep.meshRole,
    Uint8List.sublistView(rows, 0, n0 * 12),
  );
  final groupTable = f.context.role(
    keep.groupRole,
    Uint8List.sublistView(keep.groups, 0, groupCount),
  );
  final palettes = f.context.role(
    keep.role,
    Uint8List.sublistView(texels, 0, floats),
  );
  final had = keep.plan;
  if (had != null &&
      keep.groupCount == groupCount &&
      identical(keep.planSources, pool.sourceView)) {
    return had;
  }
  keep
    ..groupCount = groupCount
    ..planSources = pool.sourceView;
  return keep.plan = DispatchPlan(
    'skin batch',
    id,
    [groupCount, 1, 1],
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

/// [_finishBatched]'s scratch, kept from frame to frame.
final _posed = KeptList<_Skinned>();
final _palettes = KeptList<Float32List>();
final _objects = KeptList<Uint8List>();
final _objectBytes = Uint8List(48);
final _objectFloats = Float32List.view(_objectBytes.buffer);
