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

  /// Each (JointInfo block, mesh)'s place in the output; kept, so its
  /// draws keep their streams.
  final places = <(Uint8List, String), _SkinPlace>{};
  int outFloats = 0;

  /// The skinned draw's unskinned form and place, made once per draw
  /// object.
  final unskinned = Expando<_SkinDraw>('S1 draws skinned once');

  /// Each skinned FrameInfo block's unskinned twin.
  final twins = Expando<_FrameInfoTwin>('S1 skin once FrameInfo');
  int twinCount = 0;

  /// This frame's places in first-use order.
  final frame = <_SkinPlace>[];
  final jointsRole = FrameRole('S1 skin joints');
  final meshRole = FrameRole('S1 skin meshes');
  final groupRole = FrameRole('S1 skin groups');
  final joints = _SkinRing(), meshes = _SkinRing(), groups = _SkinRing();
  DispatchPlan? plan;
  int planGroups = -1;
  Uint8List? planSources;
}

/// A (JointInfo block, mesh)'s place in the output, its source and whether
/// this frame's dispatch has it.
final class _SkinPlace {
  _SkinPlace(this.joints, this.at, this.source);
  final Uint8List joints;

  /// In floats.
  final int at;

  /// (base, count): the source's floats and vertices.
  final (int, int) source;
  bool inFrame = false;
}

/// A table of the dispatch, written each frame into the next of three
/// buffers: a plan holds one until the third plan after it, as the runner
/// keeps three frames in flight (FrameSlots' role rings).
final class _SkinRing {
  final _bytes = List<Uint8List>.filled(3, Uint8List(0));
  final _words = List<Uint32List>.filled(3, Uint32List(0));
  final _views = List<Uint8List>.filled(3, Uint8List(0));
  int _turn = 0;

  /// Turns to the next buffer, grown to at least [bytes].
  void next(int bytes) {
    _turn = (_turn + 1) % 3;
    if (_bytes[_turn].length < bytes) _grow(bytes);
  }

  Uint8List get bytes => _bytes[_turn];
  Uint32List get words => _words[_turn];

  /// The buffer's first [bytes], a view kept while the length holds.
  Uint8List view(int bytes) {
    final v = _views[_turn];
    return v.length == bytes ? v : _view(bytes);
  }

  // alloc-cold: a buffer of the ring outgrown
  void _grow(int bytes) {
    final b = _bytes[_turn] = Uint8List(bytes * 2);
    _words[_turn] = b.buffer.asUint32List();
    _views[_turn] = Uint8List(0);
  }

  // alloc-cold: a table's length changed
  Uint8List _view(int bytes) =>
      _views[_turn] = _bytes[_turn].buffer.asUint8List(0, bytes);
}

/// A skinned draw's unskinned form and its place.
final class _SkinDraw {
  _SkinDraw(this.plan, this.place);
  final DrawPlan plan;
  final _SkinPlace place;
}

/// A skinned FrameInfo's unskinned form (flutter_scene_unskinned_body.glsl's
/// block): the camera and its position, the depth bias, the layer offsets
/// as the skinned body applies them (`(x, y, 0, 0)` and `(z, 0, w, 0)`).
/// A role's twin is a role too, filled once a frame from its bytes into
/// the next of three blocks (as _SkinRing).
final class _FrameInfoTwin {
  _FrameInfoTwin(this.role);
  final FrameRole? role;
  final _ring = List<Uint8List>.generate(3, (_) => Uint8List(112));
  int _turn = 0;
  Uint8List get bytes => _ring[_turn];
  FrameContext? filled;

  /// Bytes copied, not floats read, so no view is made a frame: the
  /// skinned block's floats 16–31, 32–34, 37, 40–41, 42 and 43 at floats
  /// 0–15, 16–18, 19, 20–21, 24 and 26. A twin of a block that is no role
  /// keeps one block: its draws bind it.
  void fill(Uint8List skinned) {
    if (role != null) _turn = (_turn + 1) % 3;
    bytes
      ..setRange(0, 76, skinned, 64)
      ..setRange(76, 80, skinned, 148)
      ..setRange(80, 88, skinned, 160)
      ..setRange(96, 100, skinned, 168)
      ..setRange(104, 108, skinned, 172);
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
    final skinned = d.vertexResources.blocks['FrameInfo'];
    if (skinned == null || _blockBytes(skinned).length < 176) return d;
    final b = _skins;
    final frameInfo = _unskinnedInfo(skinned);
    final draw = b.unskinned[d] ?? _skinDraw(d, joints, g, frameInfo);
    if (draw == null) return d;
    final place = draw.place;
    if (!place.inFrame) {
      place.inFrame = true;
      b.frame.add(place);
    }
    return draw.plan;
  }

  // alloc-cold: once per skinned draw object
  /// [d]'s unskinned form at its (joints, mesh)'s place, kept; null when
  /// its primitive's vertices were not found.
  _SkinDraw? _skinDraw(
    DrawPlan d,
    Uint8List joints,
    DrawMeshGeometry g,
    Uint8List frameInfo,
  ) {
    final b = _skins;
    final source = b.sources.containsKey(g.mesh)
        ? b.sources[g.mesh]
        : b.sources[g.mesh] = _skinSource(g.mesh);
    if (source == null) return null;
    final place = b.places[(joints, g.mesh)] ??= _SkinPlace(
      joints,
      _place(b, source.$2),
      source,
    );
    final at = place.at * 4;
    final plan = DrawPlan(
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
    return b.unskinned[d] = _SkinDraw(plan, place);
  }

  /// [skinned]'s twin (_FrameInfoTwin), its bytes this frame's.
  Uint8List _unskinnedInfo(Uint8List skinned) {
    final twin = _skins.twins[skinned] ?? _twin(skinned);
    if (!identical(twin.filled, _context)) {
      twin
        ..fill(_blockBytes(skinned))
        ..filled = _context;
      if (twin.role case final r?) _frameBlocks[r.block] = twin.bytes;
    }
    return twin.role?.block ?? twin.bytes;
  }

  // alloc-cold: a skinned FrameInfo's first draw
  /// [skinned]'s twin, a role when it is one.
  _FrameInfoTwin _twin(Uint8List skinned) {
    final b = _skins;
    return b.twins[skinned] = _FrameInfoTwin(
      _frameBlocks.containsKey(skinned)
          ? FrameRole('S1 skin once FrameInfo ${b.twinCount++}')
          : null,
    );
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
    final n = b.frame.length;
    if (n == 0) return null;
    var texels = 0, groupCount = 0;
    for (var i = 0; i < n; i++) {
      final p = b.frame[i];
      texels += _blockBytes(p.joints).length ~/ 16;
      groupCount += (p.source.$2 + 63) ~/ 64;
    }
    b.joints.next(texels * 16);
    b.meshes.next(n * 32);
    b.groups.next(groupCount * 4);
    final jointTable = b.joints.bytes;
    final meshTable = b.meshes.words, groupTable = b.groups.words;
    var texel = 0, group = 0;
    for (var i = 0; i < n; i++) {
      final p = b.frame[i]..inFrame = false;
      final (base, count) = p.source;
      final bytes = _blockBytes(p.joints);
      jointTable.setRange(texel * 16, texel * 16 + bytes.length, bytes);
      meshTable
        ..[i * 8] = base
        ..[i * 8 + 1] = p.at
        ..[i * 8 + 2] = count
        ..[i * 8 + 3] = texel
        ..[i * 8 + 4] = group;
      for (var g = 0; g < (count + 63) ~/ 64; g++) {
        groupTable[group++] = i;
      }
      texel += bytes.length ~/ 16;
    }
    b.frame.clear();
    _context.buffer(_skinOut, b.outFloats * 4);
    final jointBytes = _context.role(b.jointsRole, b.joints.view(texel * 16));
    final meshBytes = _context.role(b.meshRole, b.meshes.view(n * 32));
    final groupBytes = _context.role(b.groupRole, b.groups.view(group * 4));
    final had = b.plan;
    if (had != null &&
        b.planGroups == group &&
        identical(b.planSources, b.sourceView)) {
      return had;
    }
    return _skinPlan(b, group, jointBytes, meshBytes, groupBytes);
  }

  // alloc-cold: a batch whose shape changed
  /// The dispatch of [group] groups over these tables, kept.
  DispatchPlan _skinPlan(
    _SkinOnce b,
    int group,
    Uint8List jointBytes,
    Uint8List meshBytes,
    Uint8List groupBytes,
  ) {
    b
      ..planGroups = group
      ..planSources = b.sourceView;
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
