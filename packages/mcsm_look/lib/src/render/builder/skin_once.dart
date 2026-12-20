part of 'look_passes.dart';

// S1's skinned draws skinned once a frame (the one-builder spec's E): our
// program, `Frame/skin.comp`, writes each skinned primitive's world
// vertices into one buffer, and each draw that skinned in its vertex stage
// (a skinned form of the vertex stage with its JointInfo block) is drawn as
// an unskinned one at an identity object, reading position, normal and
// tangent from that buffer.

/// Our skinning program in the app's program set.
const _skinProgram = 'Frame/skin.comp';

/// The skinned vertices: each (joints, primitive) at a place of its own.
const _skinOut = 'skin:once';

/// fscene_vertices.dart's floats a vertex, and the output's.
const _skinSourceFloats = 26, _skinOutFloats = 10;

/// The batch's places, tables and rewritten draws, kept by the builder.
final class _SkinOnce {
  /// Each primitive's vertices once, by its mesh name: (base, count, span),
  /// in floats, vertices and joints; null for one whose vertices were not
  /// found.
  final sources = <String, (int, int, int)?>{};

  /// Their vertices, each primitive's once (skin_batch.dart).
  final vertices = SkinSources();

  /// The rig file of the last source read and its primitives, for its
  /// other primitives in the same frame. The frame's dispatch drops them.
  String? glbName;
  GltfDocument? glbDoc;
  List<Map<String, Object?>> glbPrimitives = const [];

  /// The rig files read ahead of their first draws ([LookPasses.readRigs])
  /// with their primitives, by name, until the next read ahead.
  // alloc: once per builder
  final ahead = <String, (GltfDocument, List<Map<String, Object?>>)>{};

  /// Each (JointInfo block, mesh)'s place in the output; kept, so its
  /// draws keep their streams.
  final places = <(Uint8List, String), _SkinPlace>{};
  int outFloats = 0;

  /// Each skinned FrameInfo block's unskinned twin.
  final twins = Expando<_FrameInfoTwin>('S1 skin once FrameInfo');
  int twinCount = 0;

  /// This frame's places in first-use order.
  final frame = KeptList<_SkinPlace>();
  final jointsRole = FrameRole('S1 skin joints');
  final meshRole = FrameRole('S1 skin meshes');
  final groupRole = FrameRole('S1 skin groups');
  final joints = _SkinRing(), meshes = _SkinRing();

  /// The group tables, a frame's into the next of three (as _SkinRing).
  final groups = [SkinGroups(), SkinGroups(), SkinGroups()];
  int groupTurn = 0;
  final dispatch = SkinDispatch();

  /// The sources' view in the last dispatch. A view's bytes do not change
  /// once made, as the sources only grow into a new view.
  Uint8List? lastSources;

  /// The last dispatch's places, each one's joint bytes and its joint and
  /// mesh tables.
  final lastPlaces = KeptList<_SkinPlace>();
  final lastBytes = KeptList<Uint8List>();
  Uint8List? lastJoints, lastMeshes;

  /// Each place's joint texels in this frame's and the last dispatch's
  /// tables.
  var spans = Int32List(0), lastSpans = Int32List(0);

  /// The joint ranges of this frame's table. The places of one JointInfo
  /// block share a range, the JointInfo blocks in the order of their first
  /// places. Each range has the texels of the longest span of its places.
  // alloc: once per builder
  final rangeOf = KeptMap<Uint8List, int>.identity();
  // alloc: once per builder
  final rangeJoints = KeptList<Uint8List>();
  var placeRanges = Int32List(0),
      rangeSpans = Int32List(0),
      rangeTexels = Int32List(0);

  /// The count of changes of the tables' layout, the layout that each buffer
  /// of [joints] was last written in and what its ranges hold.
  int layout = 0;
  final heldLayout = Int32List(3)..fillRange(0, 3, -1);
  final held = [_HeldJoints(), _HeldJoints(), _HeldJoints()];

  /// The joint states with a range in the held layout, the last dispatch's,
  /// and its texels. The JointInfo bytes of such a state are written in place
  /// into its range of the buffer that the next dispatch turns to.
  final heldStates = KeptList<_JointState>();
  int heldTexels = 0;

  /// Notes that buffer [turn] of [joints] holds [st]'s bytes in its range,
  /// when the buffer's ranges are those of the held layout.
  void heldIn(int turn, _JointState st) {
    final h = held[turn];
    if (heldLayout[turn] == layout &&
        identical(h.table, joints.bytesAt(turn)) &&
        st.range < h.length) {
      h.keep(st.range, st);
    }
  }
}

/// The joint state and its count of writes whose bytes each joint range of
/// one buffer of the joint table holds. A range without a joint state holds
/// nothing kept.
final class _HeldJoints {
  // alloc: once per buffer, grown with the places
  var _states = List<_JointState?>.filled(0, null);
  var _versions = Int32List(0);
  int length = 0;

  /// The buffer that the ranges are in.
  Uint8List? table;

  // alloc-cold: a layout of the tables made again
  /// Starts over for [n] ranges of [table], none held.
  void reset(int n, Uint8List table) {
    this.table = table;
    if (_states.length < n) {
      _states = List<_JointState?>.filled(n * 2, null);
      _versions = Int32List(n * 2);
    } else {
      _states.fillRange(0, _states.length, null);
    }
    length = n;
  }

  /// Returns true when range [i] holds the bytes that [st] wrote last.
  bool holds(int i, _JointState? st) =>
      st != null && identical(_states[i], st) && _versions[i] == st.version;

  /// Notes that range [i] holds the bytes of [st] as written last.
  void keep(int i, _JointState? st) {
    _states[i] = st;
    _versions[i] = st?.version ?? 0;
  }
}

/// At least [n] zeros, for the padding of the joint table.
Uint8List _zeros(int n) {
  // alloc: a padding longer than any before
  if (_zeroBytes.length < n) _zeroBytes = Uint8List(n * 2);
  return _zeroBytes;
}

var _zeroBytes = Uint8List(0);

/// A (JointInfo block, mesh)'s place in the output, its source and whether
/// this frame's dispatch has it.
final class _SkinPlace {
  _SkinPlace(this.joints, this.at, this.source);
  final Uint8List joints;

  /// In floats.
  final int at;

  /// (base, count, span): the source's floats, vertices and the joints its
  /// vertices index.
  final (int, int, int) source;
  bool inFrame = false;
}

/// A table of the dispatch, written each frame into the next of three
/// buffers: a plan holds one until the third plan after it, as the runner
/// keeps three frames in flight (FrameSlots' role rings).
final class _SkinRing {
  final _bytes = List<Uint8List>.filled(3, Uint8List(0));
  final _floats = List<Float32List>.filled(3, Float32List(0));
  final _words = List<Uint32List>.filled(3, Uint32List(0));
  final _views = List<Uint8List>.filled(3, Uint8List(0));
  int _turn = 0;

  /// Turns to the next buffer, grown to at least [bytes].
  void next(int bytes) {
    _turn = (_turn + 1) % 3;
    if (_bytes[_turn].length < bytes) _grow(bytes);
  }

  /// The buffer that [next] turns to.
  int get aheadTurn => (_turn + 1) % 3;

  /// The buffer that [next] turns to, grown to at least [bytes].
  Uint8List ahead(int bytes) {
    final t = (_turn + 1) % 3;
    return _bytes[t].length < bytes ? _growAt(t, bytes) : _bytes[t];
  }

  Uint8List bytesAt(int turn) => _bytes[turn];

  /// The floats of buffer [turn], a list of their own over the same memory.
  Float32List floatsAt(int turn) => _floats[turn];

  Uint8List get bytes => _bytes[_turn];
  Uint32List get words => _words[_turn];

  /// The buffer's first [bytes], a view kept while the length holds.
  Uint8List view(int bytes) {
    final v = _views[_turn];
    return v.length == bytes ? v : _view(bytes);
  }

  void _grow(int bytes) => _growAt(_turn, bytes);

  // alloc-cold: a buffer of the ring outgrown
  Uint8List _growAt(int turn, int bytes) {
    final f = _floats[turn] = Float32List(bytes ~/ 2);
    final b = _bytes[turn] = f.buffer.asUint8List();
    _words[turn] = b.buffer.asUint32List();
    _views[turn] = Uint8List(0);
    return b;
  }

  // alloc-cold: a table's length changed
  Uint8List _view(int bytes) =>
      _views[_turn] = _bytes[_turn].buffer.asUint8List(0, bytes);
}

/// A skinned draw's unskinned form and its place, with the form's row id
/// once a row pass drew it.
final class _SkinDraw {
  _SkinDraw(this.plan, this.place);
  final DrawPlan plan;
  final _SkinPlace place;
  int rowId = -1;
}

/// A draw object's blocks that skin once reads, found once and kept in the
/// draw's builder slot. They are its JointInfo [joints] (null for a draw
/// that binds none) and, for a draw that skins once while [skinOnce] holds,
/// its skinned FrameInfo [skinned] and mesh geometry. Also its unskinned
/// form once made, and the draw's row id once a row pass drew it as it is.
final class _DrawOnce {
  _DrawOnce(
    this.owner,
    this.skinOnce,
    this.joints,
    this.skinned,
    this.geometry,
  );

  /// The skin once state of the builder that made it.
  final _SkinOnce owner;
  final bool skinOnce;
  final Uint8List? joints, skinned;
  final DrawMeshGeometry? geometry;
  _SkinDraw? draw;
  int rowId = -1;

  /// Set once another record took this one's place for its draw.
  bool replaced = false;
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
final _identityObject = LookPasses._objectBlock(Matrix4.identity());

extension _SkinOnceDraws on LookPasses {
  /// [d]'s blocks for skin once ([_DrawOnce]), found once per draw object
  /// and setting of [skinOnce].
  _DrawOnce _onceOf(DrawPlan d) {
    final o = d.builderState;
    return o is _DrawOnce &&
            identical(o.owner, _skins) &&
            o.skinOnce == skinOnce
        ? o
        : _newDrawOnce(d);
  }

  /// [_onceOf] of [d] with [kept], the record it gave for [d] before, while
  /// that record is still [d]'s.
  _DrawOnce _onceKept(DrawPlan d, _DrawOnce? kept) =>
      kept != null && !kept.replaced && kept.skinOnce == skinOnce
      ? kept
      : _onceOf(d);

  // alloc-cold: a draw object's first pass
  _DrawOnce _newDrawOnce(DrawPlan d) {
    final joints = d.vertexResources.blocks['JointInfo'];
    final g = d.geometry;
    final once =
        joints != null &&
        skinOnce &&
        g is DrawMeshGeometry &&
        LookPrograms.skinned(d.vertex);
    final made = _DrawOnce(
      _skins,
      skinOnce,
      joints,
      once ? d.vertexResources.blocks['FrameInfo'] : null,
      once ? g : null,
    );
    final had = d.builderState;
    if (had is _DrawOnce && identical(had.owner, _skins)) {
      made
        ..draw = had.draw
        ..rowId = had.rowId;
      had.replaced = true;
    }
    d.builderState = made;
    return made;
  }

  /// The row id of [r], [d] skinned once or [d] itself with [d]'s blocks
  /// [o], given in the order of the rows' first draws.
  int _rowIdOf(DrawPlan r, _DrawOnce o) {
    final draw = o.draw;
    if (draw != null && identical(draw.plan, r)) {
      return draw.rowId < 0 ? draw.rowId = _nextRowId++ : draw.rowId;
    }
    return o.rowId < 0 ? o.rowId = _nextRowId++ : o.rowId;
  }

  /// [d] skinned once a frame where it skins in its vertex stage, else [d].
  /// [o] holds [d]'s blocks.
  DrawPlan _skinnedOnce(DrawPlan d, _DrawOnce o) {
    final joints = o.joints;
    if (joints == null) return d;
    final skinned = o.skinned;
    if (skinned == null || _blockBytes(skinned).length < 176) {
      return _bindsJoints(d, joints);
    }
    final b = _skins;
    final frameInfo = _unskinnedInfo(skinned);
    final draw = o.draw ??= _skinDraw(d, joints, o.geometry!, frameInfo);
    if (draw == null) return _bindsJoints(d, joints);
    final place = draw.place;
    if (!place.inFrame) {
      place.inFrame = true;
      b.frame.add(place);
    }
    return draw.plan;
  }

  /// [d], which binds its JointInfo [joints] itself: the plan gets the
  /// block's bytes this frame at the skinned body's size.
  DrawPlan _bindsJoints(DrawPlan d, Uint8List joints) {
    if (_jointRoles[joints] case final st?) {
      _frameBlocks[joints] = _paddedJoints(st);
    }
    return d;
  }

  /// The bytes of the JointInfo block [joints] this frame.
  Uint8List _jointsOf(Uint8List joints) =>
      _jointRoles[joints]?.bytes ?? _blockBytes(joints);

  /// The texels of [p]'s joints in the table: its palette's, or more when
  /// its vertices index joints past the palette, which then read zeros as
  /// in the skinned body's block.
  int _jointTexels(_SkinPlace p) =>
      math.max(_jointsOf(p.joints).length >> 4, p.source.$3 * 4);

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
      vertex: LookPrograms.unskinned(d.vertex),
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
    return _SkinDraw(plan, place);
  }

  /// [skinned]'s twin (_FrameInfoTwin), its bytes this frame's.
  Uint8List _unskinnedInfo(Uint8List skinned) {
    final twin = _skins.twins[skinned] ?? _twin(skinned);
    if (!identical(twin.filled, _context)) {
      twin
        ..fill(_blockBytes(skinned))
        ..filled = _context;
      if (twin.role case final r?) giveRole(_frameBlocks, r, twin.bytes);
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

  // alloc-cold: a rig's first skinned draw, or its read ahead
  /// The rig file [name] (`rigs/<rig>`) and its primitives in mesh then
  /// primitive order, or null when the slice lacks it.
  (GltfDocument, List<Map<String, Object?>>)? _readRig(String name) {
    final file = sliceGameFile(slice, '$name.glb');
    if (file == null) return null;
    // readGlb's binary chunk is a view of the file's native bytes, which
    // are freed below. A copy of it outlives them.
    final owned = file.readOwned();
    final ({Map<String, Object?> json, Uint8List bin}) glb;
    try {
      final read = readGlb(owned.bytes);
      glb = (json: read.json, bin: Uint8List.fromList(read.bin));
    } finally {
      owned.free();
    }
    final doc = GltfDocument(glb.json, [glb.bin]);
    return (
      doc,
      [
        for (final m in ((doc.json['meshes'] as List?) ?? const []).cast<Map>())
          ...(m['primitives'] as List).cast<Map<String, Object?>>(),
      ],
    );
  }

  // alloc-cold: a skinned primitive's first draw.
  /// [mesh]'s vertices (`rigs/<rig>#k`, the rig's k-th primitive in mesh
  /// then primitive order) added to the sources once: (base, count, span).
  (int, int, int)? _skinSource(String mesh) {
    final hash = mesh.lastIndexOf('#');
    if (hash < 0) return null;
    final k = int.tryParse(mesh.substring(hash + 1));
    if (k == null) return null;
    final b = _skins;
    final name = mesh.substring(0, hash);
    if (name != b.glbName) {
      final glb = b.ahead[name] ?? _readRig(name);
      if (glb == null) return null;
      b
        ..glbName = name
        ..glbDoc = glb.$1
        ..glbPrimitives = glb.$2;
    }
    final doc = b.glbDoc!, primitives = b.glbPrimitives;
    if (k >= primitives.length) return null;
    final v = fsceneVertices(doc, primitives[k]);
    if (!v.skinned) return null;
    final floats = v.vertexCount * _skinSourceFloats;
    final at = b.vertices.add(
      v.vertices.buffer.asUint8List(v.vertices.offsetInBytes, floats * 4),
    );
    var span = 0;
    for (var i = 0; i < v.vertexCount; i++) {
      for (var j = 18; j < 22; j++) {
        span = math.max(
          span,
          v.vertices[i * _skinSourceFloats + j].toInt() + 1,
        );
      }
    }
    return (at >> 2, v.vertexCount, span);
  }

  /// The frame's dispatch, or null when no draw skinned once: each
  /// (joints, mesh) a whole number of 64-thread groups, its joints this
  /// frame's bytes of its JointInfo block, which the places of that block
  /// share in the joint table.
  DispatchPlan? _skinDispatch() {
    final b = _skins
      ..glbName = null
      ..glbDoc = null
      ..glbPrimitives = const [];
    final n = b.frame.length;
    if (n == 0) return null;
    // The places of the last dispatch in the same order, each with the same
    // joint bytes object, make the same tables. A block of a plan does not
    // change once a plan holds it.
    var same = n == b.lastPlaces.length && b.lastJoints != null;
    for (var i = 0; same && i < n; i++) {
      final p = b.frame[i];
      same =
          identical(p, b.lastPlaces[i]) &&
          identical(_jointsOf(p.joints), b.lastBytes[i]);
    }
    if (same) return _skinDispatchKept();
    // The places of the last dispatch in the same order with the same joint
    // texels give the same mesh and group tables. Only the joint table is
    // written again.
    var tables = n == b.lastPlaces.length && b.lastMeshes != null;
    if (b.spans.length < n) _growSpans(b, n);
    final spans = b.spans, lastSpans = b.lastSpans;
    // Each place's joint range, made for the first place of its JointInfo
    // block and as long as the longest span of its places.
    final rangeOf = b.rangeOf..clear();
    final rangeJoints = b.rangeJoints..clear();
    var ranges = 0;
    for (var i = 0; i < n; i++) {
      final p = b.frame[i];
      final span = spans[i] = _jointTexels(p);
      tables = tables && identical(p, b.lastPlaces[i]) && span == lastSpans[i];
      var r = rangeOf[p.joints];
      if (r == null) {
        r = ranges++;
        if (b.rangeSpans.length < ranges) _growRanges(b, ranges);
        rangeOf[p.joints] = r;
        rangeJoints.add(p.joints);
        b.rangeSpans[r] = span;
      } else if (span > b.rangeSpans[r]) {
        b.rangeSpans[r] = span;
      }
      b.placeRanges[i] = r;
    }
    final rangeSpans = b.rangeSpans, rangeTexels = b.rangeTexels;
    var texels = 0;
    for (var r = 0; r < ranges; r++) {
      rangeTexels[r] = texels;
      texels += rangeSpans[r];
    }
    b.lastPlaces.clear();
    b.lastBytes.clear();
    b.joints.next(texels * 16);
    final jointTable = b.joints.bytes;
    // The buffer of this turn holds the ranges of the last dispatches in the
    // same layout when the layout held since it was written. A range whose
    // joint state wrote no new bytes since then holds its bytes there. The
    // states in the table leave it before a new layout moves their ranges.
    if (!tables) {
      b.layout++;
      for (var i = 0; i < b.heldStates.length; i++) {
        b.heldStates[i].leaveTable();
      }
    }
    final turn = b.joints._turn;
    final held = b.held[turn];
    final layoutHeld =
        b.heldLayout[turn] == b.layout &&
        identical(held.table, jointTable) &&
        held.length >= ranges;
    if (!layoutHeld) held.reset(ranges, jointTable);
    b.heldLayout[turn] = b.layout;
    var moved = false;
    for (var r = 0; r < ranges; r++) {
      final joints = rangeJoints[r];
      final st = _jointRoles[joints];
      if (st?.written == _slots.frame) moved = true;
      if (layoutHeld && held.holds(r, st)) continue;
      final bytes = _jointsOf(joints);
      final at = rangeTexels[r] * 16, end = at + rangeSpans[r] * 16;
      final from = at + bytes.length;
      jointTable.setRange(at, from, bytes);
      if (end > from) jointTable.setRange(from, end, _zeros(end - from));
      held.keep(r, st);
    }
    if (!tables) _holdLayout(b, ranges, texels);
    final SkinGroups groups;
    Uint32List? meshTable;
    if (tables) {
      groups = b.groups[b.groupTurn];
    } else {
      b.meshes.next(n * 32);
      meshTable = b.meshes.words;
      groups = b.groups[b.groupTurn = (b.groupTurn + 1) % 3]..clear();
    }
    for (var i = 0; i < n; i++) {
      final p = b.frame[i]..inFrame = false;
      final (base, count, _) = p.source;
      b.lastPlaces.add(p);
      b.lastBytes.add(_jointsOf(p.joints));
      meshTable
        ?..[i * 8] = base
        ..[i * 8 + 1] = p.at
        ..[i * 8 + 2] = count
        ..[i * 8 + 3] = rangeTexels[b.placeRanges[i]]
        ..[i * 8 + 4] = groups.add(i, count);
    }
    final texel = texels;
    b.frame.clear();
    _context.buffer(_skinOut, b.outFloats * 4);
    final jointView = b.joints.view(texel * 16);
    // A table with joints written this frame differs from the last one, and
    // the plan writer copies it without comparing.
    if (moved) _slots.markRewritten(jointView);
    final Uint8List meshView;
    if (tables) {
      meshView = b.lastMeshes!;
      _slots
        ..markSteady(meshView)
        ..markSteady(groups.bytes);
    } else {
      meshView = b.meshes.view(n * 32);
      b
        ..spans = lastSpans
        ..lastSpans = spans;
    }
    b
      ..lastJoints = jointView
      ..lastMeshes = meshView;
    return _skinDispatchOf(jointView, meshView, groups);
  }

  /// Gives each joint state of this dispatch's [ranges] its range of the
  /// layout, which [texels] texels hold.
  void _holdLayout(_SkinOnce b, int ranges, int texels) {
    b.heldStates.clear();
    for (var r = 0; r < ranges; r++) {
      final st = _jointRoles[b.rangeJoints[r]];
      if (st == null) continue;
      st
        ..layout = b.layout
        ..range = r
        ..rangeAt = b.rangeTexels[r] * 16;
      b.heldStates.add(st);
    }
    b.heldTexels = texels;
  }

  // alloc-cold: more places than any dispatch before
  static void _growSpans(_SkinOnce b, int n) {
    b
      ..spans = Int32List(n * 2)
      ..lastSpans = (Int32List(n * 2)..setAll(0, b.lastSpans))
      ..placeRanges = Int32List(n * 2);
  }

  // alloc-cold: more joint ranges than any dispatch before
  static void _growRanges(_SkinOnce b, int n) {
    b
      ..rangeSpans = (Int32List(n * 2)..setAll(0, b.rangeSpans))
      ..rangeTexels = Int32List(n * 2);
  }

  /// The dispatch over last frame's tables, marked steady.
  DispatchPlan _skinDispatchKept() {
    final b = _skins;
    for (var i = 0; i < b.frame.length; i++) {
      b.frame[i].inFrame = false;
    }
    b.frame.clear();
    _context.buffer(_skinOut, b.outFloats * 4);
    final groups = b.groups[b.groupTurn];
    _slots
      ..markSteady(b.lastJoints!)
      ..markSteady(b.lastMeshes!)
      ..markSteady(groups.bytes);
    return _skinDispatchOf(b.lastJoints!, b.lastMeshes!, groups);
  }

  /// The dispatch over these tables, with the sources marked.
  DispatchPlan _skinDispatchOf(
    Uint8List jointView,
    Uint8List meshView,
    SkinGroups groups,
  ) {
    final b = _skins;
    final jointBytes = _context.role(b.jointsRole, jointView);
    final meshBytes = _context.role(b.meshRole, meshView);
    final groupBytes = _context.role(b.groupRole, groups.bytes);
    final group = groups.count, sources = b.vertices.view;
    if (identical(sources, b.lastSources)) {
      _slots.markSteady(sources);
    } else {
      _slots.markGrown(sources, b.lastSources);
      b.lastSources = sources;
    }
    return b.dispatch.kept(group, sources) ??
        b.dispatch.keep(
          _skinPlan(group, jointBytes, meshBytes, groupBytes, sources),
          group,
          sources,
        );
  }

  // alloc-cold: a batch whose shape changed
  /// The dispatch of [group] groups over these tables, kept.
  static DispatchPlan _skinPlan(
    int group,
    Uint8List jointBytes,
    Uint8List meshBytes,
    Uint8List groupBytes,
    Uint8List sources,
  ) {
    return DispatchPlan(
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
          'RawSkinSources': InlineBuffer(sources),
          'RawSkinOut': BufferRef(_skinOut),
        },
      ),
    );
  }
}

/// The reads of a scene's rigs ahead of their first skinned draws.
extension LookRigs on LookPasses {
  // alloc-cold: once per scene switch
  /// Reads the rig files of the agents of [scene] in [slice] that the
  /// skinning of their first drawn frame reads, and keeps them until the next
  /// call. An agent without a scene of its own counts. Returns the rigs read
  /// and their binary bytes.
  (int, int) readRigs(SliceIndex slice, String scene) {
    final b = _skins..ahead.clear();
    final key = scene.toLowerCase();
    var rigs = 0, bytes = 0;
    for (final a in slice.allAgents) {
      final tag = a.scene;
      if (tag != null && tag.toLowerCase() != key) continue;
      final rig = switch (a.json['outputs']) {
        {'rig': final String r} when r.endsWith('.glb') => r,
        _ => null,
      };
      if (rig == null) continue;
      final name = rig.substring(0, rig.length - 4);
      if (b.ahead.containsKey(name)) continue;
      final glb = _readRig(name);
      if (glb == null) continue;
      b.ahead[name] = glb;
      rigs++;
      bytes += glb.$1.buffers[0].lengthInBytes;
    }
    return (rigs, bytes);
  }
}
