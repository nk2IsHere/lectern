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
    final key = bytes ?? _noBlock;
    final had = _uniformViews[key];
    for (var u = had; u != null; u = u.next) {
      if (u.want == want) return u.view;
    }
    final Uint8List data;
    if (bytes != null && bytes.length >= want) {
      data = Uint8List.sublistView(bytes, 0, want);
    } else {
      data = Uint8List(want);
      if (bytes != null) data.setRange(0, bytes.length, bytes);
    }
    final view = host.emplace(data);
    _uniformViews[key] = _UniformView(want, view, had);
    return view;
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
  List<double>? _viewport;
  final _blends = <S2Blend?>[];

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
    return false;
  }

  /// Whether [v] differs from the viewport set last (and takes it).
  bool newViewport(List<double> v) {
    final had = _viewport;
    if (had != null && had.length == v.length) {
      var same = true;
      for (var i = 0; i < v.length && same; i++) {
        same = had[i] == v[i];
      }
      if (same) return false;
    }
    _viewport = v;
    return true;
  }

  /// Whether attachment [i]'s blend [b] differs from the one set last (and
  /// takes it).
  bool newBlend(int i, S2Blend b) {
    while (_blends.length <= i) {
      _blends.add(null);
    }
    final had = _blends[i];
    if (had != null &&
        had.enabled == b.enabled &&
        _sameOps(had.color, b.color) &&
        _sameOps(had.alpha, b.alpha)) {
      return false;
    }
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

  static bool _sameOps(List<String> a, List<String> b) =>
      a.length == b.length && a[0] == b[0] && a[1] == b[1] && a[2] == b[2];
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

/// A block's view in this frame's uniform ring for [want] bytes, and its
/// views for other sizes (a block is mostly bound at one size: one lookup,
/// no map a block a frame).
final class _UniformView {
  _UniformView(this.want, this.view, this.next);
  final int want;
  final gpu.BufferView view;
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
