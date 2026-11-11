part of 's2_frame_runner.dart';

/// The slice's shaders for the stencil copies (tools/mcsm slice_shaders.dart).
const s2StencilCopyVertex = 'mcsm/stencil_copy.vert',
    s2StencilCopyPixel = 'mcsm/stencil_copy.frag';

/// Stencil reads. The exe reads a depth target's stencil through a uint
/// view (the depth reduction reads the G-buffer's: drawn pixels count,
/// key-lit ones mark the range the cascades fit; formats/s2/frame.md "How
/// the post passes bind"), which the engine can't make (the spec's engine
/// gaps). So before a dispatch reads one, the runner copies the stencil into
/// an R8G8_UINT texture, the value in .y as Direct3D's view of D32S8 has
/// it (a uint read gives the same values as from Direct3D's 32-bit view, at
/// a quarter of the bytes a full-window copy writes): one full-screen draw per value the stencil can hold, each testing for
/// its value and writing it. Which values it can hold follows from the
/// passes since the stencil's clear (S2StencilValues).
extension _RunnerStencil on S2FrameRunner {
  /// The copy's shaders when the slice has them (a slice cut before them
  /// reads a stand-in, s2_runner_resources.dart).
  List<String> get _stencilCopyShaders =>
      assets.index.shaders.containsKey(s2StencilCopyVertex) &&
          assets.index.shaders.containsKey(s2StencilCopyPixel)
      ? const [s2StencilCopyVertex, s2StencilCopyPixel]
      : const [];

  /// The stencil writes of a render pass with depth attachment [d] go here;
  /// a stencil clear starts them over.
  S2StencilValues _stencilWrites(S2Attachment d) {
    final v = _stencilValues[d.target] ??= S2StencilValues();
    if (d.clearStencil case final clear?) v.reset(clear);
    return v;
  }

  /// Before dispatch [c]: the stencil copies of the depth targets it reads
  /// through a uint view, when their stencil changed since the last copy.
  void _stencilCompute(
    gpu.CommandBuffer cb,
    S2DispatchPlan c,
    S2UniformRing host,
  ) {
    final info = assets.index.shaders[c.shader];
    if (info == null) return;
    for (final t in info.textures) {
      if (!t.type.startsWith('utexture2D')) continue;
      final ref = c.resources.textures[t.name];
      if (ref is! S2TargetTexture) continue;
      final values = _stencilValues[ref.target];
      if (values == null || !values.stale) continue;
      _stencilCopy(cb, ref.target, values, host);
    }
  }

  void _stencilCopy(
    gpu.CommandBuffer cb,
    String target,
    S2StencilValues values,
    S2UniformRing host,
  ) {
    if (_stencilCopyShaders.isEmpty) return;
    values.stale = false;
    final depth = targets[target]!;
    final w = depth.width, h = depth.height;
    var copy = _stencilCopies[target];
    if (copy == null || copy.width != w || copy.height != h) {
      _texGen++;
      copy = _stencilCopies[target] = gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        w,
        h,
        format: gpu.PixelFormat.r8g8UInt,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: true,
      );
    }
    // Recorded between dispatches: the next one opens its own compute pass.
    _copies++;
    _passLog?.add('render stencilCopy $target');
    final pass = cb.createRenderPass(
      gpu.RenderTarget(
        colorAttachments: [
          gpu.ColorAttachment(
            texture: copy,
            loadAction: gpu.LoadAction.clear,
            clearValue: Vector4.zero(),
          ),
        ],
        depthStencilAttachment: gpu.DepthStencilAttachment(
          texture: depth,
          depthLoadAction: gpu.LoadAction.load,
          depthStoreAction: gpu.StoreAction.store,
          stencilLoadAction: gpu.LoadAction.load,
          stencilStoreAction: gpu.StoreAction.store,
        ),
      ),
    );
    final state = _PassState();
    final held = values.held();
    // Zero is the copy's clear.
    for (var v = 1; v < 256; v++) {
      if (held[v] == 0) continue;
      _draw(pass, _stencilCopyDraw(v, w, h), host, state);
    }
  }

  /// The copy's draw of stencil value [v] over a [w] × [h] target.
  S2DrawPlan _stencilCopyDraw(int v, int w, int h) {
    final had = _stencilDraws[v];
    if (had != null && had.viewport[2] == w && had.viewport[3] == h) {
      return had;
    }
    return _stencilDraws[v] = S2DrawPlan(
      label: 'stencilCopy $v',
      vertex: s2StencilCopyVertex,
      pixel: s2StencilCopyPixel,
      geometry: _copyTriangle,
      state: const S2DrawState(
        cull: 'none',
        depthTest: false,
        depthWrite: false,
        stencil: S2Stencil(func: 'equal', writeMask: 0),
      ),
      stencilRef: v,
      viewport: [0, 0, w.toDouble(), h.toDouble(), 0, 1],
      vertexResources: S2Resources(),
      pixelResources: S2Resources(
        blocks: {
          'StencilCopy': Uint8List(16)
            ..buffer.asByteData().setUint32(0, v, Endian.little),
        },
      ),
    );
  }
}

/// The copy's triangle: clip-space corners that cover the target.
final _copyTriangle = S2InlineGeometry(
  Float32List.fromList([-1, -1, 3, -1, -1, 3]).buffer.asUint8List(),
  8,
  const {0: ('R32G32_FLOAT', 0)},
  3,
);
