part of 's2_frame_runner.dart';

/// The runner's compute passes: a translated compute shader bound as the
/// exe binds its own, dispatched directly or from GPU-written arguments.
extension _RunnerCompute on S2FrameRunner {
  void _dispatch(gpu.CommandBuffer cb, S2DispatchPlan c, gpu.HostBuffer host) {
    final shader = assets.shader(c.shader);
    final info = assets.index.shaders[c.shader]!;
    final pipeline = _computePipelines[c.shader] ??= gpu.gpuContext
        .createComputePipeline(shader);
    final pass = cb.createComputePass()..bindPipeline(pipeline);
    final res = c.resources;
    for (final b in info.blocks) {
      final bytes = res.blocks[b.name];
      final data = Uint8List(b.rows * 16);
      if (bytes != null) {
        data.setRange(
          0,
          bytes.length < data.length ? bytes.length : data.length,
          bytes,
        );
      }
      pass.bindUniform(
        shader.getUniformSlot(b.name),
        host.emplace(ByteData.sublistView(data)),
      );
    }
    for (final t in info.textures) {
      final ref = res.textures[t.name];
      if (t.type == 'textureBuffer' || t.type == 'utextureBuffer') {
        final (view, format) = switch (ref) {
          final S2BufferTexture b => (_inline(b.bytes), b.format),
          final S2BufferTextureRef r => (
            _bufferView(r.ref),
            r.ref.format ?? 'R32G32B32A32_FLOAT',
          ),
          _ => (_inline(Uint8List(16)), 'R32G32B32A32_FLOAT'),
        };
        pass.bindTexelBuffer(
          shader.getTexelBufferSlot(t.name),
          view,
          s2PixelFormat(format),
        );
        continue;
      }
      pass.bindSeparateTexture(
        shader.getSeparateTextureSlot(t.name),
        _texture(ref, t.type),
      );
    }
    for (final (slot, comparison) in info.samplers) {
      final s =
          res.samplers[slot] ??
          S2SamplerState(compare: comparison ? 'lessEqual' : null);
      pass.bindSeparateSampler(
        shader.getSeparateSamplerSlot('s$slot'),
        s2Sampler(s),
      );
    }
    for (final MapEntry(key: name, value: ref) in res.storage.entries) {
      switch (ref) {
        case final S2ImageRef i:
          pass.bindStorageImage(
            shader.getStorageImageSlot(name),
            _imageView(i, array: (info.storage[name] ?? '').contains('Array')),
          );
        case final S2InlineBuffer b when b.format != null:
          pass.bindTexelBuffer(
            shader.getTexelBufferSlot(name),
            _inline(b.bytes),
            s2PixelFormat(b.format!),
          );
        case final S2InlineBuffer b:
          pass.bindStorageBuffer(
            shader.getStorageBufferSlot(name),
            _inline(b.bytes),
          );
        case final S2BufferRef r when r.format != null:
          pass.bindTexelBuffer(
            shader.getTexelBufferSlot(name),
            _bufferView(r),
            s2PixelFormat(r.format!),
          );
        case final S2BufferRef r:
          pass.bindStorageBuffer(
            shader.getStorageBufferSlot(name),
            _bufferView(r),
          );
      }
    }
    try {
      if (c.indirect case final args?) {
        pass.dispatchIndirect(_bufferView(args));
      } else {
        pass.dispatch(c.groups[0], c.groups[1], c.groups[2]);
      }
    } on Exception catch (e) {
      // Reported once per shader; the frame goes on without its output.
      if (_failed.add(c.shader)) warn?.call('S2 dispatch ${c.shader}: $e');
    }
    pass.barrier();
  }
}
