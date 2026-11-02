import 'dart:typed_data';

import 'package:flutter_scene/gpu.dart' as bundles;
import 'package:flutter_scene/scene.dart';
// The chain's fractional-size and RGBA16F targets, and the mask's cutouts,
// need flutter_scene's internals (0.24.3 is pinned; research/2026-10-11/
// sp3g/REPORT-glow.txt §5.3), as shadows.dart does.
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/render_pass_compat.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart'
    show uniformTransients;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/pipeline_warm.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/render_scene.dart' show RenderItem;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/viewport_camera.dart'
    show depthRasterOf;
// ignore: implementation_imports
import 'package:flutter_scene/src/scene_encoder.dart' show resolvePipeline;
// ignore: implementation_imports
import 'package:flutter_scene/src/shader_uniform_bindings.dart';
import 'package:vector_math/vector_math.dart';

import '../draw/materials.dart' show isTtMeshMaterial;
import '../draw/shared_targets.dart';
import '../shadows/shadows.dart' show PrepassDepth;
import 'glow_mask.dart';

/// The chain's targets at one viewport size (REPORT-glow §5.1).
class _Targets {
  _Targets(this.width, this.height)
    : mask = _color(width, height, gpu.PixelFormat.r8g8b8a8UNormInt),
      depth = gpu.gpuContext.createTexture(
        gpu.StorageMode.deviceTransient,
        width,
        height,
        format: gpu.gpuContext.defaultDepthStencilFormat,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: false,
      ),
      t2 = _color(width, height, gpu.PixelFormat.r8g8b8a8UNormInt),
      l1 = _color(width ~/ 2, height ~/ 2, gpu.PixelFormat.r8g8b8a8UNormInt) {
    // Levels 2–4 at W/4, W/8, W/16 (integer-truncated), each with a
    // same-size temporary for the horizontal sub-pass.
    for (final d in [4, 8, 16]) {
      final w = width ~/ d, h = height ~/ d;
      temps.add(_color(w, h, gpu.PixelFormat.r16g16b16a16Float));
      levels.add(_color(w, h, gpu.PixelFormat.r16g16b16a16Float));
    }
  }

  static gpu.Texture _color(int w, int h, gpu.PixelFormat f) =>
      gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        w < 1 ? 1 : w,
        h < 1 ? 1 : h,
        format: f,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: true,
      );

  final int width, height;
  final gpu.Texture mask, depth, t2, l1;
  final temps = <gpu.Texture>[], levels = <gpu.Texture>[];
}

/// S1's glow (research/2026-10-11/sp3g/REPORT-glow.txt §2, §5): after tone
/// mapping, a mask of each glow material's g over the scene's opaque and
/// alpha-tested depth, then CreateBufferRGBM, GlowPrepare, three separable
/// RGBM blurs and the additive display-space composite. Add it with
/// `Scene.addRenderPass`; [enabled] follows `glowEnabled` per frame.
class TtGlow extends CustomRenderPass {
  TtGlow._(this._scene, gpu.ShaderLibrary lib)
    : _rgbm = lib['TtGlowRgbmFragment']!,
      _prepare = lib['TtGlowPrepareFragment']!,
      _blur = lib['TtGlowBlurFragment']!,
      _composite = lib['TtGlowCompositeFragment']!,
      _emissiveMask = lib['TtGlowEmissiveMaskFragment']!;

  /// Loads the chain's shaders (this package's `tt_glow` bundle) for
  /// [scene]'s render items.
  static Future<TtGlow> load(Scene scene) async {
    final lib = await gpu.loadShaderLibraryAsync(
      await bundles.resolveShaderBundleKey(
        'tt_glow',
        package: 'mcsm_look_scene',
      ),
    );
    if (lib == null) throw StateError('TtGlow: no tt_glow shader bundle');
    return TtGlow._(scene, lib);
  }

  final Scene _scene;

  /// The scene whose render passes hold this glow.
  Scene get scene => _scene;
  final gpu.Shader _rgbm, _prepare, _blur, _composite, _emissiveMask;

  /// Materials drawn through SceneGlow's emissive variants this frame (an
  /// emissive map: g = constant + emissive.r · I/2), by identity.
  final emissive = Map<Object, GlowMaskEmissive>.identity();

  /// Each glow material's g this frame (material glow × vertex alpha, §2.1);
  /// other materials draw 0. By identity.
  final glow = Map<Object, double>.identity();

  /// Materials on the alpha path: they aren't in S1's G-buffer (§5.1 S0),
  /// so they don't hide the mask; with a glow ([emissive] entry) they add
  /// theirs over it without writing depth. By identity.
  final blended = Set<Object>.identity();

  /// The scene's `FX Bloom Threshold` / `FX Bloom Intensity` (§3.4).
  double bloomThreshold = 1, bloomIntensity = 0;

  /// Whether CreateBufferRGBM reads the pre-tone-mapping scene colour
  /// (unclamped, as the exe's RGBA16F back buffer) rather than the display
  /// image. Off where a display-stage pass draws before the glow (a type-6
  /// Gobo Color projector, `TtGoboColor`), whose light only the display
  /// image holds.
  bool hdrInput = true;

  /// Whether the composite leaves its colour unclamped (up to 16) for
  /// FX_PostColor, which saturates last, as S1 hands PostColor its RGBM
  /// combine. Only with a float display step (flutter_scene P43
  /// `Scene.displayStepFormat`); LookBinding sets both per frame.
  bool carryHdr = false;

  static final _shared = SharedBySize<(int, int), _Targets>();

  /// Items to leave out of the mask because they draw no pixel in the view
  /// whose culling [frustum] is given (skinned agents wholly out of it,
  /// LookBinding.viewCulled); null culls nothing beyond the render layer's.
  bool Function(RenderItem item, Frustum frustum)? viewCulled;

  @override
  String get name => 'TtGlow';

  /// Whether the mask is drawn as the exe draws it, over the frame's depth
  /// prepass (the G-buffer's depth: [onPrepass]) with only the glow items,
  /// on frames whose occlusion pass draws the prepass (TtShadows'
  /// afterPrepass); other frames draw every opaque item into the mask's own
  /// depth ([renderGlowMask]). Asks the scene for the prepass.
  bool maskOverPrepass = false;

  /// [maskOverPrepass] for new looks (the player's `--glow-mask`), where the
  /// occlusion pass draws the prepass (macOS: Metal binds several targets).
  static bool maskOverPrepassDefault = false;

  @override
  Set<RenderInput> get inputs =>
      maskOverPrepass ? const {RenderInput.depth} : const {};

  /// The size whose mask [onPrepass] drew this frame; cleared by
  /// [beginFrame] and by [execute].
  (int, int)? _maskReady;

  /// Mask frames drawn over the prepass and with the mask's own depth (the
  /// player's run log).
  int overPrepassFrames = 0, ownDepthFrames = 0;

  /// Before each render (LookBinding.beforeRender).
  void beginFrame() => _maskReady = null;

  /// TtShadows.afterPrepass: the mask over this frame's prepass depth, as
  /// the exe's Glow pass draws it over the G-buffer's (REPORT-glow §1.4b).
  void onPrepass(PrepassDepth d) {
    if (!enabled || !maskOverPrepass) return;

    final w = d.depthStencil.width, h = d.depthStencil.height;
    final t = _shared.get((w, h), () => _Targets(w, h));
    final drawn = renderGlowMaskOverDepth(
      target: t.mask,
      depth: d.depthStencil,
      depthCompare: d.depthCompare,
      cameraTransform: d.viewProjection,
      cameraPosition: d.cameraPosition,
      renderScene: _scene.renderScene,
      transientsBuffer: uniformTransients,
      glowOf: (item) => glow[item.material] ?? 0,
      emissiveOf: (item) => emissive[item.material],
      include: (item) => !blended.contains(item.material),
      translucent: (item) => blended.contains(item.material),
      depthDrawn: d.items.contains,
      culled: viewCulled,
      emissiveShader: _emissiveMask,
      white: Material.whitePlaceholder(null),
      engineVertex: isTtMeshMaterial,
    );
    if (drawn) _maskReady = (w, h);
  }

  /// A warm-up frame's depth for [renderGlowMaskOverDepth]'s pipelines, in
  /// the prepass's format.
  gpu.Texture? _warmDepth;

  @override
  RenderStage get stage => RenderStage.afterToneMapping;

  static final gpu.Shader _vertex = baseShaderLibrary['FullscreenVertex']!;
  static final gpu.BufferView _quad = gpu.BufferView(
    gpu.gpuContext.createDeviceBufferWithCopy(
      ByteData.sublistView(
        Float32List.fromList([
          -1, -1, 1, -1, -1, 1, //
          -1, 1, 1, -1, 1, 1, //
        ]),
      ),
    ),
    offsetInBytes: 0,
    lengthInBytes: 6 * 2 * 4,
  );
  static final _linearClamp = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );

  /// One full-screen draw of [fragment] into [target], submitted now (the
  /// next stage and the composite are submitted after it, on one queue).
  void _draw(
    gpu.Texture target,
    gpu.Shader fragment, {
    Map<String, gpu.Texture> textures = const {},
    Map<String, ByteData> uniforms = const {},
  }) {
    final cb = _run.next(); // mcsm7: one command buffer per run
    final pass = cb.createRenderPass(
      gpu.RenderTarget.singleColor(gpu.ColorAttachment(texture: target)),
    );
    pass.bindPipeline(resolvePipeline(_vertex, fragment));
    pass.setColorBlendEnable(false);
    bindVertexBufferCompat(pass, _quad, 6);
    final b = ShaderUniformBindings();
    for (final MapEntry(:key, :value) in uniforms.entries) {
      b.setUniformBlock(key, value);
    }
    for (final MapEntry(:key, :value) in textures.entries) {
      b.setTexture(key, value, sampler: _linearClamp);
    }
    b.bind(pass, fragment, uniformTransients);
    drawCompat(pass, 6);
    _run.done(cb);
  }

  final _run = PassRun();

  static ByteData _vec4(double x, double y, [double z = 0, double w = 0]) =>
      ByteData.sublistView(Float32List.fromList([x, y, z, w]));

  @override
  void execute(RenderPassContext ctx) {
    final w = ctx.dimensions.width.toInt(), h = ctx.dimensions.height.toInt();
    // No early out: as the last display step this pass's destination is the
    // frame itself, so it always composites (levels clamp to 1 px).
    // One chain per size for every host (shared_targets.dart).
    final t = _shared.get((w, h), () => _Targets(w, h));
    // S0 over the prepass ([onPrepass]), or: every opaque and alpha-tested
    // surface writes its g (0 off glow materials) over its own depth, cut to
    // its coverage; the nearest wins.
    final ready = _maskReady == (w, h);
    _maskReady = null;
    if (ready) {
      overPrepassFrames++;
    } else {
      ownDepthFrames++;
      _ownDepthMask(ctx, t);
    }
    if (maskOverPrepass && PipelineWarm.active) _warmOverPrepass(ctx, t);
    _chain(ctx, t);
  }

  void _ownDepthMask(RenderPassContext ctx, _Targets t) {
    renderGlowMask(
      target: t.mask,
      depth: t.depth,
      cameraTransform: ctx.camera.getViewTransform(ctx.dimensions),
      cameraPosition: ctx.camera.position,
      renderScene: _scene.renderScene,
      transientsBuffer: uniformTransients,
      glowOf: (item) => glow[item.material] ?? 0,
      emissiveOf: (item) => emissive[item.material],
      include: (item) => !blended.contains(item.material),
      translucent: (item) => blended.contains(item.material),
      culled: viewCulled,
      emissiveShader: _emissiveMask,
      white: Material.whitePlaceholder(null),
      engineVertex: isTtMeshMaterial,
    );
  }

  /// A warm-up frame (flutter_scene P6): [onPrepass]'s pipelines too (its
  /// frames don't run in warm-ups), into this discarded frame's mask.
  void _warmOverPrepass(RenderPassContext ctx, _Targets t) {
    final format = depthRasterOf(ctx.camera).depthStencilFormat;
    var depth = _warmDepth;
    if (depth == null ||
        depth.width != t.width ||
        depth.height != t.height ||
        depth.format != format) {
      depth = _warmDepth = gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        t.width,
        t.height,
        format: format,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: false,
      );
    }
    renderGlowMaskOverDepth(
      target: t.mask,
      depth: depth,
      depthCompare: depthRasterOf(ctx.camera).nearerOrEqual,
      cameraTransform: ctx.camera.getViewTransform(ctx.dimensions),
      cameraPosition: ctx.camera.position,
      renderScene: _scene.renderScene,
      transientsBuffer: uniformTransients,
      glowOf: (item) => glow[item.material] ?? 0,
      emissiveOf: (item) => emissive[item.material],
      include: (item) => !blended.contains(item.material),
      translucent: (item) => blended.contains(item.material),
      depthDrawn: (_) => true,
      emissiveShader: _emissiveMask,
      white: Material.whitePlaceholder(null),
      engineVertex: isTtMeshMaterial,
      warm: true,
    );
  }

  void _chain(RenderPassContext ctx, _Targets t) {
    // S1: T2 = E(√C·0.25) of the unclamped scene colour: the exe's back
    // buffer is RGBA16F and CreateBufferRGBM reads it before any clamp, so
    // colour above 1 (an additive flash over a lit wall, emissive × 2) keeps
    // up to 16 through the chain and drives GlowPrepare's luminance bloom;
    // only the combine clamps (REPORT-glow §2.2, §2.5). The display image is
    // the same colour clamped, so it serves when [hdrInput] is off.
    _draw(
      t.t2,
      _rgbm,
      textures: {
        'scene_color': hdrInput ? ctx.sceneColorHdr : ctx.currentColor,
      },
    );
    // S2: L1 at W/2.
    _draw(
      t.l1,
      _prepare,
      textures: {'rgbm_color': t.t2, 'glow_mask': t.mask},
      uniforms: {'GlowPrepareInfo': _vec4(bloomThreshold, bloomIntensity)},
    );
    // S3–S5: each level blurs the one above into half its size, then
    // vertically in place (offsets in destination texels).
    var source = t.l1;
    for (var k = 0; k < 3; k++) {
      final tmp = t.temps[k], level = t.levels[k];
      _draw(
        tmp,
        _blur,
        textures: {'source_level': source},
        uniforms: {'GlowBlurInfo': _vec4(1 / tmp.width, 0)},
      );
      _draw(
        level,
        _blur,
        textures: {'source_level': tmp},
        uniforms: {'GlowBlurInfo': _vec4(0, 1 / level.height)},
      );
      source = level;
    }
    _run.submit();
    // S6: the composite, in display space; unclamped into a float display
    // step when FX_PostColor follows ([carryHdr]).
    ctx.applyShader(
      _composite,
      uniforms: {'CompositeInfo': _vec4(carryHdr ? 16 : 1, 0)},
      textures: {
        'rgbm_color': t.t2,
        'level1': t.l1,
        'level2': t.levels[0],
        'level3': t.levels[1],
        'level4': t.levels[2],
      },
    );
  }
}
