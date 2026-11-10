part of 's2_frame_runner.dart';

/// Binding lookups kept across draws and frames: a slot object resolves its
/// name in the engine on first use, so a slot made per bind paid a native
/// name lookup on every draw; and a frame's constant blocks are shared by
/// many draws (the camera, the scene, a light group's blocks), so each is
/// written to the uniform ring once per frame and its view rebound.
extension _RunnerSlots on S2FrameRunner {
  T _slot<T extends Object>(gpu.Shader s, String key, T Function() make) =>
      (_slots[s] ??= {}).putIfAbsent(key, make) as T;

  gpu.UniformSlot _uniformSlot(gpu.Shader s, String name) =>
      _slot(s, 'u$name', () => s.getUniformSlot(name));

  gpu.StorageSlot _textureSlot(gpu.Shader s, String name) =>
      _slot(s, 't$name', () => s.getSeparateTextureSlot(name));

  gpu.StorageSlot _samplerSlot(gpu.Shader s, int slot) =>
      _slot(s, 's$slot', () => s.getSeparateSamplerSlot('s$slot'));

  gpu.StorageSlot _texelSlot(gpu.Shader s, String name) =>
      _slot(s, 'x$name', () => s.getTexelBufferSlot(name));

  gpu.StorageSlot _imageSlot(gpu.Shader s, String name) =>
      _slot(s, 'i$name', () => s.getStorageImageSlot(name));

  gpu.StorageSlot _bufferSlot(gpu.Shader s, String name) =>
      _slot(s, 'b$name', () => s.getStorageBufferSlot(name));

  /// [bytes] as a block of [want] bytes (its declared rows; zero-padded when
  /// the plan's block is shorter), written once per frame.
  gpu.BufferView _uniform(S2UniformRing host, Uint8List? block, int want) {
    // A frame role binds the frame's bytes for it (S2FrameRole).
    final bytes = block != null && block.isEmpty
        ? _frameBlocks[block] ?? block
        : block;
    return _uniformEntry(host, bytes, want).view;
  }

  /// [_uniform] of a stage's [i]th block through the entry the stage keeps
  /// for it ([c]'s, a block of bytes, not a role's): a kept draw's blocks
  /// bind without a lookup by block.
  gpu.BufferView _stageUniform(S2UniformRing host, _StageInputs c, int i) {
    final block = c.blocks[i];
    if (block == null || block.isEmpty) {
      // A role's view, found once a run for every stage that binds it.
      final role = c.roles[i];
      final want = c.bytes[i];
      if (role != null && role.run == _runs && role.want == want) {
        return role.view!;
      }
      final view = _uniform(host, block, want);
      if (role != null) {
        role
          ..run = _runs
          ..want = want
          ..view = view;
      }
      return view;
    }
    final e = c.entries[i];
    if (e != null) {
      if (e.run == _runs) return e.view;
      final store = _store;
      if (store != null && e.epoch == store.epoch) {
        e.run = _runs;
        return e.view;
      }
    }
    final made = c.entries[i] = _uniformEntry(host, block, c.bytes[i]);
    return made.view;
  }

  /// The entry of [bytes] as a block of [want] bytes, its view written for
  /// this run.
  _UniformView _uniformEntry(S2UniformRing host, Uint8List? bytes, int want) {
    final key = bytes ?? _noBlock;
    final had = _uniformViews[key];
    _UniformView? at;
    for (var u = had; u != null; u = u.next) {
      if (u.want != want) continue;
      if (u.run == _runs) return u;
      at = u;
      break;
    }
    final store = _store;
    // A block placed for good binds its place again (its bytes never
    // change once made, keepBlocks).
    if (at != null && store != null && at.epoch == store.epoch) {
      return at..run = _runs;
    }
    final Uint8List data;
    if (bytes != null && bytes.length >= want) {
      data = Uint8List.sublistView(bytes, 0, want);
    } else {
      data = Uint8List(want);
      if (bytes != null) data.setRange(0, bytes.length, bytes);
    }
    // A block bound in the run before as well is placed for good: one made
    // for a single frame stays in the ring.
    if (at != null && store != null && at.run == _runs - 1) {
      if (store.place(data) case final view?) {
        return at
          ..view = view
          ..run = _runs
          ..epoch = store.epoch;
      }
    }
    final view = host.emplace(data);
    if (at != null) {
      // A block bound in an earlier run: written to this run's ring again,
      // its entry kept (no map insert for the blocks a still frame binds
      // again).
      return at
        ..view = view
        ..run = _runs
        ..epoch = -1;
    }
    final made = _UniformView(want, view, had)..run = _runs;
    _uniformViews[key] = made;
    return made;
  }

  /// [s] as the engine's sampler, one per distinct state (looked up once per
  /// state object: the plans reuse theirs from frame to frame).
  gpu.McsmSampler _sampler(
    S2SamplerState s,
  ) => _samplerObjects[s] ??= _samplers.putIfAbsent(
    '${s.minLinear}${s.magLinear}${s.mipLinear}${s.address.join()}'
    '${s.anisotropy}${s.compare}${s.minLod}${s.maxLod}${s.lodBias}${s.border}',
    () => s2Sampler(s),
  );

  /// [shader]'s slots by its interface's lists ([info]'s blocks, textures
  /// and samplers), resolved on first use.
  _ShaderSlots _slotsOf(gpu.Shader shader, S2Shader info) {
    final had = _shaderSlots[info];
    if (had != null && identical(had.shader, shader)) return had;
    return _shaderSlots[info] = _ShaderSlots(shader, info);
  }
}

/// What a render pass holds from its last draw: the engine keeps the
/// bindings until they are cleared, and depth, viewport and blend state
/// until they are set again, so a draw sends only what differs.
class _PassState {
  gpu.Shader? _vs, _fs;
  int _vertexSlots = -1;
  final vertex = _Bound(), pixel = _Bound();
  bool? depthWrite;
  gpu.CompareFunction? compare;
  gpu.Viewport? _viewport;
  final _blends = <_FixedBlend?>[];

  /// The stencil test set last (none: the engine's default, off) and the
  /// reference set last.
  S2Stencil? _stencil;
  int? stencilRef;

  /// Whether the draw's shaders and vertex slot count are the last draw's,
  /// so the pass's bindings stand; else they are forgotten (the caller
  /// clears the pass's).
  bool sameShaders(gpu.Shader vs, gpu.Shader? fs, int vertexSlots) {
    if (identical(vs, _vs) &&
        identical(fs, _fs) &&
        vertexSlots == _vertexSlots) {
      return true;
    }
    _vs = vs;
    _fs = fs;
    _vertexSlots = vertexSlots;
    vertex.clear();
    pixel.clear();
    forgetVertex();
    return false;
  }

  /// The vertex views bound last per slot and the index view, while the
  /// pass's bindings stand.
  final _vertexViews = List<gpu.BufferView?>.filled(16, null);
  gpu.BufferView? _index;

  /// Whether [v] differs from the view slot [slot] holds (and takes it).
  bool newVertex(int slot, gpu.BufferView v) {
    final had = _vertexViews[slot];
    if (identical(had, v) ||
        (had != null &&
            identical(had.buffer, v.buffer) &&
            had.offsetInBytes == v.offsetInBytes &&
            had.lengthInBytes == v.lengthInBytes)) {
      return false;
    }
    _vertexViews[slot] = v;
    return true;
  }

  /// Whether [v] differs from the index view bound last (and takes it).
  bool newIndex(gpu.BufferView v) {
    final had = _index;
    if (identical(had, v) ||
        (had != null &&
            identical(had.buffer, v.buffer) &&
            had.offsetInBytes == v.offsetInBytes &&
            had.lengthInBytes == v.lengthInBytes)) {
      return false;
    }
    _index = v;
    return true;
  }

  /// The vertex and index views are not known (cleared, or bound apart).
  void forgetVertex() {
    _vertexViews.fillRange(0, 16, null);
    _index = null;
  }

  /// Whether [v] differs from the viewport set last (and takes it): one
  /// object per distinct viewport (_viewportOf).
  bool newViewport(gpu.Viewport v) {
    if (identical(_viewport, v)) return false;
    _viewport = v;
    return true;
  }

  /// Whether attachment [i]'s blend [b] differs from the one set last (and
  /// takes it): one object per distinct blend (_fixedBlend).
  bool newBlend(int i, _FixedBlend b) {
    while (_blends.length <= i) {
      _blends.add(null);
    }
    if (identical(_blends[i], b)) return false;
    _blends[i] = b;
    return true;
  }

  /// Whether stencil test [s] differs from the one set last (and takes it).
  bool newStencil(S2Stencil? s) {
    final had = _stencil;
    if (identical(had, s)) return false;
    if (had != null &&
        s != null &&
        had.func == s.func &&
        had.passOp == s.passOp &&
        had.readMask == s.readMask &&
        had.writeMask == s.writeMask) {
      return false;
    }
    _stencil = s;
    return true;
  }
}

/// What a stage bound last per slot (blocks, textures, samplers in its
/// interface's order), for one shader interface.
class _Bound {
  S2Shader? _info;
  List<Object?> _last = const [];

  void clear() => _info = null;

  List<Object?> of(S2Shader info) {
    if (identical(info, _info)) return _last;
    _info = info;
    return _last = List.filled(
      info.blocks.length + info.textures.length + info.samplers.length,
      null,
    );
  }
}

/// A frame role's view in the run that last bound it (S2FrameRole: its
/// bytes the same for the whole run), shared by every stage that binds
/// the role.
final class _RoleView {
  int run = -1, want = -1;
  gpu.BufferView? view;
}

/// A block's view in a run's uniform ring for [want] bytes, and its views
/// for other sizes (a block is mostly bound at one size: one lookup, no map
/// a block a frame).
final class _UniformView {
  _UniformView(this.want, this.view, this.next);
  final int want;

  /// The block's view in the ring of the run [run] that wrote it, or in
  /// the block store ([epoch]: the store's epoch then).
  gpu.BufferView view;
  int run = -1, epoch = -1;
  final _UniformView? next;
}

/// One shader's slots in its interface's order.
class _ShaderSlots {
  _ShaderSlots(this.shader, S2Shader info)
    : uniforms = List.filled(info.blocks.length, null),
      textures = List.filled(info.textures.length, null),
      samplers = List.filled(info.samplers.length, null);
  final gpu.Shader shader;
  final List<gpu.UniformSlot?> uniforms;

  /// A compute stage's storage slots by name, per kind (image, texel
  /// buffer, buffer): the skinning's hundreds of dispatches a frame each
  /// bind two, and the slot cache's keys are names joined with their kind.
  final images = <String, gpu.StorageSlot>{};
  final texels = <String, gpu.StorageSlot>{};
  final buffers = <String, gpu.StorageSlot>{};

  /// A texture's separate-texture or texel-buffer slot, by its type.
  final List<gpu.StorageSlot?> textures;
  final List<gpu.StorageSlot?> samplers;
}

/// The sampler a shader's sampler object gets when the plan names none.
const s2DefaultSampler = S2SamplerState();
const s2DefaultCompareSampler = S2SamplerState(compare: 'lessEqual');

final _noBlock = Uint8List(0);
