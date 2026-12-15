import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import 'effect_passes.dart';
import 'mesh_draws.dart';

part 'mesh_skin_batch.dart';

/// One skinned mesh the frame's passes draw: the draw that first asked for
/// it, its output buffer, the mesh's place in it (bytes; 0 but in the
/// batch's shared buffer) and its vertex stride.
typedef _Skinned = ({
  MeshDraw draw,
  String buffer,
  int base,
  int stride,
  int normals,
});

/// The frames' skinned meshes, kept per builder memory: a slot per agent
/// and mesh holding its last entry (the same record again while it holds),
/// and this frame's entries in the order the passes first asked (perf:
/// the maps, records and list were new each frame).
final class _SkinnedMeshes {
  final slots = <String, Map<String, _SkinSlot>>{};
  final order = KeptList<_Skinned>();
  Object? _frame;
  int _epoch = 0;

  /// This for frame [f]: emptied when [f] is a new frame.
  _SkinnedMeshes begin(Object f) {
    if (!identical(_frame, f)) {
      _frame = f;
      _epoch++;
      order.clear();
    }
    return this;
  }
}

/// An agent's mesh's entry and the frame (epoch) it was made in, with the
/// skinning pool and the mesh's place in its output.
final class _SkinSlot {
  _Skinned? entry;
  int epoch = -1;
  Object? pool;
  int base = 0;
}

final _skinAt = Expando<int>('s2 skinning pass index');

final _skinnedOf = Expando<Map<Object, _SkinnedMeshes>>('s2 skinned meshes');

/// Marks where the frame's skinning runs, first in the frame as the exe's
/// CS_ApplySkinning (formats/s2/frame.md "The pass list"); the dispatch goes
/// in there once the passes have asked for their skinned meshes
/// ([finishSkinning]).
void markSkinning(BuildFrame f) => _skinAt[f] = f.context.passes.length;

/// The vertex inputs a skinned draw of [d] reads from its mesh's skinned
/// buffer, by the vertex shader's input registers: the skinning writes, as
/// CS_ApplySkinning does, per vertex the world position (three floats, read
/// as TEXCOORD7), then the normal and tangent (and a second normal) as
/// signed bytes, read as NORMAL and TANGENT; the other inputs (UVs,
/// colours) come from the mesh's own streams. Registers the mesh for this
/// frame's skinning. [ORACLE2 ep201 Treasure Room Intro, first choice]
Map<int, (BufferRef, int, String)> skinnedStreams(
  BuildFrame f,
  MeshDraw d,
  ShaderRecord vertex,
) {
  final s = _register(f, d);
  int? offset(Attribute a) => switch ((a.semantic, a.index)) {
    ('TEXCOORD', 7) => 0,
    ('NORMAL', 0) when s.normals > 0 => 12,
    ('TANGENT', 0) when s.normals > 1 => 16,
    ('NORMAL', 1) when s.normals > 2 => 20,
    _ => null,
  };
  return {
    for (final a in vertex.attributes)
      if (offset(a) case final o?)
        a.register: (
          BufferRef(s.buffer, offset: s.base + o),
          s.stride,
          o == 0 ? 'R32G32B32_FLOAT' : 'R8G8B8A8_SNORM',
        ),
  };
}

/// Registers [d]'s mesh for this frame's skinning, as [skinnedStreams]
/// does (a kept draw's, which reads its streams no more).
void registerSkinning(BuildFrame f, MeshDraw d) => _register(f, d);

/// The place (bytes) [d]'s mesh is skinned at in this frame's output,
/// registering it as [registerSkinning] does. A kept draw reads the place
/// it was made with, and the batch's places start over when an agent that
/// had one leaves the game ([forgetSkinPlaces]), so a kept draw holds only
/// while its mesh's place is the one it was made with.
int skinnedBase(BuildFrame f, MeshDraw d) => _register(f, d).base;

_Skinned _register(BuildFrame f, MeshDraw d) {
  // The draw's own entry once it asked in this frame (the draws are kept
  // from frame to frame); else by agent and mesh name (strings the frame
  // keeps, their hashes cached).
  if (identical(d.skinFrame, f)) return d.skinEntry! as _Skinned;
  // Kept per frame source (the 3D view's, each UI view's: a view builds a
  // frame of its own inside the 3D one's) and memory (a warm-up's own).
  final all =
      (f.skinnedMeshes ??=
              ((_skinnedOf[f.source] ??= {})[f.memory] ??= _SkinnedMeshes())
                  .begin(f))
          as _SkinnedMeshes;
  // The draw's slot found by agent and mesh name once for these meshes.
  final _SkinSlot slot;
  if (identical(d.skinSlotOf, all)) {
    slot = d.skinSlot! as _SkinSlot;
  } else {
    slot = (all.slots[d.agent.name] ??= {})[d.stem] ??= _SkinSlot();
    d
      ..skinSlotOf = all
      ..skinSlot = slot;
  }
  final _Skinned s;
  if (slot.epoch == all._epoch) {
    s = slot.entry!;
  } else {
    s = slot.entry = _newSkinned(f, all, d, slot);
    slot.epoch = all._epoch;
  }
  d
    ..skinFrame = f
    ..skinEntry = s;
  return s;
}

/// Returns [d]'s entry this frame, [slot]'s last entry again while it holds
/// the same values.
_Skinned _newSkinned(
  BuildFrame f,
  _SkinnedMeshes all,
  MeshDraw d,
  _SkinSlot slot,
) {
  final had = slot.entry;
  // Normal, tangent and the second normal follow the blend indices at
  // fixed source offsets 24, 28 and 32; each present adds 4 bytes out.
  var normals = 0;
  final attributes = d.mesh.attributes;
  for (var i = 0; i < attributes.length; i++) {
    final a = attributes[i];
    if (a.buffer == 0 && a.offset >= 24 && a.offset <= 32) normals++;
  }
  final stride = 12 + 4 * normals;
  const buffer = skinBatchOut;
  // The mesh's place in the output, found by name once per pool.
  final pool = _pool(f);
  final int base;
  if (identical(slot.pool, pool)) {
    base = slot.base;
  } else {
    base = _batchOut(f, d, stride);
    slot
      ..pool = pool
      ..base = base;
  }
  final s =
      had != null &&
          identical(had.draw, d) &&
          had.buffer == buffer &&
          had.base == base &&
          had.stride == stride &&
          had.normals == normals
      ? had
      : (draw: d, buffer: buffer, base: base, stride: stride, normals: normals);
  all.order.add(s);
  return s;
}

/// The frame's one skinning dispatch over every skinned mesh the frame's
/// passes drew, inserted where [markSkinning] marked
/// (mesh_skin_batch.dart).
void finishSkinning(BuildFrame f) {
  final at = _skinAt[f];
  final all = (f.skinnedMeshes as _SkinnedMeshes?)?.order;
  if (at == null || all == null || all.isEmpty) return;
  final batch = _finishBatched(f, all, skinBatchShader);
  if (batch != null) f.context.passes.insert(at, batch);
}
