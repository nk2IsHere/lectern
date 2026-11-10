part of 's2_frame_runner.dart';

/// The runner's compute passes: a translated compute shader bound as the
/// exe binds its own, dispatched directly or from GPU-written arguments.
extension _RunnerCompute on S2FrameRunner {
  /// Records [c] into [into] when given (a pass the dispatches before it
  /// opened, nothing recorded since), else into a new compute pass; returns
  /// the pass. The pass's dispatches may run together (Metal's concurrent
  /// compute encoder), so a barrier goes before a dispatch that reads or
  /// writes what one since the last barrier wrote, or writes what one read,
  /// and it sees their writes as it would from a pass of its own; the
  /// skinning's hundreds of dispatches, each writing its own mesh's buffer,
  /// run without one between them (a barrier after every dispatch kept the
  /// GPU to one small dispatch at a time). Passes see each other's writes
  /// as the encoders end.
  gpu.ComputePass _dispatch(
    gpu.CommandBuffer cb,
    S2DispatchPlan c,
    S2UniformRing host, [
    gpu.ComputePass? into,
  ]) {
    // The shader's lookups once per shader id (the skinning's hundreds of
    // dispatches a frame share one).
    final setup = _computeSetups[c.shader] ?? _computeSetupOf(c.shader);
    final shader = setup.shader, info = setup.info, slots = setup.slots;
    final pipeline = setup.pipeline;
    // A kept dispatch (the same object frame after frame) keeps its
    // inputs in its shader's order and its reads and writes.
    var state = c.runnerState;
    if (state is! _DispatchState ||
        !identical(state.runner, this) ||
        !identical(state.setup, setup)) {
      c.runnerState = state = _DispatchState(
        this,
        setup,
        c,
        _accessOf(c, info),
      );
    }
    final access = state.access;
    final pass = into ?? cb.createComputePass();
    if (into == null) {
      _sinceBarrier.clear();
    } else if (_sinceBarrier.conflicts(access)) {
      pass.barrier();
      _sinceBarrier.clear();
    }
    pass.bindPipeline(pipeline);
    for (var i = 0; i < state.blocks.length; i++) {
      pass.bindUniform(
        slots.uniforms[i] ??= _uniformSlot(shader, info.blocks[i].name),
        _uniform(host, state.blocks[i], state.sizes[i]),
      );
    }
    for (var i = 0; i < state.textures.length; i++) {
      final t = info.textures[i];
      final ref = state.textures[i];
      if (setup.texel[i]) {
        final (view, format) = switch (ref) {
          // A palette bound by role takes this frame's bytes for it.
          final S2BufferTexture b => (
            _frameInline(
              c.name,
              t.name,
              b.bytes.isEmpty ? _frameBlocks[b.bytes] ?? b.bytes : b.bytes,
            ),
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
          _formatOf(format),
        );
        continue;
      }
      pass.bindSeparateTexture(
        slots.textures[i] ??= _textureSlot(shader, t.name),
        _texture(ref, t.type),
      );
    }
    for (var i = 0; i < state.samplers.length; i++) {
      pass.bindSeparateSampler(
        slots.samplers[i] ??= _samplerSlot(shader, info.samplers[i].$1),
        state.samplers[i],
      );
    }
    for (final (name, ref) in state.storage) {
      switch (ref) {
        case final S2ImageRef i:
          pass.bindStorageImage(
            slots.images[name] ??= _imageSlot(shader, name),
            _imageView(
              i,
              array: setup.arrays[name] ??= (info.storage[name] ?? '').contains(
                'Array',
              ),
            ),
          );
        case final S2InlineBuffer b when b.format != null:
          pass.bindTexelBuffer(
            slots.texels[name] ??= _texelSlot(shader, name),
            _inline(b.bytes),
            _formatOf(b.format!),
          );
        case final S2InlineBuffer b:
          pass.bindStorageBuffer(
            slots.buffers[name] ??= _bufferSlot(shader, name),
            _inline(b.bytes),
          );
        case final S2BufferRef r when r.format != null:
          pass.bindTexelBuffer(
            slots.texels[name] ??= _texelSlot(shader, name),
            _bufferView(r),
            _formatOf(r.format!),
          );
        case final S2BufferRef r:
          pass.bindStorageBuffer(
            slots.buffers[name] ??= _bufferSlot(shader, name),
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
    _sinceBarrier.add(access);
    return pass;
  }

  /// [shader]'s lookups for its dispatches, made on its first (a closure
  /// at the call made a context for every dispatch).
  _ComputeSetup _computeSetupOf(String id) {
    final shader = assets.shader(id);
    final info = assets.index.shaders[id]!;
    final sw = Stopwatch()..start();
    final p = _computePipelines[id] ??= gpu.gpuContext.createComputePipeline(
      shader,
    );
    _pipelineMs += sw.elapsedMicroseconds / 1000;
    return _computeSetups[id] = _ComputeSetup(
      shader,
      info,
      p,
      _slotsOf(shader, info),
    );
  }

  /// What [c] reads and writes on the GPU: targets and frame buffers by
  /// name, inline storage by its bytes; a storage binding counts as written
  /// unless the shader declares it read-only. Textures and texel data the
  /// CPU fills (files, constants, inline texels) no dispatch writes.
  _Access _accessOf(S2DispatchPlan c, S2Shader info) {
    final a = _Access(this);
    for (final t in c.resources.textures.values) {
      switch (t) {
        case S2TargetTexture(:final target):
          a.reads.add(target);
        case S2BufferTextureRef(:final ref):
          a.reads.add(ref.buffer);
        default:
      }
    }
    if (c.indirect case final args?) a.reads.add(args.buffer);
    for (final MapEntry(key: name, value: ref) in c.resources.storage.entries) {
      final Object key = switch (ref) {
        S2ImageRef(:final target) => target,
        S2InlineBuffer(:final bytes) => bytes,
        S2BufferRef(:final buffer) => buffer,
      };
      (info.readonlyStorage.contains(name) ? a.reads : a.writes).add(key);
    }
    return a;
  }
}

/// A dispatch's GPU reads and writes ([_RunnerCompute._accessOf]), or a
/// pass's since its last barrier. Target and buffer names and inline bytes
/// (compared by identity) do not collide.
final class _Access {
  _Access([this.runner]);

  /// The runner whose dispatch this is (null: a pass's own).
  final S2FrameRunner? runner;
  final reads = <Object>{}, writes = <Object>{};

  void clear() {
    reads.clear();
    writes.clear();
  }

  /// Whether [next] must wait for these: it reads or writes what these
  /// wrote, or writes what these read.
  bool conflicts(_Access next) {
    for (final r in next.reads) {
      if (writes.contains(r)) return true;
    }
    for (final w in next.writes) {
      if (writes.contains(w) || reads.contains(w)) return true;
    }
    return false;
  }

  void add(_Access a) {
    reads.addAll(a.reads);
    writes.addAll(a.writes);
  }
}

/// What a runner keeps with a dispatch (S2DispatchPlan.runnerState): its
/// blocks with the bytes each binds, textures and sampler objects in its
/// shader's order, its storage inputs, found once by name, and its reads
/// and writes. A plan's resources are not changed once made.
final class _DispatchState {
  _DispatchState(this.runner, this.setup, S2DispatchPlan c, this.access)
    : blocks = [for (final b in setup.info.blocks) c.resources.blocks[b.name]],
      sizes = [for (final b in setup.info.blocks) b.rows * 16],
      textures = [
        for (final t in setup.info.textures) c.resources.textures[t.name],
      ],
      samplers = [
        for (final (slot, comparison) in setup.info.samplers)
          runner._sampler(
            c.resources.samplers[slot] ??
                (comparison ? s2DefaultCompareSampler : s2DefaultSampler),
          ),
      ],
      storage = [
        for (final MapEntry(:key, :value) in c.resources.storage.entries)
          (key, value),
      ];
  final S2FrameRunner runner;
  final _ComputeSetup setup;
  final _Access access;
  final List<Uint8List?> blocks;
  final List<int> sizes;
  final List<S2TextureRef?> textures;
  final List<gpu.McsmSampler> samplers;
  final List<(String, S2StorageRef)> storage;
}

/// A compute shader's lookups for its dispatches: the shader, its
/// interface, pipeline and slots, which of its textures are texel buffers
/// and which storage images arrays.
final class _ComputeSetup {
  _ComputeSetup(this.shader, this.info, this.pipeline, this.slots)
    : texel = [
        for (final t in info.textures)
          t.type == 'textureBuffer' || t.type == 'utextureBuffer',
      ];
  final gpu.Shader shader;
  final S2Shader info;
  final gpu.ComputePipeline pipeline;
  final _ShaderSlots slots;
  final List<bool> texel;
  final arrays = <String, bool>{};
}

/// A plan's format name as the engine's format, converted once per name.
gpu.PixelFormat _formatOf(String name) =>
    _formats[name] ??= s2PixelFormat(name);
final _formats = <String, gpu.PixelFormat>{};
