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
  gpu.BufferView _uniform(S2UniformRing host, Uint8List? bytes, int want) {
    final key = bytes ?? _noBlock;
    return (_uniformViews[key] ??= {})[want] ??= () {
      final Uint8List data;
      if (bytes != null && bytes.length >= want) {
        data = Uint8List.sublistView(bytes, 0, want);
      } else {
        data = Uint8List(want);
        if (bytes != null) data.setRange(0, bytes.length, bytes);
      }
      return host.emplace(ByteData.sublistView(data));
    }();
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

/// One shader's slots in its interface's order.
class _ShaderSlots {
  _ShaderSlots(this.shader, S2Shader info)
    : uniforms = List.filled(info.blocks.length, null),
      textures = List.filled(info.textures.length, null),
      samplers = List.filled(info.samplers.length, null);
  final gpu.Shader shader;
  final List<gpu.UniformSlot?> uniforms;

  /// A texture's separate-texture or texel-buffer slot, by its type.
  final List<gpu.StorageSlot?> textures;
  final List<gpu.StorageSlot?> samplers;
}

/// The sampler a shader's sampler object gets when the plan names none.
const s2DefaultSampler = S2SamplerState();
const s2DefaultCompareSampler = S2SamplerState(compare: 'lessEqual');

final _noBlock = Uint8List(0);
