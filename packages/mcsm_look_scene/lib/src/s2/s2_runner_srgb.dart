part of 's2_frame_runner.dart';

/// sRGB views of 8-bit RGBA targets. flutter_gpu views cannot change a
/// texture's format (the spec's engine gaps), so each such target gets an
/// sRGB twin of the same bytes: a pass that draws through an sRGB view
/// draws into the twin (encoding as it writes, blending linear) and its
/// bytes go back to the target after the pass; a pass that samples through
/// one samples the twin, refreshed from the target first. The copies go
/// through a buffer, since a texture copy needs equal formats.
extension _RunnerSrgb on S2FrameRunner {
  bool _srgbCapable(String target) {
    final f = _specs[target]?.format;
    return f == 'R8G8B8A8_UNORM' || f == 'RGBA8';
  }

  gpu.Texture _twin(String target) {
    final base = targets[target]!;
    final had = _srgbTwins[target];
    if (had != null && had.width == base.width && had.height == base.height) {
      return had;
    }
    return _srgbTwins[target] = gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      base.width,
      base.height,
      format: gpu.PixelFormat.r8g8b8a8UNormIntSRGB,
      enableRenderTargetUsage: true,
      enableShaderReadUsage: true,
    );
  }

  gpu.DeviceBuffer _staging(int bytes) {
    final had = _srgbStaging;
    if (had != null && had.sizeInBytes >= bytes) return had;
    return _srgbStaging = gpu.gpuContext.createDeviceBuffer(
      gpu.StorageMode.devicePrivate,
      bytes,
    );
  }

  /// Copies [from]'s bytes into [to] (same size, 4 bytes a texel).
  void _copyBytes(gpu.CommandBuffer cb, gpu.Texture from, gpu.Texture to) {
    final bytes = from.width * from.height * 4;
    final buf = _staging(bytes);
    cb
      ..copyTextureRegionToBuffer(
        from,
        buf,
        x: 0,
        y: 0,
        width: from.width,
        height: from.height,
      )
      ..copyBufferToTexture(
        gpu.BufferView(buf, offsetInBytes: 0, lengthInBytes: bytes),
        gpu.TextureRegion(to),
      );
  }

  /// Before render pass [r]: the twins its draws sample refreshed, and the
  /// twins it draws into loaded when it keeps their contents.
  void _srgbBefore(gpu.CommandBuffer cb, S2RenderPassPlan r) {
    final read = <String>{};
    for (final d in r.draws) {
      for (final res in [d.vertexResources, d.pixelResources]) {
        for (final t in res.textures.values) {
          if (t is S2TargetTexture && t.srgb && _srgbCapable(t.target)) {
            read.add(t.target);
          }
        }
      }
    }
    for (final c in r.colors) {
      if (c.srgb && c.clear == null && _srgbCapable(c.target)) {
        read.add(c.target);
      }
    }
    for (final t in read) {
      _copyBytes(cb, targets[t]!, _twin(t));
      _passLog?.add('blit srgb in $t');
    }
  }

  /// The texture colour attachment [c] draws into.
  gpu.Texture _colorTexture(S2Attachment c) =>
      c.srgb && _srgbCapable(c.target) ? _twin(c.target) : targets[c.target]!;

  /// After render pass [r]: what it drew through sRGB views back in the
  /// targets.
  void _srgbAfter(gpu.CommandBuffer cb, S2RenderPassPlan r) {
    for (final c in r.colors) {
      if (c.srgb && _srgbCapable(c.target)) {
        _copyBytes(cb, _twin(c.target), targets[c.target]!);
        _passLog?.add('blit srgb out ${c.target}');
      }
    }
  }
}
