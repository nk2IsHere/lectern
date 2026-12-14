import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import 'effect_passes.dart' show BuildFrame;
import 'mesh_draws.dart';
import 'shadow_casters.dart';

/// Our renderer's batched cull of the key light's caster sets: every set's
/// CS_CullShadowCasters of a frame in one dispatch of the app's kernel
/// `compute/cull_shadow_casters_batch.comp`, with the exe's arithmetic per
/// mesh batch. The exe dispatches once per set; in a heavy free walk that
/// was about 376 dispatches and 752 plan buffers a frame, about a tenth of
/// the UI thread's record on the RTX and every place of the runner's frame
/// table. Each set writes its arguments and start cascades at a place of its
/// own, [casterStride] batches from slot 0, so its draws keep their offsets
/// and their start view starts on a 256-byte boundary.
const cullBatchKernel = 'compute/cull_shadow_casters_batch.comp';

/// The buffers of every set's indirect arguments (5 words a batch) and start
/// cascades (a word a batch).
const casterArgsBuffer = 'casterArgs', casterStartBuffer = 'casterStart';

/// The batches of a set's place: a multiple of 64, so a set's start view of
/// R32_UINT texels starts on a 256-byte boundary, the largest texel buffer
/// offset alignment that Vulkan and Metal ask.
int get casterStride => _stride;
int _stride = 64;

final _objectsRole = FrameRole('cascadeCull objects'),
    _batchesRole = FrameRole('cascadeCull batches');

/// Adds the cull of [casters] to [f]'s plan, with the cascades' planes in
/// [cascadesTex], and sets [casterStride] for the caster pass.
void cullCasterSets(
  BuildFrame f,
  List<ShadowCaster> casters,
  TextureRef cascadesTex,
) {
  final c = f.context;
  if (casters.isEmpty) return;
  var most = 0, slots = 0, batches = 0;
  for (var i = 0; i < casters.length; i++) {
    final cs = casters[i];
    final n = cs.draws.length;
    if (n > most) most = n;
    if (cs.slot + 1 > slots) slots = cs.slot + 1;
    batches += n;
  }
  final stride = (most + 63) & ~63;
  if (stride > _stride) _stride = stride;
  c
    ..buffer(casterArgsBuffer, slots * _stride * 20)
    ..buffer(casterStartBuffer, slots * _stride * 4);
  final keep = f.memory.passMemo['cascadeCull batch'] ??= _CullKeep();
  keep as _CullKeep;
  final words = 4 + batches * 12;
  if (keep.table.length < words) keep.table = Uint32List(words * 2);
  if (keep.texels.length < casters.length * 12) {
    keep.texels = Float32List(casters.length * 24);
    keep.texelBytes = keep.texels.buffer.asUint8List();
  }
  final table = keep.table, texels = keep.texels;
  final texelBytes = keep.texelBytes;
  table
    ..[0] = batches
    ..[1] = 0
    ..[2] = 0
    ..[3] = 0;
  var sameObjects = keep.objects.length == casters.length;
  if (!sameObjects) keep.objects.length = casters.length;
  var e = 4;
  for (var i = 0; i < casters.length; i++) {
    final cs = casters[i];
    final base = cs.slot * _stride;
    final bounds = meshBounds(cs);
    final words8 = _boundWords[bounds] ??= _wordsOf(bounds);
    for (var b = 0; b < cs.draws.length; b++) {
      table
        ..setRange(e, e + 8, words8, b * 8)
        ..[e + 8] = i * 3
        ..[e + 9] = base + b
        ..[e + 10] = base + b
        ..[e + 11] = 0;
      e += 12;
    }
    // The set's world matrix: the first member of its first draw's
    // BufferObject, three vec4s. A block is a new object whenever its bytes
    // change ([drawObjectBlock]).
    final object = drawObjectBlock(f, cs.draws.first);
    if (!identical(keep.objects[i], object)) {
      sameObjects = false;
      keep.objects[i] = object;
    }
    final len = object.length < 48 ? object.length : 48;
    texelBytes.setRange(i * 48, i * 48 + len, object);
  }
  final sameTable = _sameWords(keep, table, words);
  final objects = c.role(
    _objectsRole,
    keep.objectsView = _view(
      f,
      keep.objectsView,
      sameObjects,
      texels,
      casters.length * 48,
    ),
  );
  final batchTable = c.role(
    _batchesRole,
    keep.tableView = _view(f, keep.tableView, sameTable, table, words * 4),
  );
  final groups = (batches + 63) >> 6;
  var plan = keep.plan;
  if (plan == null ||
      plan.groups[0] != groups ||
      !identical(keep.cascadesTex, cascadesTex)) {
    // alloc: a cull of another size or cascades buffer
    plan = keep.plan = DispatchPlan(
      'cascadeCull',
      cullBatchKernel,
      [groups, 1, 1],
      StageResources(
        textures: {
          'sBufferIndirectArgs': cascadesTex,
          'sCullObjects': BufferTexture(objects, 'R32G32B32A32_FLOAT'),
        },
        storage: {
          'RawCullBatches': InlineBuffer(batchTable),
          'u0': const BufferRef(casterArgsBuffer, format: 'R32_UINT'),
          'u1': const BufferRef(casterStartBuffer, format: 'R32_UINT'),
        },
      ),
    );
    keep.cascadesTex = cascadesTex;
  }
  c.passes.add(plan);
}

/// The batch's tables and dispatch, kept from frame to frame.
final class _CullKeep {
  Uint32List table = Uint32List(0), lastTable = Uint32List(0);
  Float32List texels = Float32List(0);
  Uint8List texelBytes = Uint8List(0);
  // alloc: once per scene's memory
  final objects = <Uint8List?>[];
  Uint8List? objectsView, tableView;
  DispatchPlan? plan;
  TextureRef? cascadesTex;
}

/// A set's mesh bounds as words, made once per bounds list.
final _boundWords = Expando<Uint32List>('cascade cull bound words');

// alloc-cold: a set's bounds' first cull
Uint32List _wordsOf(Uint8List bounds) =>
    Uint32List.view(bounds.buffer, bounds.offsetInBytes, bounds.length >> 2);

/// Whether [table]'s first [n] words are [keep]'s last, which it then keeps.
bool _sameWords(_CullKeep keep, Uint32List table, int n) {
  var same = keep.lastTable.length == n;
  if (!same) keep.lastTable = Uint32List(n);
  final last = keep.lastTable;
  for (var i = 0; i < n; i++) {
    if (last[i] != table[i]) {
      same = false;
      last[i] = table[i];
    }
  }
  return same;
}

/// [bytes] of [data] given to a role as last frame's view [had] when [same],
/// marked steady, else as a new view marked rewritten (as the skin batch's).
Uint8List _view(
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
  // alloc: a table or object rows that changed this frame
  final view = Uint8List.view(data.buffer, data.offsetInBytes, bytes);
  slots?.markRewritten(view);
  return view;
}

/// Caster set [k]'s batch [b]'s indirect arguments at its set's place, made
/// once per stride.
BufferRef casterArgsRef(int k, int b) {
  if (_refsStride != _stride) {
    _argRefs.clear();
    _startRefs.clear();
    _refsStride = _stride;
  }
  final byBatch = _argRefs[k] ??= [];
  while (byBatch.length <= b) {
    byBatch.add(
      BufferRef(
        casterArgsBuffer,
        offset: (k * _stride + byBatch.length) * 20,
        size: 20,
      ),
    );
  }
  return byBatch[b];
}

/// Caster set [k]'s start cascades as R32_UINT texels from its place, made
/// once per stride.
BufferRef casterStartRef(int k) {
  if (_refsStride != _stride) {
    _argRefs.clear();
    _startRefs.clear();
    _refsStride = _stride;
  }
  return _startRefs[k] ??= BufferRef(
    casterStartBuffer,
    offset: k * _stride * 4,
    size: _stride * 4,
    format: 'R32_UINT',
  );
}

int _refsStride = -1;
final _argRefs = <int, List<BufferRef>>{};
final _startRefs = <int, BufferRef>{};
