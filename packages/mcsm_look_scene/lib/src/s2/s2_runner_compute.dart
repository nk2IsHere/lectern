part of 's2_frame_runner.dart';

/// The runner's compute passes: a translated compute shader bound as the
/// exe binds its own, dispatched directly or from GPU-written arguments.
extension _RunnerCompute on S2FrameRunner {
  /// Records [c] into [into] when given (a pass the dispatches before it
  /// opened, nothing recorded since), else into a new compute pass; returns
  /// the pass. A barrier follows every dispatch, so later ones see its
  /// writes as they would from a pass of their own.
  gpu.ComputePass _dispatch(
    gpu.CommandBuffer cb,
    S2DispatchPlan c,
    S2UniformRing host, [
    gpu.ComputePass? into,
  ]) {
    final shader = assets.shader(c.shader);
    final info = assets.index.shaders[c.shader]!;
    final pipeline = _computePipelines[c.shader] ??= () {
      final sw = Stopwatch()..start();
      final p = gpu.gpuContext.createComputePipeline(shader);
      _pipelineMs += sw.elapsedMicroseconds / 1000;
      return p;
    }();
    final pass = (into ?? cb.createComputePass())..bindPipeline(pipeline);
    final res = c.resources;
    final slots = _slotsOf(shader, info);
    for (var i = 0; i < info.blocks.length; i++) {
      final b = info.blocks[i];
      pass.bindUniform(
        slots.uniforms[i] ??= _uniformSlot(shader, b.name),
        _uniform(host, res.blocks[b.name], b.rows * 16),
      );
    }
    for (var i = 0; i < info.textures.length; i++) {
      final t = info.textures[i];
      final ref = res.textures[t.name];
      if (t.type == 'textureBuffer' || t.type == 'utextureBuffer') {
        final (view, format) = switch (ref) {
          final S2BufferTexture b => (
            _frameInline((c.name, t.name), b.bytes),
            b.format,
          ),
          final S2BufferTextureRef r => (
            _bufferView(r.ref),
            r.ref.format ?? 'R32G32B32A32_FLOAT',
          ),
          _ => (_inline(_zeroTexel), 'R32G32B32A32_FLOAT'),
        };
        pass.bindTexelBuffer(
          slots.textures[i] ??= _texelSlot(shader, t.name),
          view,
          s2PixelFormat(format),
        );
        continue;
      }
      pass.bindSeparateTexture(
        slots.textures[i] ??= _textureSlot(shader, t.name),
        _texture(ref, t.type),
      );
    }
    for (var i = 0; i < info.samplers.length; i++) {
      final (slot, comparison) = info.samplers[i];
      final s =
          res.samplers[slot] ??
          (comparison ? s2DefaultCompareSampler : s2DefaultSampler);
      pass.bindSeparateSampler(
        slots.samplers[i] ??= _samplerSlot(shader, slot),
        _sampler(s),
      );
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
    return pass;
  }
}
