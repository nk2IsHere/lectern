part of 's2_frame_runner.dart';

/// What a recorded draw sets on its pass that follows from its plan alone:
/// its state as the engine's values (a string's conversion was a lower-case
/// copy and a switch per draw) and its mesh geometry's own vertex and index
/// views (made once, not a view object per bind).
final class _DrawFixed {
  _DrawFixed(S2DrawPlan d, _DrawSetup setup)
    : cull = s2Cull(d.state.cull),
      // D3D's front faces wind clockwise unless FrontCounterClockwise; the
      // engine's winding names the opposite sense (Impeller's NDC has y up
      // where D3D's window y runs down), so D3D clockwise is the engine's
      // counter-clockwise (checked against the exe's G-buffer pass).
      winding = d.state.frontCounterClockwise
          ? gpu.WindingOrder.clockwise
          : gpu.WindingOrder.counterClockwise,
      primitive = d.state.topology == 'triangleStrip'
          ? gpu.PrimitiveType.triangleStrip
          : gpu.PrimitiveType.triangle,
      depthWrite = d.state.depthTest && d.state.depthWrite,
      compare = d.state.depthTest
          ? s2Compare(d.state.depthFunc)
          : gpu.CompareFunction.always,
      stencilConfig = d.state.stencil == null
          ? s2NoStencil
          : s2StencilConfig(d.state.stencil!),
      blends = [for (final b in d.state.blends) _fixedBlend(s2MaskedBlend(b))],
      viewport = _viewportOf(d.viewport),
      slotViews = [
        for (final b in setup.slots)
          gpu.BufferView(b, offsetInBytes: 0, lengthInBytes: b.sizeInBytes),
      ],
      indexView = _indexView(d.geometry, setup.mesh);

  final gpu.CullMode cull;
  final gpu.WindingOrder winding;
  final gpu.PrimitiveType primitive;
  final bool depthWrite;
  final gpu.CompareFunction compare;
  final gpu.StencilConfig stencilConfig;
  final List<_FixedBlend> blends;

  /// The draw's viewport as the engine sets it: one object per distinct
  /// viewport, so a pass compares the one it set last by identity.
  final gpu.Viewport viewport;

  /// The mesh's own vertex buffers' views, by slot.
  final List<gpu.BufferView> slotViews;

  /// The mesh geometry's index view: its batch's indices, or the whole
  /// buffer for an indirect draw, whose arguments' first index counts from
  /// the buffer's start, as the exe binds the whole index buffer.
  final gpu.BufferView? indexView;

  /// The views of [g]'s streams in the plan buffers of each of the
  /// runner's three frames, made once per frame slot while the buffers
  /// stand (S2FrameRunner._bufferGen): a skinned mesh's streams are bound
  /// every frame.
  final _streamViews = List<List<gpu.BufferView>?>.filled(3, null);
  int _streamGen = -1;

  List<gpu.BufferView> streamViewsFor(S2FrameRunner r, S2MeshGeometry g) {
    if (_streamGen != r._bufferGen) {
      _streamViews.fillRange(0, 3, null);
      _streamGen = r._bufferGen;
    }
    return _streamViews[r._frame] ??= [
      for (final (ref, _, _) in g.streams.values) r._bufferView(ref),
    ];
  }

  static gpu.BufferView? _indexView(S2Geometry g, S2GpuMesh? mesh) {
    if (g is! S2MeshGeometry || mesh == null) return null;
    final ib = mesh.indexBuffers[g.ibuffer];
    return g.indirect != null
        ? gpu.BufferView(ib, offsetInBytes: 0, lengthInBytes: ib.sizeInBytes)
        : gpu.BufferView(
            ib,
            offsetInBytes: g.firstIndex * 2,
            lengthInBytes: g.indexCount * 2,
          );
  }
}

/// [v] as the engine's viewport, one object per distinct value list: a
/// frame has a few, looked through in turn (a joined key was a string to
/// build per draw made).
gpu.Viewport _viewportOf(List<double> v) {
  for (final (k, viewport) in _viewports) {
    if (k.length != v.length) continue;
    var same = true;
    for (var i = 0; i < v.length && same; i++) {
      same = k[i] == v[i];
    }
    if (same) return viewport;
  }
  final viewport = gpu.Viewport(
    x: v[0].round(),
    y: v[1].round(),
    width: v[2].round(),
    height: v[3].round(),
    depthRange: gpu.DepthRange(
      zNear: v.length > 4 ? v[4] : 0,
      zFar: v.length > 5 ? v[5] : 1,
    ),
  );
  _viewports.add((List.of(v), viewport));
  return viewport;
}

final _viewports = <(List<double>, gpu.Viewport)>[];

/// [b] as the engine sets it, one object per distinct blend (its switch,
/// factors and operations), so a pass compares the one it set last by
/// identity; a frame has a few, looked through in turn.
_FixedBlend _fixedBlend(S2Blend b) {
  for (final f in _blendsByValue) {
    final k = f.blend;
    if (k.enabled == b.enabled &&
        _sameOps(k.color, b.color) &&
        _sameOps(k.alpha, b.alpha)) {
      return f;
    }
  }
  final f = _FixedBlend(b);
  _blendsByValue.add(f);
  return f;
}

final _blendsByValue = <_FixedBlend>[];

bool _sameOps(List<String> a, List<String> b) =>
    a.length == b.length && a[0] == b[0] && a[1] == b[1] && a[2] == b[2];

/// One attachment's blend as the engine sets it.
final class _FixedBlend {
  _FixedBlend(this.blend)
    : equation = blend.enabled
          ? gpu.ColorBlendEquation(
              sourceColorBlendFactor: s2BlendFactor(blend.color[0]),
              destinationColorBlendFactor: s2BlendFactor(blend.color[1]),
              colorBlendOperation: s2BlendOp(blend.color[2]),
              sourceAlphaBlendFactor: s2BlendFactor(blend.alpha[0]),
              destinationAlphaBlendFactor: s2BlendFactor(blend.alpha[1]),
              alphaBlendOperation: s2BlendOp(blend.alpha[2]),
            )
          : null;
  final S2Blend blend;
  final gpu.ColorBlendEquation? equation;
}

extension _RunnerRecord on S2FrameRunner {
  /// Records [d] into [pass] with its [setup].
  void _record(
    gpu.RenderPass pass,
    S2DrawPlan d,
    S2UniformRing host,
    _DrawSetup setup,
    _PassState state,
  ) {
    final (:vs, :fs, :pipeline, :mesh, :slots, :inlineVertices) = setup;
    final cache = _cacheOf(d);
    final fixed = cache.fixed ??= _DrawFixed(d, setup);
    final g = d.geometry;
    // The engine keeps a pass's bindings until they are cleared: a draw
    // with the last draw's shaders and vertex slots rebinds only what
    // changed (state.bound), any other starts from none.
    final vertexSlots = switch (g) {
      S2MeshGeometry() => slots.length + g.streams.length,
      S2InlineGeometry() => 1,
      _ => 0,
    };
    if (!state.sameShaders(vs, fs, vertexSlots)) pass.clearBindings();
    pass
      ..bindPipeline(pipeline)
      ..setCullMode(fixed.cull)
      ..setWindingOrder(fixed.winding)
      ..setPrimitiveType(fixed.primitive);
    // Depth, viewport and blends stay set on the pass until changed.
    if (fixed.depthWrite != state.depthWrite) {
      pass.setDepthWriteEnable(state.depthWrite = fixed.depthWrite);
    }
    if (fixed.compare != state.compare) {
      pass.setDepthCompareOperation(state.compare = fixed.compare);
    }
    final stencil = d.state.stencil;
    if (state.newStencil(stencil)) pass.setStencilConfig(fixed.stencilConfig);
    if (stencil != null && d.stencilRef != state.stencilRef) {
      pass.setStencilReference(state.stencilRef = d.stencilRef);
    }
    if (state.newViewport(fixed.viewport)) pass.setViewport(fixed.viewport);
    final blends = fixed.blends;
    for (var i = 0; i < blends.length; i++) {
      final b = blends[i];
      if (!state.newBlend(i, b)) continue;
      pass.setColorBlendEnable(b.blend.enabled, colorAttachmentIndex: i);
      if (b.equation case final e?) {
        pass.setColorBlendEquation(e, colorAttachmentIndex: i);
      }
    }
    _bind(pass, vs, d.vertex, d.vertexResources, host, state.vertex);
    if (fs != null) {
      _bind(pass, fs, d.pixel!, d.pixelResources, host, state.pixel);
    }
    if (g is S2MeshGeometry) {
      // A vertex or index view the pass holds already (the batches of one
      // mesh share its buffers) is not sent again.
      final views = fixed.slotViews;
      for (var k = 0; k < views.length; k++) {
        if (state.newVertex(k, views[k])) {
          pass.bindVertexBuffer(views[k], slot: k);
        }
      }
      var k = views.length;
      if (g.streams.isNotEmpty) {
        for (final view in fixed.streamViewsFor(this, g)) {
          if (state.newVertex(k, view)) pass.bindVertexBuffer(view, slot: k);
          k++;
        }
      }
      final ib = fixed.indexView!;
      if (state.newIndex(ib)) pass.bindIndexBuffer(ib, gpu.IndexType.int16);
      if (g.indirect case final args?) {
        pass.drawIndirect(_bufferView(args), indexed: true);
      } else {
        pass.drawIndexed(g.indexCount, instanceCount: g.instances);
      }
    } else if (g is S2InlineGeometry) {
      state.forgetVertex();
      pass.bindVertexBuffer(
        _drawBytes(inlineVertices!, host, vertex: true),
        slot: 0,
      );
      if (g.indices case final idx?) {
        pass.bindIndexBuffer(
          _drawBytes(idx, host, vertex: false),
          gpu.IndexType.int16,
        );
        pass.drawIndexed(g.vertexCount, instanceCount: g.instances);
      } else {
        pass.draw(g.vertexCount, instanceCount: g.instances);
      }
    } else if (g is S2ScreenGeometry) {
      pass.draw(g.vertexCount, instanceCount: g.instances);
    }
  }
}
