import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_render/mcsm_render.dart';
import 'package:vector_math/vector_math.dart';

import 's2_assets.dart';
import 's2_gpu_state.dart';
import 's2_uniform_ring.dart';

part 's2_runner_compute.dart';
part 's2_runner_pulled.dart';
part 's2_runner_record.dart';
part 's2_runner_slots.dart';
part 's2_runner_srgb.dart';
part 's2_runner_stencil.dart';
part 's2_runner_stores.dart';
part 's2_runner_resources.dart';

/// The slice's empty pixel shader, for depth-only draws (Direct3D's draws
/// without a pixel shader; tools/mcsm slice_shaders.dart).
const s2NullPixel = 'mcsm/null.frag';

/// The slice's pixel shader for the depth-only draws of a depth-clamped
/// vertex stage: Direct3D's depth clamp per pixel, which the engine lacks
/// (tools/mcsm slice_shaders.dart; formats/s2/lighting.md "The key light's
/// cascades"). A slice cut before it draws them with [s2NullPixel].
const s2DepthClampPixel = 'mcsm/depth_clamp.frag';

/// Runs an [S2FramePlan] on the GPU: creates its targets, then each pass in
/// order with the translated shaders bound as the exe binds its own
/// (constant buffers by block, textures and samplers apart, texel buffers),
/// on one command buffer.
class S2FrameRunner {
  S2FrameRunner(this.assets);

  final S2Assets assets;

  /// Problems worth a log line.
  void Function(String)? warn;

  /// Draws skipped so far, each named once.
  final _failedDraws = <String>{};
  final _failed = <String>{};

  /// Whether every attachment is written back, for reading targets after
  /// a frame (the replay bench's `ours`); else a frame's last use of its
  /// scene and back-buffer depth stores nothing (s2_runner_stores.dart).
  bool keepStores = false;

  /// Our renderer's cooked data: when set, the G-buffer pass draws what it
  /// can in pulled form (s2_runner_pulled.dart).
  S2Pulled? pulled;

  /// Each pulled pass's frame (s2_runner_pulled.dart).
  final _pulledFrames = <String, _PulledFrame>{};

  /// Prints each draw as it is recorded (`MCSM_S2_TRACE=1`).
  static final trace = Platform.environment['MCSM_S2_TRACE'] == '1';
  final targets = <String, gpu.Texture>{};
  final _specs = <String, S2TargetSpec>{};
  final _pipelines = <Object, gpu.RenderPipeline>{};

  /// An inline geometry's register map as its pipeline key names it, per
  /// map object (the post draws share a few).
  final _registersKey = Expando<String>('S2 inline registers');
  final _constants = <String, gpu.Texture>{};
  final _views = <String, gpu.Texture>{};
  final _srgbTwins = <String, gpu.Texture>{};

  /// Targets whose sRGB twin holds newer bytes than the target, and whose
  /// target holds newer bytes than the twin (s2_runner_srgb.dart).
  final _baseStale = <String>{}, _twinStale = <String>{};

  /// The pass number at which a pass's sRGB check last looked at each
  /// target through an sRGB view and as stored.
  final _srgbSeenTwin = <String, int>{}, _srgbSeenBase = <String, int>{};
  int _srgbPass = 0;
  final _slots = Expando<Map<String, Object>>('S2 shader slots');
  final _fileTextures = Expando<gpu.Texture>('S2 file textures');
  final _packed = Expando<Map<Object, (gpu.VertexLayout, Uint8List)>>(
    'S2 packed inline vertices',
  );
  final _samplers = <String, gpu.McsmSampler>{};
  final _samplerObjects = Expando<gpu.McsmSampler>('S2 samplers by state');
  final _constantObjects = Expando<Map<String, gpu.Texture>>(
    'S2 constant textures by texel object',
  );

  /// Each depth target's stencil copy, what its stencil can hold, and the
  /// copy's draws by value (s2_runner_stencil.dart).
  final _stencilCopies = <String, gpu.Texture>{};
  final _stencilValues = <String, S2StencilValues>{};
  final _stencilDraws = <int, S2DrawPlan>{};

  /// The constant textures standing in for an unreadable or missing input,
  /// by kind and shader type.
  final _standIns = <String, gpu.Texture>{};
  final _shaderSlots = Expando<_ShaderSlots>('S2 shader slots by interface');

  /// Bumped whenever a texture a draw's input resolves to may change (a
  /// target made again, a twin or stencil copy made): the stages' resolved
  /// textures (_StageInputs.resolved) hold until then.
  int _texGen = 0;

  /// The constant blocks bound in recent runs with their place in the
  /// uniform ring of the run that last wrote them, by block identity and
  /// size.
  final _uniformViews = HashMap<Uint8List, _UniformView>.identity();

  /// The frame being recorded's role blocks (S2FramePlan.frameBlocks).
  Map<Uint8List, Uint8List> _frameBlocks = const {};

  /// Each frame role's view in the run that last bound it, by its block.
  final _roleViews = HashMap<Uint8List, _RoleView>.identity();

  /// Whether the plans' byte blocks never change once made (plans read
  /// through the plan codec, whose blocks are its own copies): a block
  /// bound in two runs in a row is then written once into the block store
  /// and bound from there after (s2_runner_slots.dart _uniform). A plan the
  /// builder hands over directly may change a block in place between
  /// frames, so its blocks are written to the ring each frame.
  bool get keepBlocks => _store != null;
  set keepBlocks(bool on) {
    if (on == keepBlocks) return;
    _store = on ? S2BlockStore() : null;
  }

  S2BlockStore? _store;
  gpu.DeviceBuffer? _srgbStaging;
  S2UniformRing? _host;

  /// Every shader id [plan] uses that a draw recorded before (its shards
  /// loaded then, and they stay) does not.
  Set<String> shadersOf(S2FramePlan plan) => {
    for (final p in plan.passes)
      ...switch (p) {
        final S2RenderPassPlan r => [
          for (final d in r.draws)
            if (_cacheOf(d).setup == null) ...[
              d.vertex,
              d.pixel ?? _depthOnly(d),
            ],
        ],
        final S2DispatchPlan c => [c.shader],
      },
    ..._stencilCopyShaders,
  };

  void _ensureTargets(S2FramePlan plan) {
    for (final MapEntry(key: name, value: s) in plan.targets.entries) {
      final had = _specs[name];
      if (had != null &&
          had.width == s.width &&
          had.height == s.height &&
          had.format == s.format &&
          had.layers == s.layers &&
          had.mips == s.mips &&
          had.samples == s.samples &&
          had.storage == s.storage &&
          had.volume == s.volume) {
        continue;
      }
      final f = s2PixelFormat(s.format);
      try {
        targets[name] = _create(s, f);
      } catch (e) {
        throw StateError(
          'target $name (${s.width}x${s.height} ${s.format}, ${s.layers} '
          'layers, ${s.mips} mips, ${s.samples} samples'
          '${s.storage ? ', storage' : ''}${s.volume ? ', 3D' : ''}): $e',
        );
      }
      _specs[name] = s;
      _views.removeWhere((k, _) => k.startsWith('$name|'));
      _texGen++;
    }
  }

  gpu.Texture _create(S2TargetSpec s, gpu.PixelFormat f) =>
      gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        s.width,
        s.height,
        format: f,
        sampleCount: s.samples,
        textureType: s.samples > 1
            ? gpu.TextureType.texture2DMultisample
            : s.volume
            ? gpu.TextureType.texture3D
            : (s.layers > 1 ? gpu.TextureType.texture2DArray : null),
        layers: s.volume ? 1 : s.layers,
        depth: s.volume ? s.layers : 1,
        mipLevelCount: s.mips,
        enableShaderWriteUsage: s.storage,
        // A 3D texture is only written by compute (the light grid).
        enableRenderTargetUsage: !s.volume,
      );

  final _buffers = <String, List<gpu.DeviceBuffer>>{};

  /// Bumped whenever a plan buffer is made again: views of the buffers
  /// kept with a draw (_DrawFixed.streamViews) hold until then.
  int _bufferGen = 0;
  final _bufferSizes = <String, int>{};
  var _frame = 0;

  /// This frame's copy of each plan buffer: three in turn, so the CPU fills
  /// one while earlier frames' GPU work may still read the others.
  final _current = <String, gpu.DeviceBuffer>{};

  void _ensureBuffers(S2FramePlan plan) {
    _frame = (_frame + 1) % 3;
    for (final MapEntry(key: name, value: spec) in plan.buffers.entries) {
      if (_bufferSizes[name] != spec.size) {
        _bufferGen++;
        _buffers[name] = [
          for (var i = 0; i < 3; i++)
            gpu.gpuContext.createDeviceBuffer(
              gpu.StorageMode.hostVisible,
              spec.size,
            ),
        ];
        _bufferSizes[name] = spec.size;
      }
      final b = _current[name] = _buffers[name]![_frame];
      if (spec.initial case final bytes?) {
        b.overwrite(ByteData.sublistView(bytes));
      }
    }
  }

  gpu.BufferView _bufferView(S2BufferRef r) {
    final b = _current[r.buffer] ?? (throw StateError('no buffer ${r.buffer}'));
    return gpu.BufferView(
      b,
      offsetInBytes: r.offset,
      lengthInBytes: r.size ?? b.sizeInBytes - r.offset,
    );
  }

  gpu.VertexLayout _withStreams(
    gpu.VertexLayout base,
    S2Shader shader,
    S2MeshGeometry g,
  ) => gpu.VertexLayout(
    buffers: [
      ...base.buffers,
      for (final MapEntry(key: register, value: (_, stride, format))
          in g.streams.entries)
        gpu.VertexBuffer(
          strideInBytes: stride,
          attributes: [
            for (final a in shader.attributes)
              if (a.register == register)
                gpu.VertexAttribute(
                  name: a.name,
                  format: s2StreamFormat(format),
                ),
          ],
        ),
    ],
  );

  /// The presentation copies [run] made of its `present` target, in turn,
  /// so a picture on screen is never the one the next frame draws into.
  final _presented = <gpu.Texture>[];
  int _presentTurn = 0;

  /// The last finished frame's copy of its `present` target.
  gpu.Texture? presented;

  /// The last frame's CPU time recording its commands, and the time from
  /// its submission to the GPU's completion (ms; profiles).
  double lastRecordMs = 0, lastGpuMs = 0;

  /// The last frame's GPU time of its own (ms; profiles): from its
  /// submission or the previous frame's completion, whichever is later, to
  /// its completion. Submission to completion counts the wait behind the
  /// frame before it too, which with two frames on the GPU is most of it.
  double lastGpuOwnMs = 0;
  final _gpuClock = Stopwatch()..start();
  int _lastDoneUs = 0;

  /// The last frame's CPU time loading assets (shards included) and
  /// creating pipelines (ms; profiles): the first-use work in its record.
  double lastLoadMs = 0, lastPipelineMs = 0;

  /// The last frame's record split: targets and buffers, render passes,
  /// dispatches (ms; profiles).
  double lastSetupMs = 0, lastRenderMs = 0, lastComputeMs = 0;
  int lastDraws = 0, lastDispatches = 0;
  double _pipelineMs = 0;

  /// CPU time making vertex layouts (padded stream copies included), and
  /// in pipeline creations that failed and were retried (ms; profiles).
  double _layoutMs = 0, _failedPipelineMs = 0;
  final _clock = Stopwatch()..start();

  /// MCSM_S2_PASS_LOG: the last frame's GPU work in order, one encoder a
  /// line (render passes, dispatches, the sRGB copies, the present copy), to
  /// name a Metal System Trace's encoders.
  static final _passLogPath = Platform.environment['MCSM_S2_PASS_LOG'];
  List<String>? _passLog;

  /// Records [plan] and submits it; completes when the GPU is done. With
  /// [present], the frame ends by copying that target into the next of
  /// three presentation textures, [presented] once the GPU is done.
  Future<bool> run(S2FramePlan plan, {String? present}) async {
    final loadsBefore = assets.loadMs;
    _pipelineMs = 0;
    // A prepare for this frame, if any, runs after this point and sets it.
    lastPrepareMs = 0;
    await assets.loadShaders(shadersOf(plan));
    if (pulled case final p?) {
      await p.shaders.loadShaders({
        _pulledCull,
        for (final r in plan.passes.whereType<S2RenderPassPlan>())
          if (_pulledPasses.contains(r.name))
            for (final d in r.draws)
              for (final id in [d.vertex, d.pixel])
                if (id != null && p.shaders.index.shaders.containsKey(id)) id,
      });
    }
    final record = Stopwatch()..start();
    _ensureTargets(plan);
    _ensureBuffers(plan);
    final host = _host ??= S2UniformRing();
    host.reset();
    // Blocks the last runs bound and this one has not are forgotten now
    // and then (the map keeps each block's views from run to run).
    if (_runs % 64 == 0) {
      _uniformViews.removeWhere((_, v) => v.run < _runs - 2);
    }
    _frameBlocks = plan.frameBlocks;
    _runs++;
    final cb = gpu.gpuContext.createCommandBuffer();
    _passLog = _passLogPath == null ? null : [];
    final setup = record.elapsedMicroseconds;
    var computeUs = 0;
    // Consecutive dispatches share one compute pass (an encoder each cost
    // more than the dispatch), until anything else is recorded.
    gpu.ComputePass? compute;
    var draws = 0, dispatches = 0;
    final unstored = _depthUnstored(plan);
    for (final p in plan.passes) {
      switch (p) {
        case final S2RenderPassPlan r:
          compute = null;
          draws += r.draws.length;
          _render(cb, r, host, store: !unstored.contains(r));
        case final S2DispatchPlan c:
          final at = record.elapsedMicroseconds;
          if (trace) warn?.call('s2 dispatch ${c.name} ${c.shader}');
          final copies = _copies;
          _srgbCompute(cb, c);
          _stencilCompute(cb, c, host);
          if (_copies != copies) compute = null;
          compute = _dispatch(cb, c, host, compute);
          dispatches++;
          _passLog?.add('compute ${c.name}');
          computeUs += record.elapsedMicroseconds - at;
      }
    }
    lastDraws = draws;
    lastDispatches = dispatches;
    lastSetupMs = setup / 1000;
    lastComputeMs = computeUs / 1000;
    lastRenderMs = (record.elapsedMicroseconds - setup - computeUs) / 1000;
    gpu.Texture? copy;
    final t = present == null ? null : targets[present];
    if (t != null) {
      copy = _presentCopy(t);
      // FinalResolve draws through an sRGB view: its bytes go from the
      // twin into the presentation copy, not back into the target first
      // (a read of the target, readTarget or a later pass, still brings
      // it up to date).
      if (_baseStale.contains(present)) {
        _copyBytes(cb, _twin(present!), copy);
      } else {
        cb.copyTextureToTexture(
          gpu.TextureRegion(t),
          gpu.TextureDestinationRegion(copy),
        );
      }
    }
    if (_passLog case final log?) {
      if (t != null) log.add('blit present');
      File(_passLogPath!).writeAsStringSync('${log.join('\n')}\n');
    }
    final done = Completer<bool>();
    lastRecordMs = record.elapsedMicroseconds / 1000;
    lastLoadMs = assets.loadMs - loadsBefore;
    lastPipelineMs = _pipelineMs;
    // The frame's constant blocks, written once.
    host.flush();
    _store?.flush();
    final submitted = _gpuClock.elapsedMicroseconds;
    cb.submit(
      completionCallback: (ok) {
        final now = _gpuClock.elapsedMicroseconds;
        lastGpuMs = (now - submitted) / 1000;
        final from = submitted > _lastDoneUs ? submitted : _lastDoneUs;
        lastGpuOwnMs = (now - from) / 1000;
        _lastDoneUs = now;
        if (ok && copy != null) presented = copy;
        done.complete(ok);
      },
    );
    return done.future;
  }

  /// The CPU time of the [prepare] that came with the last frame (ms;
  /// profiles), and of its asset loads (shards, meshes, textures) and
  /// pipeline creation.
  double lastPrepareMs = 0, lastPrepareLoadMs = 0, lastPreparePipelineMs = 0;

  /// The last [prepare]'s vertex layouts, failed pipeline creations and
  /// texture creation (ms; profiles).
  double lastPrepareLayoutMs = 0,
      lastPrepareFailedMs = 0,
      lastPrepareTextureMs = 0;

  /// The last [prepare]'s draws left to their frame (a draw the slice
  /// can't feed).
  int lastPrepareErrors = 0;

  /// Makes ready what [draws] need before a frame records them: their
  /// shaders' shards, pipelines, meshes and slice textures (the builder's
  /// potential draws, S2FrameBuilder.potentialDraws), so the frame that
  /// first records one (a cut) does not stall on them. A draw the slice
  /// can't feed is left to the frame, which names the problem.
  Future<void> prepare(List<S2DrawPlan> draws) async {
    if (draws.isEmpty) {
      lastPrepareMs = lastPrepareLoadMs = lastPreparePipelineMs = 0;
      lastPrepareLayoutMs = lastPrepareFailedMs = lastPrepareTextureMs = 0;
      lastPrepareErrors = 0;
      return;
    }
    final sw = Stopwatch()..start();
    final loads0 = assets.loadMs;
    await assets.loadShaders({
      for (final d in draws)
        if (_bundled(d)) ...[d.vertex, d.pixel ?? _depthOnly(d)],
    });
    final pipelines0 = _pipelineMs;
    final layouts0 = _layoutMs, failed0 = _failedPipelineMs;
    var textureUs = 0, errors = 0;
    for (final d in draws) {
      final (us, ok) = _prepareOne(d, sw);
      textureUs += us;
      if (!ok) errors++;
    }
    lastPrepareErrors = errors;
    lastPrepareMs = sw.elapsedMicroseconds / 1000;
    lastPrepareLoadMs = assets.loadMs - loads0;
    lastPreparePipelineMs = _pipelineMs - pipelines0;
    lastPrepareLayoutMs = _layoutMs - layouts0;
    lastPrepareFailedMs = _failedPipelineMs - failed0;
    lastPrepareTextureMs = textureUs / 1000;
  }

  bool _bundled(S2DrawPlan d) {
    bool bundled(String id) => assets.index.shaders[id]?.shard != null;
    return bundled(d.vertex) && bundled(d.pixel ?? _depthOnly(d));
  }

  /// Makes [d]'s pipeline, mesh and slice textures ready (its shards
  /// loaded); the texture time ([sw]'s microseconds) and whether the slice
  /// could feed it.
  (int, bool) _prepareOne(S2DrawPlan d, Stopwatch sw) {
    if (!_bundled(d)) return (0, true);
    try {
      final vs = assets.shader(d.vertex);
      final fs = d.pixel == null ? null : assets.shader(d.pixel!);
      _drawWith(null, d, _host ??= S2UniformRing(), vs, fs, d.geometry);
      final at = sw.elapsedMicroseconds;
      for (final (id, res) in [
        (d.vertex, d.vertexResources),
        (d.pixel, d.pixelResources),
      ]) {
        if (id == null) continue;
        for (final t in assets.index.shaders[id]!.textures) {
          if (res.textures[t.name] case final S2FileTexture f) {
            _texture(f, t.type);
          }
        }
      }
      return (sw.elapsedMicroseconds - at, true);
    } on StateError {
      return (0, false);
    } on Exception {
      return (0, false);
    }
  }

  /// [prepare] of the first of [draws] until [budgetMs] has passed (at
  /// least one): a scene added in the background is made ready a little
  /// each frame. Returns how many it took.
  Future<int> prepareSome(List<S2DrawPlan> draws, double budgetMs) async {
    final sw = Stopwatch()..start();
    var n = 0;
    while (n < draws.length) {
      final d = draws[n++];
      if (_bundled(d)) {
        await assets.loadShaders([d.vertex, d.pixel ?? _depthOnly(d)]);
      }
      _prepareOne(d, sw);
      if (sw.elapsedMicroseconds >= budgetMs * 1000) break;
    }
    return n;
  }

  gpu.Texture _presentCopy(gpu.Texture t) {
    final k = _presentTurn++ % 3;
    if (k < _presented.length) {
      final had = _presented[k];
      if (had.width == t.width && had.height == t.height) return had;
    }
    final copy = gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      t.width,
      t.height,
      format: t.format,
      enableRenderTargetUsage: true,
      enableShaderReadUsage: true,
    );
    if (k < _presented.length) {
      _presented[k] = copy;
    } else {
      _presented.add(copy);
    }
    return copy;
  }

  void _render(
    gpu.CommandBuffer cb,
    S2RenderPassPlan r,
    S2UniformRing host, {
    bool store = true,
  }) {
    _srgbBefore(cb, r);
    _passLog?.add('render ${r.name} ${r.draws.length}');
    final colors = [
      for (final c in r.colors)
        gpu.ColorAttachment(
          texture: _colorTexture(c),
          mipLevel: c.mip,
          slice: c.layer,
          loadAction: c.clear != null
              ? gpu.LoadAction.clear
              : gpu.LoadAction.load,
          clearValue: c.clear == null
              ? null
              : Vector4(c.clear![0], c.clear![1], c.clear![2], c.clear![3]),
        ),
    ];
    // The exe keeps its depth target bound through passes that never test
    // it (post passes read it as a texture meanwhile); Metal's tiles make a
    // texture read while it is also an attachment undefined, so such a pass
    // gets no depth attachment.
    // A pass that clears its depth keeps it: a shadow map's face with no
    // casters is only that clear.
    final d =
        r.draws.any(
              (x) =>
                  x.state.depthTest ||
                  x.state.depthWrite ||
                  x.state.stencil != null,
            ) ||
            r.depth?.clearDepth != null ||
            r.depth?.clearStencil != null
        ? r.depth
        : null;
    // Nothing to bind (no colour, no depth to clear or test): the engine
    // can't begin such a pass, and it would draw nothing.
    if (colors.isEmpty && d == null) {
      _srgbAfter(cb, r);
      return;
    }
    // A pulled pass's rows and culling go before the pass begins.
    final prepared = pulled != null && _pulledPasses.contains(r.name)
        ? _pulledPrepare(cb, r.name, r.draws, host)
        : null;
    final pass = cb.createRenderPass(
      gpu.RenderTarget(
        colorAttachments: colors,
        depthStencilAttachment: d == null
            ? null
            : gpu.DepthStencilAttachment(
                texture: targets[d.target]!,
                mipLevel: d.mip,
                slice: d.layer,
                depthLoadAction: d.clearDepth != null
                    ? gpu.LoadAction.clear
                    : gpu.LoadAction.load,
                depthStoreAction: store
                    ? gpu.StoreAction.store
                    : gpu.StoreAction.dontCare,
                depthClearValue: d.clearDepth ?? 0,
                stencilLoadAction: d.clearStencil != null
                    ? gpu.LoadAction.clear
                    : gpu.LoadAction.load,
                stencilStoreAction: store
                    ? gpu.StoreAction.store
                    : gpu.StoreAction.dontCare,
                stencilClearValue: d.clearStencil ?? 0,
              ),
      ),
    );
    var state = _PassState();
    final stencil = d == null ? null : _stencilWrites(d);
    var draws = r.draws;
    final pulledPass = prepared != null;
    if (prepared != null) {
      // The stencil copy follows every draw of the pass, pulled or not.
      for (final draw in draws) {
        stencil?.write(draw);
      }
      _pulledRecord(pass, prepared, host);
      draws = prepared.rest;
      // The pulled draws left the pass's bindings and state unknown.
      pass.clearBindings();
      state = _PassState();
    }
    for (final draw in draws) {
      if (!pulledPass) stencil?.write(draw);
      if (trace) {
        warn?.call('s2 draw ${draw.label} ${draw.vertex} ${draw.pixel}');
      }
      try {
        _draw(pass, draw, host, state);
      } on StateError catch (e) {
        // A draw the slice can't feed (a missing shader input or resource)
        // drops out, named once, and the rest of the frame still draws.
        if (_failedDraws.add('${draw.label}: ${e.message}')) {
          warn?.call('s2 draw skipped: ${draw.label}: ${e.message}');
        }
      }
    }
    _srgbAfter(cb, r);
  }

  /// The pixel stage of depth-only draw [d]: the depth-clamp one when its
  /// vertex stage asks for it and the slice has it, else the empty one.
  String _depthOnly(S2DrawPlan d) =>
      (assets.index.shaders[d.vertex]?.depthClamp ?? false) &&
          assets.index.shaders.containsKey(s2DepthClampPixel)
      ? s2DepthClampPixel
      : s2NullPixel;

  void _draw(
    gpu.RenderPass pass,
    S2DrawPlan d,
    S2UniformRing host,
    _PassState state,
  ) {
    // A draw recorded before (the builder keeps a still batch's draw, and
    // the codec reads it back as the same object) keeps its shaders,
    // pipeline and vertex buffers.
    if (_cacheOf(d).setup case final s?) {
      return _record(pass, d, host, s, state);
    }
    final vs = assets.shader(d.vertex);
    final fs = d.pixel == null ? null : assets.shader(d.pixel!);
    final g = d.geometry;
    return _drawWith(pass, d, host, vs, fs, g, state);
  }

  /// Records [d] into [pass]; with no pass, only makes its pipeline and
  /// vertex buffers ([prepare]).
  void _drawWith(
    gpu.RenderPass? pass,
    S2DrawPlan d,
    S2UniformRing host,
    gpu.Shader vs,
    gpu.Shader? fs,
    S2Geometry g, [
    _PassState? state,
  ]) {
    gpu.VertexLayout layout;
    List<gpu.DeviceBuffer> slots = const [];
    S2GpuMesh? mesh;
    Uint8List? inlineVertices;
    // The pipeline's key: the shaders and what feeds the vertex stage (the
    // mesh and the registers fed from frame buffers, or the inline layout).
    final Object key;
    if (g is S2MeshGeometry) {
      mesh = assets.mesh(g.mesh);
      final info = assets.index.shaders[d.vertex]!;
      final at = _clock.elapsedMicroseconds;
      (layout, slots) = mesh.layoutFor(d.vertex, info, skip: g.streams.keys);
      final streams = g.streams.isEmpty ? '' : g.streams.keys.join(',');
      key = (d.vertex, d.pixel, g.mesh, streams);
      if (g.streams.isNotEmpty && !_pipelines.containsKey(key)) {
        layout = _withStreams(layout, info, g);
      }
      _layoutMs += (_clock.elapsedMicroseconds - at) / 1000;
    } else if (g is S2InlineGeometry) {
      final dropped = assets.droppedInputs[d.vertex] ?? const <String>{};
      final registers = _registersKey[g.registers] ??= g.registers.entries
          .map((e) => '${e.key}=${e.value}')
          .join(',');
      // The same vertices (the screen quad) repack once per shader, so their
      // device buffer is made once too.
      final Uint8List packed;
      (layout, packed) =
          (_packed[g.bytes] ??= {})[(
            d.vertex,
            dropped.length,
            g.stride,
            registers,
          )] ??= _inlinePacked(
            assets.index.shaders[d.vertex]!,
            g,
            dropped,
          );
      inlineVertices = packed;
      key = (d.vertex, d.pixel, g.stride, registers);
    } else {
      layout = const gpu.VertexLayout(buffers: []);
      key = (d.vertex, d.pixel);
    }
    gpu.RenderPipeline pipeline;
    final tried = _clock.elapsedMicroseconds;
    try {
      pipeline = _pipelines[key] ??= () {
        final sw = Stopwatch()..start();
        final p = gpu.gpuContext.createRenderPipeline(
          vs,
          fs ?? assets.shader(_depthOnly(d)),
          vertexLayout: layout,
        );
        _pipelineMs += sw.elapsedMicroseconds / 1000;
        return p;
      }();
    } on Exception catch (e) {
      _failedPipelineMs += (_clock.elapsedMicroseconds - tried) / 1000;
      // An input the translation declares but the compiled stage dropped
      // (unread, so spirv-opt removed it): leave it out of the layout.
      final m = RegExp(
        r"VertexAttribute name '(\w+)' does not match",
      ).firstMatch('$e');
      if (m == null) rethrow;
      if (!assets.dropInput(d.vertex, m[1]!)) rethrow;
      _drawWith(pass, d, host, vs, fs, g, state);
      return;
    }
    if (pass == null || state == null) return;
    final setup = _cacheOf(d).setup = (
      vs: vs,
      fs: fs,
      pipeline: pipeline,
      mesh: mesh,
      slots: slots,
      inlineVertices: inlineVertices,
    );
    _record(pass, d, host, setup, state);
  }

  /// Binds [res] to [shader]'s interface; [bound] holds what this pass
  /// bound last to each of its blocks, textures and samplers (in that
  /// order), which is not sent again.
  void _bind(
    gpu.RenderPass pass,
    gpu.Shader shader,
    String id,
    S2Resources res,
    S2UniformRing host,
    _Bound bound,
  ) {
    var c = res.runnerState;
    if (c is! _StageInputs ||
        !identical(c.runner, this) ||
        !(identical(c.id, id) || c.id == id)) {
      c = _StageInputs(this, id, assets.index.shaders[id]!, res);
      res.runnerState = c;
    }
    final info = c.info;
    var slots = c.slots;
    if (slots == null || !identical(slots.shader, shader)) {
      slots = c.slots = _slotsOf(shader, info);
    }
    // The stage's textures as this runner resolves them, again only when
    // a target, twin or stencil copy is made since (_texGen).
    final resolved = c.resolved;
    final fresh = c.gen == _texGen;
    final last = bound.of(info);
    final blocks = c.blocks.length, textures = c.textures.length;
    for (var i = 0; i < blocks; i++) {
      // The declared rows only: the exe's buffers may be longer.
      final view = _stageUniform(host, c, i);
      if (identical(last[i], view)) continue;
      pass.bindUniform(
        slots.uniforms[i] ??= _uniformSlot(shader, info.blocks[i].name),
        view,
      );
      last[i] = view;
    }
    for (var i = 0; i < textures; i++) {
      final t = info.textures[i];
      final ref = c.textures[i];
      if (c.texel[i]) {
        final (view, format) = switch (ref) {
          final S2BufferTexture b => (
            _inline(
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
        final had = last[blocks + i];
        if (had is _TexelBound &&
            identical(had.buffer, view.buffer) &&
            had.offset == view.offsetInBytes &&
            had.length == view.lengthInBytes &&
            had.format == format) {
          continue;
        }
        pass.bindTexelBuffer(
          slots.textures[i] ??= _texelSlot(shader, t.name),
          view,
          _formatOf(format),
        );
        last[blocks + i] = _TexelBound(
          view.buffer,
          view.offsetInBytes,
          view.lengthInBytes,
          format,
        );
        continue;
      }
      final texture = fresh
          ? resolved[i]!
          : resolved[i] = _texture(ref, t.type);
      if (identical(last[blocks + i], texture)) continue;
      pass.bindSeparateTexture(
        slots.textures[i] ??= _textureSlot(shader, t.name),
        texture,
      );
      last[blocks + i] = texture;
    }
    c.gen = _texGen;
    for (var i = 0; i < c.samplers.length; i++) {
      final sampler = c.samplers[i];
      if (identical(last[blocks + textures + i], sampler)) continue;
      pass.bindSeparateSampler(
        slots.samplers[i] ??= _samplerSlot(shader, info.samplers[i].$1),
        sampler,
      );
      last[blocks + textures + i] = sampler;
    }
  }

  final _computePipelines = <String, gpu.ComputePipeline>{};
  final _computeSetups = <String, _ComputeSetup>{};

  /// What the open compute pass's dispatches read and wrote since its last
  /// barrier (s2_runner_compute.dart).
  final _sinceBarrier = _Access();

  /// What this runner keeps with draw [d] (S2DrawPlan.runnerState).
  _DrawCache _cacheOf(S2DrawPlan d) {
    final c = d.runnerState;
    if (c is _DrawCache && identical(c.runner, this)) return c;
    final made = _DrawCache(this);
    d.runnerState = made;
    return made;
  }

  final _inlineBuffers = Expando<gpu.DeviceBuffer>('S2 inline buffer');
  final _vertexBuffers = Expando<gpu.DeviceBuffer>('S2 inline vertices');

  /// The run in which a draw's inline bytes were first bound
  /// (s2_runner_resources.dart _drawBytes).
  final _firstRun = Expando<int>('S2 inline bytes first run');

  /// Each dispatch input's per-frame buffers (_frameInline), and the runs
  /// recorded so far (which run bound one last).
  final _inlineSlots = <String, Map<String, _InlineSlot>>{};
  int _runs = 0;

  /// Copies recorded so far (s2_runner_srgb.dart): a dispatch after one
  /// opens a compute pass of its own.
  int _copies = 0;
}

/// What a runner keeps with a draw: its setup once recorded, the
/// sRGB-capable target textures it reads (s2_runner_srgb.dart).
final class _DrawCache {
  _DrawCache(this.runner);
  final S2FrameRunner runner;
  _DrawSetup? setup;
  List<S2TargetTexture>? targets;

  /// The targets it samples, by name (s2_runner_stores.dart).
  List<String>? reads;

  /// The runner's _texGen when [targets] was found (its sRGB-capable
  /// target textures).
  int targetsGen = -1;

  /// Its state and geometry as the engine binds them (s2_runner_record.dart).
  _DrawFixed? fixed;
}

/// A recorded draw's shaders, pipeline and vertex sources: functions of
/// its shaders and geometry alone once its pipeline is made.
typedef _DrawSetup = ({
  gpu.Shader vs,
  gpu.Shader? fs,
  gpu.RenderPipeline pipeline,
  S2GpuMesh? mesh,
  List<gpu.DeviceBuffer> slots,
  Uint8List? inlineVertices,
});

/// A draw stage's inputs in its shader's interface order: its blocks with
/// the bytes each binds, its textures (and which are texel buffers) and
/// its sampler objects, found once by name. A plan's resources are not
/// changed once made, and the runner's sampler for a state is always the
/// same object, so a kept draw binds from these without a name lookup.
final class _StageInputs {
  _StageInputs(this.runner, this.id, this.info, S2Resources res)
    : blocks = [for (final b in info.blocks) res.blocks[b.name]],
      bytes = [for (final b in info.blocks) b.rows * 16],
      textures = [for (final t in info.textures) res.textures[t.name]],
      texel = [
        for (final t in info.textures)
          t.type == 'textureBuffer' || t.type == 'utextureBuffer',
      ],
      samplers = [
        for (final (slot, comparison) in info.samplers)
          runner._sampler(
            res.samplers[slot] ??
                (comparison ? s2DefaultCompareSampler : s2DefaultSampler),
          ),
      ];
  final S2FrameRunner runner;
  final String id;
  final S2Shader info;

  /// The shader's slots, and its textures as resolved in [gen]
  /// (S2FrameRunner._texGen).
  _ShaderSlots? slots;
  late final resolved = List<gpu.Texture?>.filled(textures.length, null);
  int gen = -1;
  final List<Uint8List?> blocks;
  final List<int> bytes;

  /// Each block's entry among the runner's views (s2_runner_slots.dart
  /// _stageUniform), for blocks of bytes; and its role's view, for frame
  /// roles.
  late final entries = List<_UniformView?>.filled(blocks.length, null);
  late final roles = [
    for (final b in blocks)
      b != null && S2FrameRole.of(b) != null
          ? runner._roleViews[b] ??= _RoleView()
          : null,
  ];
  final List<S2TextureRef?> textures;
  final List<bool> texel;
  final List<gpu.McsmSampler> samplers;
}

/// A texel buffer a pass bound to a slot: its view and format.
final class _TexelBound {
  _TexelBound(this.buffer, this.offset, this.length, this.format);
  final gpu.DeviceBuffer buffer;
  final int offset, length;
  final String format;
}

/// The texel buffer an input the plan leaves out reads (zeros).
final _zeroTexel = Uint8List(16);
