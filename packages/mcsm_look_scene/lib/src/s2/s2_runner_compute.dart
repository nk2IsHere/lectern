part of 's2_frame_runner.dart';

/// The runner's compute passes: a translated compute shader bound as the
/// exe binds its own, dispatched directly or from GPU-written arguments.
extension _RunnerCompute on S2FrameRunner {
  void _dispatch(gpu.CommandBuffer cb, S2DispatchPlan c, S2UniformRing host) {
    final shader = assets.shader(c.shader);
    final info = assets.index.shaders[c.shader]!;
    final pipeline = _computePipelines[c.shader] ??= gpu.gpuContext
        .createComputePipeline(shader);
    final pass = cb.createComputePass()..bindPipeline(pipeline);
    final res = c.resources;
    for (final b in info.blocks) {
      pass.bindUniform(
        _uniformSlot(shader, b.name),
        _uniform(host, res.blocks[b.name], b.rows * 16),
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
          _texelSlot(shader, t.name),
          view,
          s2PixelFormat(format),
        );
        continue;
      }
      pass.bindSeparateTexture(
        _textureSlot(shader, t.name),
        _texture(ref, t.type),
      );
    }
    for (final (slot, comparison) in info.samplers) {
      final s =
          res.samplers[slot] ??
          S2SamplerState(compare: comparison ? 'lessEqual' : null);
      pass.bindSeparateSampler(_samplerSlot(shader, slot), _sampler(s));
    }
    for (final MapEntry(key: name, value: ref) in res.storage.entries) {
      switch (ref) {
        case final S2ImageRef i:
          pass.bindStorageImage(
            _imageSlot(shader, name),
            _imageView(i, array: (info.storage[name] ?? '').contains('Array')),
          );
        case final S2InlineBuffer b when b.format != null:
          pass.bindTexelBuffer(
            _texelSlot(shader, name),
            _inline(b.bytes),
            s2PixelFormat(b.format!),
          );
        case final S2InlineBuffer b:
          pass.bindStorageBuffer(_bufferSlot(shader, name), _inline(b.bytes));
        case final S2BufferRef r when r.format != null:
          pass.bindTexelBuffer(
            _texelSlot(shader, name),
            _bufferView(r),
            s2PixelFormat(r.format!),
          );
        case final S2BufferRef r:
          pass.bindStorageBuffer(_bufferSlot(shader, name), _bufferView(r));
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
