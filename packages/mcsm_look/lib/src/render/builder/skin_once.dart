part of 'tt_frame_builder.dart';

// S1's skinned draws skinned once a frame (the one-builder spec's E): our
// program, `Frame/skin.comp`, writes each skinned primitive's world
// vertices into one buffer, and each draw that skinned in its vertex stage
// (a `*SkinnedVertex` program with its JointInfo block) is drawn as an
// unskinned one at an identity object, reading position, normal and
// tangent from that buffer. A build without our program set (a debug
// build) keeps the vertex stage's skinning.

/// The file S1's cook writes beside its pulled programs naming what they
/// take (`cooked/shaders/features.json`): `skinOnce`, its unskinned vertex
/// stages reading the skinning output ([TtFrameBuilder.skinOnce]).
const ttFeaturesFile = 'features.json';

/// Whether [slice]'s cooked programs take S1's skinned draws skinned once a
/// frame ([ttFeaturesFile]).
bool ttSkinOnce(String slice) {
  final f = File(sliceFile(slice, 'cooked/shaders/$ttFeaturesFile'));
  if (!f.existsSync()) return false;
  try {
    return (jsonDecode(f.readAsStringSync()) as Map)['skinOnce'] == true;
  } on FormatException {
    return false;
  }
}

/// Our skinning program in the app's program set.
const _skinProgram = 'Frame/skin.comp';

/// The skinned vertices: each (joints, primitive) at a place of its own.
const _skinOut = 'skin:once';

/// fscene_vertices.dart's floats a vertex, and the output's.
const _skinSourceFloats = 26, _skinOutFloats = 10;

/// The batch's places, tables and rewritten draws, kept by the builder.
final class _SkinOnce {
  /// Each primitive's vertices once, by its mesh name: (base, count), in
  /// floats and vertices; null for one whose vertices were not found.
  final sources = <String, (int, int)?>{};
  Float32List sourceFloats = Float32List(1 << 14);
  int sourceCount = 0;

  /// The sources as bound: a new object whenever they grew, so the plan
  /// codec sends them again.
  Uint8List sourceView = Uint8List(0);

  /// Each (JointInfo block, mesh)'s place in the output, in floats; kept,
  /// so its draws keep their streams.
  final places = <(Uint8List, String), int>{};
  int outFloats = 0;

  /// The skinned draw's unskinned form, made once per draw object.
  final unskinned = Expando<DrawPlan>('S1 draws skinned once');

  /// Each skinned FrameInfo block's unskinned twin.
  final twins = Expando<_FrameInfoTwin>('S1 skin once FrameInfo');
  int twinCount = 0;

  /// This frame's (JointInfo block, mesh) in first-use order.
  final frame = <(Uint8List, String)>[];
  final inFrame = <(Uint8List, String)>{};
  final jointsRole = FrameRole('S1 skin joints');
  final meshRole = FrameRole('S1 skin meshes');
  final groupRole = FrameRole('S1 skin groups');
  Float32List joints = Float32List(0);
  Uint32List meshes = Uint32List(0), groups = Uint32List(0);
  DispatchPlan? plan;
  int planGroups = -1;
  Uint8List? planSources;
}

/// A skinned FrameInfo's unskinned form (flutter_scene_unskinned_body.glsl's
/// block): the camera and its position, the depth bias, the layer offsets
/// as the skinned body applies them (`(x, y, 0, 0)` and `(z, 0, w, 0)`).
/// A role's twin is a role too, filled once a frame from its bytes.
final class _FrameInfoTwin {
  _FrameInfoTwin(this.role);
  final FrameRole? role;
  final floats = Float32List(28);
  late final Uint8List bytes = floats.buffer.asUint8List();
  FrameContext? filled;

  void fill(Uint8List skinned) {
    final s = skinned.buffer.asFloat32List(skinned.offsetInBytes, 44);
    floats
      ..setRange(0, 16, s, 16)
      ..[16] = s[32]
      ..[17] = s[33]
      ..[18] = s[34]
      ..[19] = s[37]
      ..[20] = s[40]
      ..[21] = s[41]
      ..[24] = s[42]
      ..[26] = s[43];
  }
}

/// S1Object at the identity: the model matrix's columns and white.
final _identityObject = TtFrameBuilder._objectBlock(Matrix4.identity());

extension _SkinOnceDraws on TtFrameBuilder {
  /// [d] skinned once a frame where it skins in its vertex stage, else [d].
  DrawPlan _skinnedOnce(DrawPlan d) {
    if (!ownPrograms || !skinOnce) return d;
    final joints = d.vertexResources.blocks['JointInfo'];
    final g = d.geometry;
    if (joints == null ||
        g is! DrawMeshGeometry ||
        !d.vertex.endsWith('SkinnedVertex.vert')) {
      return d;
    }
    final b = _skins;
    final frameInfo = _unskinnedInfo(d.vertexResources.blocks['FrameInfo']);
    if (frameInfo == null) return d;
    final source = b.sources.containsKey(g.mesh)
        ? b.sources[g.mesh]
        : b.sources[g.mesh] = _skinSource(g.mesh);
    if (source == null) return d;
    final key = (joints, g.mesh);
    final place = b.places[key] ??= _place(b, source.$2);
    if (b.inFrame.add(key)) b.frame.add(key);
    final had = b.unskinned[d];
    if (had != null) return had;
    final at = place * 4;
    // alloc-cold: once per skinned draw object
    return b.unskinned[d] = DrawPlan(
      label: d.label,
      vertex: d.vertex.replaceFirst(
        'SkinnedVertex.vert',
        'UnskinnedVertex.vert',
      ),
      pixel: d.pixel,
      geometry: DrawMeshGeometry(
        g.mesh,
        g.ibuffer,
        g.firstIndex,
        g.indexCount,
        instances: g.instances,
        // flutter_scene_unskinned_body.glsl's inputs: position 0, normal
        // 1, tangent 5.
        streams: {
          0: (BufferRef(_skinOut, offset: at), 40, 'R32G32B32_FLOAT'),
          1: (BufferRef(_skinOut, offset: at + 12), 40, 'R32G32B32_FLOAT'),
          5: (BufferRef(_skinOut, offset: at + 24), 40, 'R32G32B32A32_FLOAT'),
        },
      ),
      state: d.state,
      viewport: d.viewport,
      stencilRef: d.stencilRef,
      vertexResources: StageResources(
        blocks: {
          'S1Object': _identityObject,
          'MaterialParams': ?d.vertexResources.blocks['MaterialParams'],
          'FrameInfo': frameInfo,
        },
      ),
      pixelResources: d.pixelResources,
    );
  }

  /// [skinned]'s twin (_FrameInfoTwin), its bytes this frame's; null
  /// without a skinned FrameInfo.
  Uint8List? _unskinnedInfo(Uint8List? skinned) {
    if (skinned == null) return null;
    final bytes = _blockBytes(skinned);
    if (bytes.length < 176) return null;
    final b = _skins;
    final role = _frameBlocks.containsKey(skinned);
    // alloc-cold: a skinned FrameInfo's first draw
    final twin = b.twins[skinned] ??= _FrameInfoTwin(
      role ? FrameRole('S1 skin once FrameInfo ${b.twinCount++}') : null,
    );
    if (!identical(twin.filled, _context)) {
      twin
        ..fill(bytes)
        ..filled = _context;
      if (twin.role case final r?) _frameBlocks[r.block] = twin.bytes;
    }
    return twin.role?.block ?? twin.bytes;
  }

  /// A new place of [count] vertices in the output, in floats.
  static int _place(_SkinOnce b, int count) {
    final at = b.outFloats;
    b.outFloats += count * _skinOutFloats;
    return at;
  }

  // alloc-cold: a skinned primitive's first draw.
  /// [mesh]'s vertices (`rigs/<rig>#k`, the rig's k-th primitive in mesh
  /// then primitive order) added to the sources once: (base, count).
  (int, int)? _skinSource(String mesh) {
    final hash = mesh.lastIndexOf('#');
    if (hash < 0) return null;
    final k = int.tryParse(mesh.substring(hash + 1));
    final file = File(sliceFile(slice, '${mesh.substring(0, hash)}.glb'));
    if (k == null || !file.existsSync()) return null;
    final doc = GltfDocument.open(file.path);
    final primitives = [
      for (final m in ((doc.json['meshes'] as List?) ?? const []).cast<Map>())
        ...(m['primitives'] as List).cast<Map<String, Object?>>(),
    ];
    if (k >= primitives.length) return null;
    final v = fsceneVertices(doc, primitives[k]);
    if (!v.skinned) return null;
    final b = _skins;
    final floats = v.vertexCount * _skinSourceFloats;
    final base = b.sourceCount;
    if (base + floats > b.sourceFloats.length) {
      var size = b.sourceFloats.length;
      while (size < base + floats) {
        size *= 2;
      }
      b.sourceFloats = Float32List(size)..setRange(0, base, b.sourceFloats);
    }
    b.sourceFloats.setRange(base, base + floats, v.vertices);
    b.sourceCount += floats;
    b.sourceView = b.sourceFloats.buffer.asUint8List(0, b.sourceCount * 4);
    return (base, v.vertexCount);
  }

  /// The frame's dispatch, or null when no draw skinned once: each
  /// (joints, mesh) a whole number of 64-thread groups, its joints this
  /// frame's bytes of its JointInfo block.
  DispatchPlan? _skinDispatch() {
    final b = _skins;
    if (b.frame.isEmpty) return null;
    final n = b.frame.length;
    if (b.meshes.length < n * 8) b.meshes = Uint32List(n * 16);
    var texels = 0, groupCount = 0;
    for (final (joints, mesh) in b.frame) {
      texels += _blockBytes(joints).length ~/ 16;
      groupCount += (b.sources[mesh]!.$2 + 63) ~/ 64;
    }
    if (b.joints.length < texels * 4) b.joints = Float32List(texels * 8);
    if (b.groups.length < groupCount) b.groups = Uint32List(groupCount * 2);
    var texel = 0, group = 0;
    for (final (i, key) in b.frame.indexed) {
      final (joints, mesh) = key;
      final (base, count) = b.sources[mesh]!;
      final bytes = _blockBytes(joints);
      b.joints.setRange(
        texel * 4,
        texel * 4 + bytes.length ~/ 4,
        bytes.buffer.asFloat32List(bytes.offsetInBytes, bytes.length ~/ 4),
      );
      b.meshes
        ..[i * 8] = base
        ..[i * 8 + 1] = b.places[key]!
        ..[i * 8 + 2] = count
        ..[i * 8 + 3] = texel
        ..[i * 8 + 4] = group;
      for (var g = 0; g < (count + 63) ~/ 64; g++) {
        b.groups[group++] = i;
      }
      texel += bytes.length ~/ 16;
    }
    _context.buffer(_skinOut, b.outFloats * 4);
    final jointBytes = _context.role(
      b.jointsRole,
      b.joints.buffer.asUint8List(0, texel * 16),
    );
    final meshBytes = _context.role(
      b.meshRole,
      b.meshes.buffer.asUint8List(0, n * 32),
    );
    final groupBytes = _context.role(
      b.groupRole,
      b.groups.buffer.asUint8List(0, group * 4),
    );
    b
      ..frame.clear()
      ..inFrame.clear();
    final had = b.plan;
    if (had != null &&
        b.planGroups == group &&
        identical(b.planSources, b.sourceView)) {
      return had;
    }
    b
      ..planGroups = group
      ..planSources = b.sourceView;
    // alloc-cold: a batch whose shape changed
    return b.plan = DispatchPlan(
      'skin once',
      _skinProgram,
      [group, 1, 1],
      StageResources(
        textures: {
          'sSkinJoints': BufferTexture(jointBytes, 'R32G32B32A32_FLOAT'),
        },
        storage: {
          'RawSkinMeshes': InlineBuffer(meshBytes),
          'RawSkinGroups': InlineBuffer(groupBytes),
          'RawSkinSources': InlineBuffer(b.sourceView),
          'RawSkinOut': BufferRef(_skinOut),
        },
      ),
    );
  }
}
