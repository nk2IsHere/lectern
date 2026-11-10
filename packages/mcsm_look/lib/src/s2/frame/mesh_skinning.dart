import 'dart:typed_data';

import '../constant_block.dart';
import '../frame_plan.dart';
import '../shader_index.dart';
import 'frame_builder.dart';
import 'mesh_draws.dart';

/// One skinned mesh the frame's passes draw: the draw that first asked for
/// it, its output buffer and that buffer's vertex stride.
typedef _Skinned = ({S2MeshDraw draw, String buffer, int stride, int normals});

final _skinned = Expando<Map<String, _Skinned>>('s2 skinned meshes');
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
          S2BufferRef(s.buffer, offset: o),
          s.stride,
          o == 0 ? 'R32G32B32_FLOAT' : 'R8G8B8A8_SNORM',
        ),
  };
}

/// Registers [d]'s mesh for this frame's skinning, as [s2SkinnedStreams]
/// does (a kept draw's, which reads its streams no more).
void s2RegisterSkinning(S2Frame f, S2MeshDraw d) => _register(f, d);

_Skinned _register(S2Frame f, S2MeshDraw d) {
  final key = '${d.agent.name}/${d.stem}';
  return (_skinned[f] ??= {})[key] ??= () {
    // Normal, tangent and the second normal follow the blend indices at
    // fixed source offsets 24, 28 and 32; each present adds 4 bytes out.
    var normals = 0;
    for (final a in d.mesh.attributes) {
      if (a.buffer == 0 && a.offset >= 24 && a.offset <= 32) normals++;
    }
    final stride = 12 + 4 * normals;
    final buffer = f.context.buffer('skin:$key', d.mesh.vertexCount * stride);
    return (draw: d, buffer: buffer, stride: stride, normals: normals);
  }();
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
  final all = _skinned[f];
  if (at == null || all == null || all.isEmpty) return;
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
  // Each mesh's rank once, then sorted as by the ranks themselves.
  final ranked = [
    for (final s in all.values)
      (
        (agentAt[s.draw.agent.name] ?? 0) * 4096 +
            s.draw.agent.meshes.indexOf(s.draw.stem),
        s,
      ),
  ]..sort((x, y) => y.$1.compareTo(x.$1));
  final dispatches = <S2PassPlan>[];
  for (final (_, s) in ranked) {
    final d = s.draw;
    final palette = d.agent.bones?.call(d.mesh.bones);
    if (palette == null) {
      f.context.warnings.add('${d.agent.name}/${d.stem}: no skeleton pose');
      continue;
    }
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
    dispatches.add(
      S2DispatchPlan(
        'skin ${d.agent.name}/${d.stem}',
        program.passes[0].compute!,
        [(n + 63) >> 6, 1, 1],
        S2Resources(
          blocks: {'BufferMesh': mesh, 'BufferObject': s2DrawObjectBlock(f, d)},
          textures: {
            'sSkinningBuffer': S2BufferTexture(
              palette.buffer.asUint8List(),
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
      ),
    );
  }
  f.context.passes.insertAll(at, dispatches);
}
