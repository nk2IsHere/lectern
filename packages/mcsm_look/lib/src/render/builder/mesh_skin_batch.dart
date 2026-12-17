part of 'mesh_skinning.dart';

/// Our renderer's batched skinning (the own-renderer design, R0d): every
/// skinned mesh of a frame in one dispatch of the app's kernel
/// `compute/skin_batch.comp`, with CS_ApplySkinning's arithmetic per vertex.
/// Each mesh's vertices are skinned at a place of its own in one output
/// buffer that stays its own from frame to frame, which keeps its draws'
/// stream offsets and the draws themselves. Its source vertices are once per
/// mesh in one source buffer. The frame's palettes and object rows go in one
/// texel buffer bound by role.
const skinBatchShader = 'compute/skin_batch.comp';

/// The batch's output buffer: every skinned mesh's vertices at its base.
const skinBatchOut = 'skin:batch';

/// The batch's buffers kept by the builder: source vertices per mesh, an
/// output place per agent and mesh, and last frame's tables.
final class _SkinPool {
  final sourceAt = Expando<int>('s2 batch skinning source base');
  final outAt = <String, Map<String, int>>{};
  final sources = SkinSources();
  Uint8List? lastSources;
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
  Uint32List rows = Uint32List(256);
  final groups = SkinGroups();

  /// The palettes and object rows, written in place each frame (a plan's
  /// role bytes are copied when it is sent, before the next frame is
  /// built): a new buffer a frame was megabytes of garbage a second.
  Float32List texels = Float32List(0);
  final dispatch = SkinDispatch();

  /// Last frame's meshes, palettes and object blocks by place, the rows
  /// they gave and the views of the tables given to the roles: a table
  /// made of the same lists and blocks as last frame's holds the same
  /// bytes and goes by its view again, marked steady.
  // alloc: once per batch
  final draws = <MeshDraw?>[], palettes = <Float32List?>[];
  // alloc: once per batch
  final places = <Int32List?>[];
  // alloc: once per batch
  final objects = <Uint8List?>[];
  Uint32List lastRows = Uint32List(0);
  Uint8List? texelView, rowView, groupView;

  /// Each place's first texel float and the pose version of the rows that
  /// [texels] holds there, −1 for rows that no pose version vouches for.
  Int32List ats = Int32List(0);
  Int64List poses = Int64List(0);
}

/// Whether [keep]'s places [0, n) hold [skinned], [palettes] and [objects]
/// as last frame, which it then keeps for the next. A palette read in its
/// agent's skin table at [places] is the same table and places, its rows
/// compared as they are written ([_putRows]).
bool _samePlaces(
  _KeptBatch keep,
  List<_Skinned> skinned,
  List<Float32List> palettes,
  List<Int32List?> places,
  List<Uint8List> objects,
) {
  final n = skinned.length;
  var same = keep.draws.length == n;
  if (!same) {
    keep.draws.length = n;
    keep.palettes.length = n;
    keep.places.length = n;
    keep.objects.length = n;
  }
  for (var i = 0; i < n; i++) {
    final d = skinned[i].draw, p = palettes[i], o = objects[i];
    final at = places[i];
    if (identical(keep.draws[i], d) &&
        identical(keep.palettes[i], p) &&
        identical(keep.places[i], at) &&
        identical(keep.objects[i], o)) {
      continue;
    }
    same = false;
    keep.draws[i] = d;
    keep.palettes[i] = p;
    keep.places[i] = at;
    keep.objects[i] = o;
  }
  return same;
}

/// [bytes] given to a role as last frame's view [had] when [same], marked
/// steady, else as a new view marked rewritten.
Uint8List _markedView(
  BuildFrame f,
  Uint8List? had,
  bool same,
  TypedData data,
  int bytes,
) {
  final slots = f.context.slots;
  if (same && had != null && had.length == bytes) {
    slots?.markSteady(had);
    return had;
  }
  final view = Uint8List.sublistView(data, 0, bytes ~/ data.elementSizeInBytes);
  slots?.markRewritten(view);
  return view;
}

// alloc-cold: once per scene close.
/// The batch's places let go when an agent that had one left the game
/// ([gone]: a scene's close): the places are made on first use and never
/// reused, so the pool starts over and the next frame places the agents
/// that draw then (their draws made anew once, as at a scene's first frame).
/// Whether it started over.
bool forgetSkinPlaces(FrameMemory memory, bool Function(String agent) gone) {
  final pool = memory.passMemo['skin batch'];
  if (pool is! _SkinPool || !pool.outAt.keys.any(gone)) return false;
  memory.passMemo.remove('skin batch');
  return true;
}

// alloc-cold: a diagnostics line now and then.
/// The pool's size, for the builder's census: its places, the source
/// vertices' bytes and the output's.
String skinPoolCensus(
  FrameMemory memory,
) => switch (memory.passMemo['skin batch']) {
  final _SkinPool p =>
    'skin places ${p.outAt.length} agents, sources ${p.sources.length >> 20} '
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
  return pool.sources.add(src);
}

/// The frame's one skinning dispatch over [all], or null when none poses.
DispatchPlan? _finishBatched(BuildFrame f, List<_Skinned> all, String id) {
  final pool = _pool(f);
  // The posed meshes and the tables in kept scratch, the tables copied only
  // when they differ from the kept ones (perf: a record per mesh, the
  // tables, a groups list and a view per mesh a frame).
  final skinned = _posed..clear(), palettes0 = _palettes..clear();
  final places0 = _places..clear();
  final poses0 = _poses..clear();
  final objects = _objects..clear();
  var floats = 0;
  for (var i = 0; i < all.length; i++) {
    final s = all[i];
    final d = s.draw, a = d.agent;
    // A palette is read in place in its agent's skin table where the agent
    // has one.
    if (a.skinTable case final t?) {
      final places = t.posePalette(d.mesh.bones);
      skinned.add(s);
      palettes0.add(places == null ? _identityRows : t.rows);
      places0.add(places ?? _noPose);
      poses0.add(a.poseVersion);
      objects.add(drawObjectBlock(f, d));
      floats += d.mesh.bones.length * 12 + 12;
      continue;
    }
    final palette = a.bones?.call(d.mesh.bones);
    if (palette == null) {
      f.context.warnings.add('${a.name}/${d.stem}: no skeleton pose');
      continue;
    }
    skinned.add(s);
    palettes0.add(palette);
    places0.add(null);
    poses0.add(-1);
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
  if (keep.texels.length < floats) {
    keep
      ..texels = Float32List(floats * 2)
      ..poses.fillRange(0, keep.poses.length, -1);
  }
  if (keep.ats.length < n0) _growPlaces(keep, n0);
  final texels = keep.texels, ats = keep.ats, poses = keep.poses;
  // The rows read in place are compared with the texels' last frame's rows
  // as they are written, as a palette copied out is with its last copy.
  var rowsHeld = true;
  if (keep.rows.length < n0 * 12) keep.rows = Uint32List(n0 * 24);
  final rows = keep.rows..fillRange(0, n0 * 12, 0);
  final groups = keep.groups..clear();
  var at = 0;
  for (var i = 0; i < n0; i++) {
    final s = skinned[i], palette = palettes0[i], places = places0[i];
    final d = s.draw;
    final n = d.mesh.vertexCount;
    final (srcStride, _) = d.mesh.vertexBuffer(0);
    final start = at;
    if (places == null) {
      texels.setAll(at, palette);
      at += palette.length;
      poses[i] = -1;
    } else {
      final n = d.mesh.bones.length;
      // The rows of a place whose draw, rows, places, first texel and pose
      // version are last frame's are in the texels as last frame wrote them.
      final pose = poses0[i];
      final held =
          pose >= 0 &&
          poses[i] == pose &&
          ats[i] == at &&
          i < keep.draws.length &&
          identical(keep.draws[i], d) &&
          identical(keep.palettes[i], palette) &&
          identical(keep.places[i], places);
      if (!held && !_putRows(texels, at, n, places, palette)) {
        rowsHeld = false;
      }
      poses[i] = pose;
      at += n * 12;
    }
    ats[i] = start;
    rows
      ..[i * 12] = _batchSource(pool, d) >> 2
      ..[i * 12 + 1] = s.base >> 2
      ..[i * 12 + 2] = n
      ..[i * 12 + 3] = s.normals
      ..[i * 12 + 4] = srcStride
      ..[i * 12 + 5] = s.stride
      ..[i * 12 + 6] = start >> 2
      ..[i * 12 + 8] = groups.add(i, n);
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
  // The palettes and object rows hold the same bytes when every place
  // holds last frame's palette list and object block (each a new object
  // when its bytes change), the rows and groups when the rows are equal.
  final samePlaces =
      _samePlaces(keep, skinned, palettes0, places0, objects) && rowsHeld;
  final sameRows = _sameRows(keep, rows, n0 * 12);
  final groupCount = groups.count;
  final meshes = f.context.role(
    keep.meshRole,
    keep.rowView = _markedView(f, keep.rowView, sameRows, rows, n0 * 48),
  );
  final groupTable = f.context.role(
    keep.groupRole,
    keep.groupView = _markedView(
      f,
      keep.groupView,
      sameRows,
      groups.table,
      groupCount * 4,
    ),
  );
  final palettes = f.context.role(
    keep.role,
    keep.texelView = _markedView(
      f,
      keep.texelView,
      samePlaces,
      texels,
      floats * 4,
    ),
  );
  // The source vertices' view is a new object whenever they grow.
  final sources = pool.sources.view;
  if (identical(sources, pool.lastSources)) {
    f.context.slots?.markSteady(sources);
  } else {
    f.context.slots?.markGrown(sources, pool.lastSources);
    pool.lastSources = sources;
  }
  return keep.dispatch.kept(groupCount, sources) ??
      keep.dispatch.keep(
        _batchPlan(id, groupCount, palettes, meshes, groupTable, sources),
        groupCount,
        sources,
      );
}

// alloc-cold: a batch whose shape changed
DispatchPlan _batchPlan(
  String id,
  int groupCount,
  Uint8List palettes,
  Uint8List meshes,
  Uint8List groupTable,
  Uint8List sources,
) => DispatchPlan(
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
      'RawSkinSources': InlineBuffer(sources),
      'RawSkinOut': BufferRef(skinBatchOut),
    },
  ),
);

// alloc-cold: more places than any batch before
void _growPlaces(_KeptBatch keep, int n) {
  keep
    ..ats = (Int32List(n * 2)..fillRange(0, n * 2, -1))
    ..poses = (Int64List(n * 2)..fillRange(0, n * 2, -1));
}

/// Whether [rows]' first [n] words are [keep]'s last, which it then keeps.
bool _sameRows(_KeptBatch keep, Uint32List rows, int n) {
  var same = keep.lastRows.length == n;
  if (!same) keep.lastRows = Uint32List(n);
  final last = keep.lastRows;
  for (var i = 0; i < n; i++) {
    if (last[i] != rows[i]) {
      same = false;
      last[i] = rows[i];
    }
  }
  return same;
}

/// Writes the rows of [joints] joints at [at] of [texels], each joint's
/// three rows from [table] at its place in [places], the identity's for a
/// joint without a place or for every joint when [places] is empty.
/// Returns true when [texels] held the same floats there, bit for bit.
bool _putRows(
  Float32List texels,
  int at,
  int joints,
  Int32List places,
  Float32List table,
) {
  var held = true;
  for (var k = 0; k < joints; k++) {
    final p = places.isEmpty ? -1 : places[k];
    final rows = p < 0 ? _identityRows : table;
    final from = p < 0 ? 0 : p * 12, o = at + k * 12;
    var same = true;
    for (var c = 0; c < 12 && same; c++) {
      final x = rows[from + c], y = texels[o + c];
      same = x == y && x.isNegative == y.isNegative;
    }
    if (same) continue;
    held = false;
    texels.setRange(o, o + 12, rows, from);
  }
  return held;
}

/// The rows of a joint without a place in its skeleton.
final _identityRows = Float32List(12)
  ..[0] = 1
  ..[5] = 1
  ..[10] = 1;

/// The places of an agent without a pose. Every joint takes the
/// identity's rows.
final _noPose = Int32List(0);

/// [_finishBatched]'s scratch, kept from frame to frame.
final _posed = KeptList<_Skinned>();
final _palettes = KeptList<Float32List>();
final _places = KeptList<Int32List?>();
final _poses = KeptList<int>();
final _objects = KeptList<Uint8List>();
final _objectBytes = Uint8List(48);
final _objectFloats = Float32List.view(_objectBytes.buffer);
