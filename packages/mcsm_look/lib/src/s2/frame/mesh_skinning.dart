import 'dart:typed_data';

import '../constant_block.dart';
import '../frame_plan.dart';
import '../shader_index.dart';
import 'frame_builder.dart';
import 'mesh_draws.dart';

part 'mesh_skin_batch.dart';

/// One skinned mesh the frame's passes draw: the draw that first asked for
/// it, its output buffer, the mesh's place in it (bytes; 0 but in the
/// batch's shared buffer) and its vertex stride.
typedef _Skinned = ({
  S2MeshDraw draw,
  String buffer,
  int base,
  int stride,
  int normals,
});

/// The frame's skinned meshes by agent then mesh, in the order the passes
/// first asked for them, and that order.
final class _SkinnedMeshes {
  final byAgent = <String, Map<String, _Skinned>>{};
  final order = <_Skinned>[];

  /// Whether the frame skins in one dispatch (mesh_skin_batch.dart).
  bool? batched;
}

final _skinAt = Expando<int>('s2 skinning pass index');

/// Each mesh's first vertex buffer as CS_ApplySkinning reads it, one copy
/// kept for every frame: the runner uploads a buffer once per object.
final _sourceVertices = Expando<Uint8List>('s2 skinning source vertices');

/// Each mesh's BufferMesh for CS_ApplySkinning, kept for every frame.
final _meshBlocks = Expando<Uint8List>('s2 skinning mesh blocks');

/// Marks where CS_ApplySkinning runs, first in the frame
/// (formats/s2/frame.md "The pass list"); the dispatches go in there once
/// the passes have asked for their skinned meshes ([s2FinishSkinning]).
void s2MarkSkinning(S2Frame f) => _skinAt[f] = f.context.passes.length;

/// The vertex inputs a skinned draw of [d] reads from its mesh's skinned
/// buffer, by the vertex shader's input registers: CS_ApplySkinning writes
/// per vertex the world position (three floats, read as TEXCOORD7), then the
/// normal and tangent (and a second normal) as signed bytes, read as NORMAL
/// and TANGENT; the other inputs (UVs, colours) come from the mesh's own
/// streams. Registers the mesh for this frame's skinning. [ORACLE2 ep201
/// Treasure Room Intro, first choice]
Map<int, (S2BufferRef, int, String)> s2SkinnedStreams(
  S2Frame f,
  S2MeshDraw d,
  S2Shader vertex,
) {
  final s = _register(f, d);
  int? offset(S2Attribute a) => switch ((a.semantic, a.index)) {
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
          S2BufferRef(s.buffer, offset: s.base + o),
          s.stride,
          o == 0 ? 'R32G32B32_FLOAT' : 'R8G8B8A8_SNORM',
        ),
  };
}

/// A skinned mesh's output buffer and dispatch names, the same strings
/// every frame: the plan codec looks each up by its hash, which a string
/// keeps once computed.
(String, String) _names(S2MeshDraw d) =>
    (_skinNames[d.agent.name] ??= {})[d.stem] ??= (
      'skin:${d.agent.name}/${d.stem}',
      'skin ${d.agent.name}/${d.stem}',
    );

final _skinNames = <String, Map<String, (String, String)>>{};

/// Registers [d]'s mesh for this frame's skinning, as [s2SkinnedStreams]
/// does (a kept draw's, which reads its streams no more).
void s2RegisterSkinning(S2Frame f, S2MeshDraw d) => _register(f, d);

_Skinned _register(S2Frame f, S2MeshDraw d) {
  // The draw's own entry once it asked in this frame (the draws are kept
  // from frame to frame); else by agent and mesh name (strings the frame
  // keeps, their hashes cached).
  if (identical(d.skinFrame, f)) return d.skinEntry! as _Skinned;
  final all = (f.skinnedMeshes ??= _SkinnedMeshes()) as _SkinnedMeshes;
  final meshes = all.byAgent[d.agent.name] ??= {};
  final s = meshes[d.stem] ??= _newSkinned(f, all, d);
  d
    ..skinFrame = f
    ..skinEntry = s;
  return s;
}

_Skinned _newSkinned(S2Frame f, _SkinnedMeshes all, S2MeshDraw d) {
  final (bufferName, _) = _names(d);
  // Normal, tangent and the second normal follow the blend indices at
  // fixed source offsets 24, 28 and 32; each present adds 4 bytes out.
  var normals = 0;
  for (final a in d.mesh.attributes) {
    if (a.buffer == 0 && a.offset >= 24 && a.offset <= 32) normals++;
  }
  final stride = 12 + 4 * normals;
  final batched = all.batched ??= _batched(f);
  final s = (
    draw: d,
    buffer: batched
        ? s2SkinBatchOut
        : f.context.buffer(bufferName, d.mesh.vertexCount * stride),
    base: batched ? _batchOut(f, d, stride) : 0,
    stride: stride,
    normals: normals,
  );
  all.order.add(s);
  return s;
}

/// CS_ApplySkinning for each skinned mesh the frame's passes drew, agents
/// and their meshes last first, inserted where [s2MarkSkinning] marked:
/// 64 vertices a group; BufferMesh with the vertex count and capacity, the
/// normal count and the source and destination strides; the agent's
/// BufferObject; the bone palette's matrices; the mesh's first vertex
/// buffer in and the skinned buffer out. [ORACLE2 ep201 Treasure Room
/// Intro]
void s2FinishSkinning(S2Frame f) {
  final at = _skinAt[f];
  final all = (f.skinnedMeshes as _SkinnedMeshes?)?.order;
  if (at == null || all == null || all.isEmpty) return;
  if ((f.skinnedMeshes as _SkinnedMeshes).batched ?? false) {
    final batch = _finishBatched(f, all, s2SkinBatchShader);
    if (batch != null) f.context.passes.insert(at, batch);
    return;
  }
  final program = f.context.programOrNull('CS_ApplySkinning');
  if (program == null) return;
  final shader = f.index.shaders[program.passes[0].compute!];
  final members = <String, S2Member>{
    for (final b in shader?.blocks ?? const <S2Block>[])
      if (b.name == 'BufferMesh') ...f.index.members[b.parameter]!,
  };
  // The exe skins agents last first, each agent's meshes last first (the
  // first-choice frame's 24 dispatches). [ORACLE2 ep201 Treasure Room
  // Intro, first choice]
  final agentAt = <String, int>{};
  for (final (i, a) in f.source.agents.indexed) {
    agentAt[a.name] = i;
  }
  final dispatches = <S2PassPlan>[];
  final shaderId = program.passes[0].compute!;
  final kept =
      (f.memory.passMemo['skinning'] ??= <String, _KeptSkin>{})
          as Map<String, _KeptSkin>;
  for (final s in _lastFirst(all, agentAt)) {
    final d = s.draw;
    final palette = d.agent.bones?.call(d.mesh.bones);
    if (palette == null) {
      f.context.warnings.add('${d.agent.name}/${d.stem}: no skeleton pose');
      continue;
    }
    // A mesh posed as last frame, bit for bit, with the same BufferObject
    // skins the same: its dispatch is kept (the plan codec and the runner
    // take it as before). One posed anew binds its palette and BufferObject
    // by role (S2FrameRole) from then on, so its dispatch stays the same
    // object while its bytes change each frame; a role, once taken, stays.
    final object = s2DrawObjectBlock(f, d);
    final name = _names(d).$2;
    final had = kept[name];
    final same =
        had != null &&
        identical(had.plan.shader, shaderId) &&
        identical(had.buffer, s.buffer);
    final still = same && _sameBits(had.palette, palette);
    // The palette's bytes: last frame's object while they hold bit for bit.
    final bytes = still ? had.bytes : palette.buffer.asUint8List();
    if (same && had.roles) {
      f.context
        ..role(_paletteRole(name), bytes)
        ..role(_objectRole(d), object);
      had
        ..palette = palette
        ..bytes = bytes;
      dispatches.add(had.plan);
      continue;
    }
    if (still && identical(had.object, object)) {
      dispatches.add(had.plan);
      continue;
    }
    final roles = same;
    final (srcStride, src) = d.mesh.vertexBuffer(0);
    final n = d.mesh.vertexCount;
    // The mesh's alone (its counts and strides): one block for every frame.
    final mesh = _meshBlocks[d.mesh] ??=
        (S2ConstantBlock(members)
              ..setUint('sMeshVertexCount', [n])
              ..setUint('sMeshDstVertexCapacity', [n])
              ..setUint('sMeshNormalCount', [s.normals])
              ..setUint('sMeshSrcVertexStride', [srcStride])
              ..setUint('sMeshDstVertexStride', [s.stride]))
            .bytes;
    final plan = S2DispatchPlan(
      name,
      shaderId,
      [(n + 63) >> 6, 1, 1],
      S2Resources(
        blocks: {
          'BufferMesh': mesh,
          'BufferObject': roles
              ? f.context.role(_objectRole(d), object)
              : object,
        },
        textures: {
          'sSkinningBuffer': S2BufferTexture(
            roles ? f.context.role(_paletteRole(name), bytes) : bytes,
            'R32G32B32A32_FLOAT',
          ),
        },
        storage: {
          'RawT1': S2InlineBuffer(
            _sourceVertices[d.mesh] ??= Uint8List.fromList(src),
          ),
          'RawU0': S2BufferRef(s.buffer),
        },
      ),
    );
    dispatches.add(plan);
    kept[name] = _KeptSkin(object, s.buffer, palette, bytes, plan, roles);
  }
  f.context.passes.insertAll(at, dispatches);
}

/// [all] ranked agents last first, each agent's meshes last first (by
/// rank: the agent's place in the frame, then the mesh's in its list),
/// through buckets per agent: a crowd's thousands of skinned meshes made
/// a sort over every one of them most of the group. Ranks that repeat (an
/// agent the frame does not list) take the sort over ranks as before, whose
/// order among equal ranks is its own.
List<_Skinned> _lastFirst(List<_Skinned> all, Map<String, int> agentAt) {
  int rankOf(_Skinned s) =>
      (agentAt[s.draw.agent.name] ?? 0) * 4096 +
      s.draw.agent.meshes.indexOf(s.draw.stem);
  final ranks = [for (final s in all) rankOf(s)];
  final buckets = <int, List<int>>{};
  for (var i = 0; i < all.length; i++) {
    (buckets[ranks[i] ~/ 4096] ??= []).add(i);
  }
  final agents = buckets.keys.toList()..sort((a, b) => b.compareTo(a));
  final out = <_Skinned>[];
  for (final a in agents) {
    final at = buckets[a]!;
    // Few meshes an agent: by insertion, highest rank first.
    for (var i = 1; i < at.length; i++) {
      final x = at[i];
      var j = i - 1;
      while (j >= 0 && ranks[at[j]] < ranks[x]) {
        at[j + 1] = at[j];
        j--;
      }
      if (j >= 0 && ranks[at[j]] == ranks[x]) return _sorted(all, ranks);
      at[j + 1] = x;
    }
    for (final i in at) {
      out.add(all[i]);
    }
  }
  return out;
}

List<_Skinned> _sorted(List<_Skinned> all, List<int> ranks) => [
  for (final (_, s) in [
    for (var i = 0; i < all.length; i++) (ranks[i], all[i]),
  ]..sort((x, y) => y.$1.compareTo(x.$1)))
    s,
];

/// A skinned mesh's dispatch with what it was made from: its BufferObject,
/// output buffer, palette (and the palette's bytes as the plan binds them)
/// and whether it binds the palette and BufferObject by role.
final class _KeptSkin {
  _KeptSkin(
    this.object,
    this.buffer,
    this.palette,
    this.bytes,
    this.plan,
    this.roles,
  );
  final Uint8List object;
  final String buffer;
  Float32List palette;
  Uint8List bytes;
  final S2DispatchPlan plan;
  final bool roles;
}

/// The role a skinning dispatch [name] binds its palette by.
S2FrameRole _paletteRole(String name) =>
    _paletteRoles[name] ??= S2FrameRole('palette $name');
final _paletteRoles = <String, S2FrameRole>{};

/// The role of [d]'s agent's BufferObject, as its moving draws bind it.
S2FrameRole _objectRole(S2MeshDraw d) =>
    _objectRoles[d.agent.name] ??= S2FrameRole('BufferObject ${d.agent.name}');
final _objectRoles = <String, S2FrameRole>{};

/// Whether [a] holds [b]'s floats bit for bit.
bool _sameBits(Float32List a, Float32List b) {
  if (a.length != b.length) return false;
  final ia = Int32List.view(a.buffer, a.offsetInBytes, a.length);
  final ib = Int32List.view(b.buffer, b.offsetInBytes, b.length);
  for (var i = 0; i < ia.length; i++) {
    if (ia[i] != ib[i]) return false;
  }
  return true;
}
