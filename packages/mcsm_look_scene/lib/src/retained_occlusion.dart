// Retained command encoding for the occlusion pass (mcsm6, engine patch
// 0008): each static opaque TtMesh item's occlusion draw is recorded once
// per info-ring slot (the engine keeps everything the draw sent) and replayed
// in later frames; only the data that changes is rewritten (the camera, an
// item's gathered material values, its transform), in buffers this keeps one
// copy of per slot, so the GPU never reads a block being rewritten. The
// order is the encoder's: ShadowEncoder (flutter_scene P24) asks for each
// draw in turn, and queued replays go before each draw of its own.
part of 'shadows.dart';

/// One pass kind's retained draws (the merged pass and the occlusion pass
/// on its own draw to different targets, so their pipelines differ).
class _RetainedOcclusion {
  _RetainedOcclusion(this._shadows, int slots)
    : _slots = [for (var i = 0; i < slots; i++) _RetainedSlot()];

  final TtShadows _shadows;
  final List<_RetainedSlot> _slots;

  /// One slot per info-ring texture as the ring grows (TtShadows.reserveViews).
  void grow(int slots) {
    while (_slots.length < slots) {
      _slots.add(_RetainedSlot());
    }
  }

  _RetainedSlot? _slot;
  gpu.RenderPass? _pass;
  gpu.Shader? _fragment;
  bool _merged = false;
  final _queue = Int32List(4096);
  int _queued = 0;

  /// Draws recorded and replayed this frame (the run log).
  int recorded = 0, replayed = 0;

  static final _alignment = math.max(
    16,
    gpu.gpuContext.minimumUniformByteAlignment,
  );

  /// The slot's shared blocks: FrameInfo (28 floats) at 0, then the merged
  /// pass's prepass info (4 floats) at the next aligned offset past it, then
  /// the records. (The prepass info used to sit at one alignment unit: past
  /// FrameInfo where the unit is 256 bytes (Metal, GLES), but inside it at
  /// Vulkan's 64 (NVIDIA, Intel), where it overwrote the camera position the
  /// merged pass's linear depth reads: wrong depth at silhouettes, so DOF and
  /// occlusion were off.)
  static const _frameInfoBytes = 28 * 4;
  static final _prepassOffset = _alignUp(_frameInfoBytes, _alignment);
  static final _sharedBytes = _alignUp(_prepassOffset + 16, _alignment);
  static int _alignUp(int n, int a) => (n + a - 1) ~/ a * a;

  /// Starts a frame's pass: the slot's shared blocks (FrameInfo as the
  /// encoder binds it for these draws, and the merged pass's prepass info).
  void begin(
    int slot,
    gpu.RenderPass pass,
    gpu.Shader fragment,
    Matrix4 viewProjection,
    Vector3 cameraPosition, {
    Float32List? prepassForward,
  }) {
    final s = _slot = _slots[slot];
    // Re-recorded draws stay in the list: start the slot afresh once most
    // of it is stale.
    if (s.list case final l? when l.length > 2 * s.records.length + 256) {
      s.reset();
    }
    _pass = pass;
    _fragment = fragment;
    _merged = prepassForward != null;
    _queued = 0;
    s.ensure();
    // bindUnskinnedFrameInfo's block: the view-projection, the camera
    // position, depth bias 0 and no depth offsets (the encoder clears them).
    final f = s.scratch
      ..fillRange(0, 28, 0)
      ..setAll(0, viewProjection.storage)
      ..[16] = cameraPosition.x
      ..[17] = cameraPosition.y
      ..[18] = cameraPosition.z;
    s.buffer!.overwrite(
      ByteData.sublistView(f, 0, 28),
      destinationOffsetInBytes: 0,
    );
    if (prepassForward != null) {
      s.buffer!.overwrite(
        ByteData.sublistView(prepassForward),
        destinationOffsetInBytes: _prepassOffset,
      );
    }
  }

  void end() {
    flush();
    _pass = null;
    _slot = null;
  }

  /// Sends the queued replays (ShadowEncoder.beforeOwnDraw).
  bool flush() {
    final n = _queued;
    if (n == 0) return false;
    _queued = 0;
    gpu.mcsmReplay(_pass!, _slot!.list!, _queue, n);
    replayed += n;
    return true;
  }

  /// ShadowEncoder.retainedDraw: queues [item]'s replay, or records it.
  bool draw(RenderItem item) {
    final slot = _slot;
    final pass = _pass;
    if (slot == null || pass == null) return false;
    final shadows = _shadows;
    final m = item.material;
    if (m is! PreprocessedMaterial || !shadows._opaque.containsKey(m)) {
      return false;
    }
    final geometry = item.geometry;
    if (!const {
          UnskinnedGeometry,
          MeshGeometry,
        }.contains(geometry.runtimeType) ||
        item.instanceTransforms != null ||
        hasMeshDrawSelector(item) ||
        m.depthAlphaMasked) {
      return false;
    }
    if (kInstanceRecordFloats + (m.instanceAttributes?.floatCount ?? 0) >
        _Record.instanceFloats) {
      return false;
    }
    final fragment =
        shadows._surfaceFor?.call(m) ??
        m.depthSurfaceShader(DepthSurfaceKind.shadow);
    if (!identical(fragment, _fragment)) return false;
    // The fast path: the same material and geometry as recorded, so the
    // same pipeline and layout; only what can change per frame is checked.
    final known = slot.records[item];
    if (known != null &&
        identical(known.material, m) &&
        identical(known.geometry, geometry) &&
        identical(known.fragment, fragment)) {
      final materialCull = m.renderCullMode;
      final cullMode =
          item.shadowDoubleSided || materialCull == gpu.CullMode.none
          ? gpu.CullMode.none
          : materialCull;
      final (diffuse, diffuseSampler) = m.parameters.resolvedSampler(
        'diffuse_map',
      );
      if (identical(known.diffuse, diffuse) &&
          identical(known.diffuseSampler, diffuseSampler) &&
          identical(known.gobo, shadows._goboMap) &&
          identical(known.atlas, shadows.atlas) &&
          identical(known.info, shadows.info) &&
          known.cullMode == cullMode &&
          known.windingFlipped == item.windingFlipped &&
          known.receives == shadows._receiving.contains(m)) {
        _refresh(slot, known, item, m, known.attributeFloats);
        if (_queued + known.count > _queue.length) flush();
        for (var i = 0; i < known.count; i++) {
          _queue[_queued++] = known.first + i;
        }
        return true;
      }
    }
    final instanceSchema = m.instanceAttributes;
    final attributeFloats = instanceSchema?.floatCount ?? 0;
    final attributes = m.vertexAttributesFor(null);
    final vertexShader = geometry.vertexShader;
    geometry.useVertexAttributes(attributes);
    final layout = geometry.instancedVertexLayoutFor(
      instanceSchema,
      attributes,
    );
    final pipeline = cachedRenderPipeline(vertexShader, fragment!, layout);
    if (pipeline == null) return false;
    final instanced =
        geometry.instancedVertexLayout != null &&
        geometry.bindsModelTransformInstance;
    final materialCull = m.renderCullMode;
    final cullMode = item.shadowDoubleSided || materialCull == gpu.CullMode.none
        ? gpu.CullMode.none
        : materialCull;
    final receives = shadows._receiving.contains(m);
    final (diffuse, diffuseSampler) = m.parameters.resolvedSampler(
      'diffuse_map',
    );
    final gobo = shadows._goboMap;
    final rec = slot.records[item];
    if (rec != null &&
        identical(rec.pipeline, pipeline) &&
        identical(rec.geometry, geometry) &&
        identical(rec.diffuse, diffuse) &&
        identical(rec.diffuseSampler, diffuseSampler) &&
        identical(rec.gobo, gobo) &&
        identical(rec.atlas, shadows.atlas) &&
        identical(rec.info, shadows.info) &&
        rec.cullMode == cullMode &&
        rec.windingFlipped == item.windingFlipped &&
        rec.primitiveType == geometry.primitiveType &&
        rec.receives == receives &&
        rec.instanced == instanced &&
        rec.attributeFloats == attributeFloats) {
      _refresh(slot, rec, item, m, attributeFloats);
      if (_queued + rec.count > _queue.length) flush();
      for (var i = 0; i < rec.count; i++) {
        _queue[_queued++] = rec.first + i;
      }
      return true;
    }
    // Record it (after what is queued, which must go first).
    flush();
    final r = rec ?? _Record();
    if (rec == null || !r.fits(slot)) {
      if (!slot.reserve(r, _alignment)) {
        // The slot's buffer is full: a bigger one, everything re-recorded.
        slot.grow();
        slot.reserve(r, _alignment);
      }
      slot.records[item] = r;
    }
    r
      ..pipeline = pipeline
      ..material = m
      ..fragment = fragment
      ..geometry = geometry
      ..diffuse = diffuse
      ..diffuseSampler = diffuseSampler
      ..gobo = gobo
      ..atlas = shadows.atlas
      ..info = shadows.info
      ..cullMode = cullMode
      ..windingFlipped = item.windingFlipped
      ..primitiveType = geometry.primitiveType
      ..receives = receives
      ..instanced = instanced
      ..attributeFloats = attributeFloats;
    r.depth.fillRange(0, r.depth.length, 0);
    r.transform.fillRange(0, 16, double.nan);
    _refresh(slot, r, item, m, attributeFloats);
    final buffer = slot.buffer!;
    item.applyJointsTexture(geometry);
    item.applyMorphWeights(geometry);
    pass
      ..clearBindings()
      ..bindPipeline(pipeline)
      ..setPrimitiveType(geometry.primitiveType)
      ..setCullMode(cullMode);
    clearCurrentDrawDepthOffset();
    geometry.bindGeometryBuffers(pass);
    pass.bindUniform(
      vertexShader.cachedUniformSlot('FrameInfo'),
      gpu.BufferView(buffer, offsetInBytes: 0, lengthInBytes: _frameInfoBytes),
    );
    pass.bindUniform(
      fragment.cachedUniformSlot('TtDepthParams'),
      gpu.BufferView(
        buffer,
        offsetInBytes: r.depthOffset,
        lengthInBytes: TtShadows._depthBlockBytes,
      ),
    );
    pass.bindTexture(
      fragment.cachedUniformSlot('diffuse_map'),
      diffuse,
      sampler: diffuseSampler,
    );
    if (_merged) {
      pass.bindUniform(
        fragment.cachedUniformSlot('TtPrepassInfo'),
        gpu.BufferView(
          buffer,
          offsetInBytes: _prepassOffset,
          lengthInBytes: 16,
        ),
      );
    }
    shadows._bindOcclusionTextures(pass, fragment, receives);
    if (instanced) {
      pass.bindVertexBuffer(
        gpu.BufferView(
          buffer,
          offsetInBytes: r.instanceOffset,
          lengthInBytes: r.instanceLength,
        ),
        slot: geometry.vertexStreamCount,
      );
    }
    pass.setWindingOrder(
      item.windingFlipped
          ? gpu.WindingOrder.counterClockwise
          : gpu.WindingOrder.clockwise,
    );
    final list = slot.list!;
    r.first = list.length;
    gpu.mcsmBeginRecording(pass, list);
    try {
      drawOrRejectPipeline(pass, geometry, pipeline);
    } finally {
      gpu.mcsmEndRecording(pass);
    }
    r.count = list.length - r.first;
    recorded++;
    return true;
  }

  /// The item's gathered material values and transform, rewritten in this
  /// slot's copy where they changed.
  void _refresh(
    _RetainedSlot slot,
    _Record r,
    RenderItem item,
    PreprocessedMaterial m,
    int attributeFloats,
  ) {
    final depth = _shadows._gatherDepthParams(m);
    if (!_sameBytes(depth, r.depth)) {
      r.depth.setAll(0, depth);
      slot.buffer!.overwrite(
        ByteData.sublistView(r.depth),
        destinationOffsetInBytes: r.depthOffset,
      );
    }
    if (!r.instanced) return;
    final t = item.worldTransform.storage;
    var same = true;
    for (var i = 0; i < 16; i++) {
      if (t[i] != r.transform[i]) {
        same = false;
        break;
      }
    }
    if (same) return;
    r.transform.setAll(0, t);
    final packed = packSingleInstanceData(
      item.worldTransform,
      attributeFloats: attributeFloats,
    );
    final bytes = ByteData.sublistView(packed);
    r.instanceLength = bytes.lengthInBytes;
    slot.buffer!.overwrite(bytes, destinationOffsetInBytes: r.instanceOffset);
  }

  static bool _sameBytes(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// One ring slot's draw list and the buffer its draws read.
class _RetainedSlot {
  gpu.McsmDrawList? list;
  gpu.DeviceBuffer? buffer;
  int capacity = 256 * 1024;
  int used = 0;
  final scratch = Float32List(32);
  final records = Map<RenderItem, _Record>.identity();

  void ensure() {
    if (buffer != null) return;
    list = gpu.McsmDrawList();
    buffer = gpu.gpuContext.createDeviceBuffer(
      gpu.StorageMode.hostVisible,
      capacity,
    );
    // The shared blocks: FrameInfo, then the prepass info.
    used = _RetainedOcclusion._sharedBytes;
  }

  /// [r]'s blocks (its material values, its instance record) in the buffer.
  bool reserve(_Record r, int alignment) {
    final a = alignment;
    var o = (used + a - 1) ~/ a * a;
    final depthOffset = o;
    o += TtShadows._depthBlockBytes;
    o = (o + a - 1) ~/ a * a;
    final instanceOffset = o;
    o += r.instanceBytes;
    if (o > capacity) return false;
    r
      ..depthOffset = depthOffset
      ..instanceOffset = instanceOffset
      ..owner = this;
    used = o;
    return true;
  }

  void grow() {
    capacity *= 2;
    reset();
  }

  /// A new list and buffer; every draw is recorded again.
  void reset() {
    buffer = null;
    list = null;
    records.clear();
    ensure();
  }
}

class _Record {
  _RetainedSlot? owner;
  int depthOffset = 0, instanceOffset = 0;
  // Room for one instance record ([instanceFloats] floats at most), and the
  // bytes it takes.
  static const instanceFloats = 64;
  final int instanceBytes = instanceFloats * 4;
  int instanceLength = 0;
  int first = 0, count = 0;
  final depth = Uint8List(TtShadows._depthBlockBytes);
  final transform = Float64List(16);
  gpu.RenderPipeline? pipeline;
  PreprocessedMaterial? material;
  gpu.Shader? fragment;
  Geometry? geometry;
  gpu.Texture? diffuse, gobo, atlas, info;
  gpu.SamplerOptions? diffuseSampler;
  gpu.CullMode cullMode = gpu.CullMode.none;
  bool windingFlipped = false;
  gpu.PrimitiveType primitiveType = gpu.PrimitiveType.triangle;
  bool receives = false, instanced = false;
  int attributeFloats = 0;

  /// Whether its blocks are in [slot]'s current buffer.
  bool fits(_RetainedSlot slot) => identical(owner, slot);
}
