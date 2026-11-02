// ignore_for_file: invalid_use_of_internal_member
part of 'shadows.dart';

extension _ShadowOcclusion on TtShadows {
  bool _occlusionMerged(Scene scene, ScreenCamera camera, DepthPrepassRun run) {
    final o = _occ;
    final filter = _filterShader;
    final depthShader = _occlusionDepthShader;
    if (o == null || filter == null || depthShader == null || _opaque.isEmpty) {
      _miss('no targets or shaders');
      return false;
    }
    // One depth buffer for both: the same size, view, clear and compare.
    if (o.width != run.width ||
        o.height != run.height ||
        run.depthClear != 1.0 ||
        run.depthCompare != gpu.CompareFunction.lessEqual ||
        !_ShadowPrepass._sameMatrix(
          run.viewProjection,
          camera.viewProjection,
        )) {
      _miss(
        o.width != run.width || o.height != run.height
            ? 'size ${o.width}x${o.height} vs ${run.width}x${run.height}'
            : !_ShadowPrepass._sameMatrix(
                run.viewProjection,
                camera.viewProjection,
              )
            ? 'view-projection'
            : 'depth clear or compare',
      );
      return false;
    }
    // Every item the occlusion pass may draw must be one the prepass takes,
    // or its depth would hide the prepass's items behind it.
    // (Agents wholly out of view are left out by both: their boxes.)
    // The items this pass draws, in scene order, kept for its loop below
    // (perf: one walk over every item, not two).
    final frustum = Frustum.matrix(camera.viewProjection);
    final drawn = _mergedDraws..clear();
    for (final it in _opaqueItemsIn(scene.renderScene)) {
      if (!it.primitiveVisible || it.layers == 0) continue;
      if (bounds.ownerOf(it) case final ob? when bounds.outside(ob, frustum)) {
        continue;
      }
      drawn.add(it);
      // What ShadowEncoder.submit takes before its frustum test.
      if (!shadowCasterAccepted(it, ShadowCasterFilter.all, 0xFF) ||
          !it.material.isOpaque() ||
          it.material.displayReferred) {
        continue;
      }
      if (!run.takes(it)) {
        _miss(
          'an item the prepass does not take '
          '(drawsColor ${it.drawsColor}, layers ${it.layers}, '
          'participates ${it.material.depthPrepassParticipates})',
        );
        return false;
      }
    }
    final linearDepth = run.acquireLinearDepth(
      // Flutter's engine builds a pass's pipelines with its first target's
      // format for every target, so there both are RGBA32F; the mcsm6
      // engine takes each one's own (the prepass's R32F).
      _rgba8 ? gpu.PixelFormat.r32Float : gpu.PixelFormat.r32g32b32a32Float,
    );
    final depthStencil = run.acquireDepthStencil();
    final cb = gpu.gpuContext.createCommandBuffer();
    final pass = cb.createRenderPass(
      gpu.RenderTarget(
        colorAttachments: [
          gpu.ColorAttachment(texture: o.a, clearValue: Vector4.zero()),
          gpu.ColorAttachment(
            texture: linearDepth,
            clearValue: run.linearDepthClear,
          ),
          if (o.centre case final centre?)
            gpu.ColorAttachment(texture: centre, clearValue: Vector4.zero()),
        ],
        depthStencilAttachment: gpu.DepthStencilAttachment(
          texture: depthStencil,
          depthClearValue: run.depthClear,
          depthStoreAction: gpu.StoreAction.store,
        ),
      ),
    );
    pass.setColorBlendEnable(false, colorAttachmentIndex: 1);
    if (o.centre != null) {
      pass.setColorBlendEnable(false, colorAttachmentIndex: 2);
    }
    // The opaque TtMesh materials draw the merged occlusion surface (an
    // encoder override, not a rewrite of every material's set and back).
    final surfaceFor = _surfaceFor = (Material m) =>
        _opaqueDepth[m]?[DepthSurfaceKind.shadow];
    _prepassForward
      ..[0] = run.cameraForward.x
      ..[1] = run.cameraForward.y
      ..[2] = run.cameraForward.z;
    _mergedItems.clear();
    try {
      final enc = ShadowEncoder(
        pass,
        uniformTransients,
        camera.viewProjection,
        // The prepass's camera position: the linear depth reads
        // v_viewvector (the occlusion doesn't).
        run.cameraPosition,
        ShadowCasterFaces.front,
        surfaceBinder: _bindOcclusionSurface,
        engineVertexFor: (item, f) => identical(f, depthShader),
        shadowSurfaceFor: surfaceFor,
      );
      _encoder = enc;
      final ret = _retainedFor(merged: true);
      if (ret != null) {
        ret.begin(
          _info.cursor,
          pass,
          depthShader,
          camera.viewProjection,
          run.cameraPosition,
          prepassForward: _prepassForward,
        );
        enc
          ..retainedDraw = ret.draw
          ..beforeOwnDraw = ret.flush;
      }
      // Skinned sets that differ only by skeleton, as instanced
      // draws first (shadow_instancing.dart); the encoder then draws the
      // rest with its own state again.
      if (_gbufferInstanced) {
        final pending = [...drawn];
        final groups = _gbufferGroups(pending, enc.frustum, _opaqueDepth);
        if (groups.isNotEmpty) {
          _drawGBufferGroups(
            pass,
            groups,
            depthShader,
            camera.viewProjection,
            run.cameraPosition,
          );
          enc.invalidatePassState();
          for (final g in groups) {
            _mergedItems.addAll(g.items);
          }
        }
        for (final it in pending) {
          enc.submit(it);
        }
      } else {
        for (final it in drawn) {
          enc.submit(it);
        }
      }
      _mergedItems.addAll(enc.recordedItems);
      enc.flush();
      ret?.end();
    } finally {
      _encoder = null;
      _surfaceFor = null;
    }
    // mcsm7: on an engine that allows it, the prepass's second pass goes on
    // the same command buffer (one created and committed instead of two).
    final shareCb = gpu.mcsmPassesPerCommandBuffer;
    if (!shareCb) rendererSubmissions.submit(cb);
    _lap('occlusion');
    // The prepass's draws of everything else, over the same targets.
    final cb2 = shareCb ? cb : gpu.gpuContext.createCommandBuffer();
    final pass2 = cb2.createRenderPass(
      gpu.RenderTarget.singleColor(
        gpu.ColorAttachment(
          texture: linearDepth,
          loadAction: gpu.LoadAction.load,
        ),
        depthStencilAttachment: gpu.DepthStencilAttachment(
          texture: depthStencil,
          depthLoadAction: gpu.LoadAction.load,
          depthStoreAction: run.keepDepthStencil || afterPrepass != null
              ? gpu.StoreAction.store
              : gpu.StoreAction.dontCare,
        ),
      ),
    );
    run.encode(pass2, skip: _mergedItems.contains);
    rendererSubmissions.submit(cb2);
    run.publish(linearDepth, depthStencil);
    afterPrepass?.call(
      PrepassDepth(
        depthStencil,
        run.depthCompare,
        camera.viewProjection,
        run.cameraPosition,
        _mergedItems,
      ),
    );
    _filterPasses(o, filter, camera);
    _lap('filter');
    occlusionDrawn = true;
    return true;
  }

  /// The occlusion buffer for this frame's maps, seen by [camera]: every
  /// opaque TtMesh item's occlusion (receivers) or clear value (the rest)
  /// over its own depth, then FX_OcclusionFilter's two passes.
  void _occlusion(Scene scene, ScreenCamera camera) {
    final o = _occ;
    final filter = _filterShader;
    if (o == null || filter == null || _opaque.isEmpty) return;
    final cb = gpu.gpuContext.createCommandBuffer();
    final depthStencil = gpu.DepthStencilAttachment(
      texture: o.depth,
      depthClearValue: 1.0,
    );
    final pass = cb.createRenderPass(
      o.centre == null
          ? gpu.RenderTarget.singleColor(
              gpu.ColorAttachment(texture: o.a, clearValue: Vector4.zero()),
              depthStencilAttachment: depthStencil,
            )
          : gpu.RenderTarget(
              colorAttachments: [
                gpu.ColorAttachment(texture: o.a, clearValue: Vector4.zero()),
                gpu.ColorAttachment(
                  texture: o.centre!,
                  clearValue: Vector4.zero(),
                ),
              ],
              depthStencilAttachment: depthStencil,
            ),
    );
    if (o.centre != null) {
      pass.setColorBlendEnable(false, colorAttachmentIndex: 1);
    }
    // The encoder draws each item's shadow depth surface with the camera in
    // place of the light, culled by the camera's frustum, with the
    // material's own culling (a depth-surface caster keeps it).
    final surfaceFor = _surfaceFor = (Material m) =>
        _opaque[m]?.$2[DepthSurfaceKind.shadow];
    try {
      final enc = ShadowEncoder(
        pass,
        uniformTransients,
        camera.viewProjection,
        camera.eye,
        ShadowCasterFaces.front,
        surfaceBinder: _bindOcclusionSurface,
        engineVertexFor: (item, f) => identical(f, _occlusionShader),
        shadowSurfaceFor: surfaceFor,
      );
      _encoder = enc;
      final ret = _retainedFor(merged: false);
      if (ret != null) {
        ret.begin(
          _info.cursor,
          pass,
          _occlusionShader!,
          camera.viewProjection,
          camera.eye,
        );
        enc
          ..retainedDraw = ret.draw
          ..beforeOwnDraw = ret.flush;
      }
      // The G-buffer holds what the mesh pass draws: hidden sets write no
      // occlusion (they would hide the receivers behind them).
      // A skinned agent wholly outside the view writes no pixel
      // (AgentBounds).
      final taken = <RenderItem>[];
      for (final it in _opaqueItemsIn(scene.renderScene)) {
        // An item the view leaves out (its camera's Exclude Agents, or wholly
        // out of view: LookBinding.beforeRender) isn't in the G-buffer.
        if (it.primitiveVisible && it.layers != 0) {
          if (bounds.ownerOf(it) case final o?
              when !PipelineWarm.active && bounds.outside(o, enc.frustum)) {
            continue;
          }
          taken.add(it);
        }
      }
      // Instanced skinned sets first, as in the merged pass.
      if (_gbufferInstanced) {
        final groups = _gbufferGroups(taken, enc.frustum, _opaque);
        if (groups.isNotEmpty) {
          _drawGBufferGroups(
            pass,
            groups,
            _occlusionShader!,
            camera.viewProjection,
            camera.eye,
          );
          enc.invalidatePassState();
        }
      }
      for (final it in taken) {
        enc.submit(it);
      }
      enc.flush();
      ret?.end();
    } finally {
      _encoder = null;
      _surfaceFor = null;
    }
    rendererSubmissions.submit(cb);
    _lap('occlusion');
    _filterPasses(o, filter, camera);
    _lap('filter');
    occlusionDrawn = true;
  }

  /// FX_OcclusionFilter over [o]'s pass output.
  void _filterPasses(
    _OcclusionTargets o,
    gpu.Shader filter,
    ScreenCamera camera,
  ) {
    // Post pass 22: horizontal (ps 5556) into B, vertical (ps 5557) into C.
    final w = o.width.toDouble(), h = o.height.toDouble();
    _filter(
      filter,
      o.a,
      o.b,
      1,
      0,
      occlusionFilterScale(w, camera.p00, camera.far),
      o.centre,
    );
    _filter(
      filter,
      o.b,
      o.c,
      0,
      1,
      occlusionFilterScale(h, camera.p11, camera.far),
      o.centre,
    );
    _filterRun.submit();
  }

  /// One FX_OcclusionFilter pass along (ax, ay) from [source] into [target]
  /// with that axis's [occlusionFilterScale].
  void _filter(
    gpu.Shader fragment,
    gpu.Texture source,
    gpu.Texture target,
    double ax,
    double ay,
    double scale,
    gpu.Texture? centre,
  ) {
    final cb = _filterRun.next(); // mcsm7: both passes on one command buffer
    final pass = cb.createRenderPass(
      gpu.RenderTarget.singleColor(gpu.ColorAttachment(texture: target)),
    );
    pass.bindPipeline(resolvePipeline(TtShadows._fullscreen, fragment));
    pass.setColorBlendEnable(false);
    bindVertexBufferCompat(pass, TtShadows._quad, 6);
    final b = ShaderUniformBindings()
      ..setUniformBlockFromFloats('OcclusionFilterInfo', [
        ax,
        ay,
        scale,
        0,
        target.width.toDouble(),
        target.height.toDouble(),
        1 / target.width,
        1 / target.height,
      ])
      // The exe's layout: NEAREST, the shader reads whole texels and does
      // the bilinear taps itself (tt_shadow_filter.glsl); else LINEAR, CLAMP
      // (FX_OcclusionFilter's sampler).
      ..setTexture(
        'occlusion_in',
        source,
        sampler: centre != null
            ? _ShadowBinding._nearestClamp
            : _ShadowBinding._linearClamp,
      );
    if (centre != null) {
      b.setTexture(
        'centre_depth',
        centre,
        sampler: _ShadowBinding._nearestClamp,
      );
    }
    b.bind(pass, fragment, uniformTransients);
    drawCompat(pass, 6);
    _filterRun.done(cb);
  }
}

/// This frame's depth prepass, as the merged occlusion pass left it
/// ([TtShadows.afterPrepass]): the depth-stencil (stored), its compare, the
/// camera the occlusion pass drew with, and the items it drew (through the
/// geometry's vertex stage, no depth offsets).
class PrepassDepth {
  PrepassDepth(
    this.depthStencil,
    this.depthCompare,
    this.viewProjection,
    this.cameraPosition,
    this.items,
  );
  final gpu.Texture depthStencil;
  final gpu.CompareFunction depthCompare;
  final Matrix4 viewProjection;
  final Vector3 cameraPosition;
  final Set<RenderItem> items;
}

/// The occlusion buffer's targets at one render size: [a] the pass's output
/// (RGBA32F: depth, packed depth, n.x, occlusion), [b] the horizontal
/// filter's, [c] the vertical one's (RT10 as receivers read it: RGBA8).
/// [exeLayout]: [a] and [b] in the exe's RT10 layout (the packed depth's
/// bytes in r, g) and [centre] holds the unpacked depth the filter reads at
/// its centre (the exe's sLinearDepthMap); [rgba8] (the mcsm6 engine): RGBA8
/// as the exe's and R32F, else RGBA32F.
class _OcclusionTargets {
  _OcclusionTargets(
    this.width,
    this.height, {
    required bool exeLayout,
    required bool rgba8,
  }) : a = _target(width, height, rgba8 ? _rgba8 : _rgba32f),
       b = _target(width, height, rgba8 ? _rgba8 : _rgba32f),
       centre = !exeLayout
           ? null
           : _target(
               width,
               height,
               rgba8 ? gpu.PixelFormat.r32Float : _rgba32f,
             ),
       c = _target(width, height, gpu.PixelFormat.r8g8b8a8UNormInt),
       depth = gpu.gpuContext.createTexture(
         gpu.StorageMode.deviceTransient,
         width,
         height,
         format: gpu.gpuContext.defaultDepthStencilFormat,
         enableRenderTargetUsage: true,
         enableShaderReadUsage: false,
       );
  final int width, height;
  final gpu.Texture a, b, c, depth;
  final gpu.Texture? centre;

  static const _rgba8 = gpu.PixelFormat.r8g8b8a8UNormInt;
  static const _rgba32f = gpu.PixelFormat.r32g32b32a32Float;

  static gpu.Texture _target(int w, int h, gpu.PixelFormat f) =>
      gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        w,
        h,
        format: f,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: true,
      );
}
