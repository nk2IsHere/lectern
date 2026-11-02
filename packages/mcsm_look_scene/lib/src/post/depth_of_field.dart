// S1's depth of field (the "new" DOF; docs/formats/visual.md "Depth of
// field"): GameApp.exe runs it in the final post step 0x66e040, after the
// glow combine and before FX_PostColor's colour features, when the render
// camera (or the scene) has DOF on: post passes 39 (prepare), 41 (half
// size), 42/43 (separable near + far blur at 1/2), 46/47 (a second far blur
// at 1/4, when Max - Far > 0.5), then FX_PostColor's POST_NEW_DEPTH_OF_FIELD
// composite. mcsm_look's DofParams holds the constants.
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter_scene/gpu.dart' as bundles;
import 'package:flutter_scene/scene.dart';
// The chain's fractional-size targets need flutter_scene's internals (0.24.3
// is pinned), as glow.dart does.
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/render_pass_compat.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart'
    show uniformTransients;
// ignore: implementation_imports
import 'package:flutter_scene/src/scene_encoder.dart' show resolvePipeline;
// ignore: implementation_imports
import 'package:flutter_scene/src/shader_uniform_bindings.dart';
import 'package:mcsm_look/mcsm_look.dart' show DofParams, dofGaussianWeights;

import '../draw/shared_targets.dart';

/// The chain's RGBA8 targets at one viewport size and render quality level
/// (eRenderTargetID 29–36: every one RGBA8, sizes trunc(W·fraction),
/// 0x983230; the blurs' fractions change with the level, DofParams).
class _Targets {
  _Targets(this.width, this.height, this.quality)
    : full = _color(width, height),
      half = _color(width ~/ 2, height ~/ 2),
      nearH = _sized(
        width,
        height,
        DofParams.blurWidthsAt(quality).nearH,
        DofParams.blurHeightsAt(quality).nearH,
      ),
      farH = _sized(
        width,
        height,
        DofParams.blurWidthsAt(quality).farH,
        DofParams.blurHeightsAt(quality).farH,
      ),
      nearV = _sized(
        width,
        height,
        DofParams.blurWidthsAt(quality).nearV,
        DofParams.blurHeightsAt(quality).nearV,
      ),
      farV = _sized(
        width,
        height,
        DofParams.blurWidthsAt(quality).farV,
        DofParams.blurHeightsAt(quality).farV,
      ),
      farH2 = _sized(
        width,
        height,
        DofParams.far2At(quality).hw,
        DofParams.far2At(quality).hh,
      ),
      farV2 = _sized(
        width,
        height,
        DofParams.far2At(quality).vw,
        DofParams.far2At(quality).vh,
      );

  static gpu.Texture _sized(int w, int h, double fw, double fh) =>
      _color((w * fw).toInt(), (h * fh).toInt());

  static gpu.Texture _color(int w, int h) => gpu.gpuContext.createTexture(
    gpu.StorageMode.devicePrivate,
    w < 1 ? 1 : w,
    h < 1 ? 1 : h,
    format: gpu.PixelFormat.r8g8b8a8UNormInt,
    enableRenderTargetUsage: true,
    enableShaderReadUsage: true,
  );

  final int width, height, quality;
  final gpu.Texture full, half, nearH, farH, nearV, farV, farH2, farV2;
}

/// The DOF chain as a render pass after tone mapping (S1 blurs the
/// display-space image). Add it after `TtGlow` and before FX_PostColor
/// (`TtPostColor` is a post effect, so it runs after every render pass);
/// [set] enables it per frame.
class TtDepthOfField extends CustomRenderPass {
  TtDepthOfField._(gpu.ShaderLibrary lib)
    : _prepare = lib['TtDofPrepareFragment']!,
      _copy = lib['TtDofCopyFragment']!,
      _blur = lib['TtDofBlurFragment']!,
      _composite = lib['TtDofCompositeFragment']!;

  /// Loads the chain's shaders (this package's `tt_dof` bundle).
  static Future<TtDepthOfField> load() async {
    final lib = await gpu.loadShaderLibraryAsync(
      await bundles.resolveShaderBundleKey(
        'tt_dof',
        package: 'mcsm_look_scene',
      ),
    );
    if (lib == null) throw StateError('TtDepthOfField: no tt_dof bundle');
    return TtDepthOfField._(lib);
  }

  final gpu.Shader _prepare, _copy, _blur, _composite;

  /// `MCSM_DOF=off` in the environment turns the pass off (A/B checks).
  static final _off = Platform.environment['MCSM_DOF'] == 'off';

  /// The exe's render quality level (0x46d100; the player sets it from the
  /// game's Render Quality): 0, PC's top level, is the default; the lower
  /// level (1) halves the blur step on quarter-wide targets and runs the
  /// 2×2 far blur (0x659c21, 0x66e381, 0x98456b).
  int quality = 0;

  DofParams? _params;
  ByteData? _info;
  static final _shared = SharedBySize<(int, int, int), _Targets>();

  /// This frame's DOF (mcsm_look `dofFor`); null disables the pass.
  void set(DofParams? p) {
    if (_off) p = null;
    enabled = p != null;
    _params = p;
    if (p != null) _info = ByteData.sublistView(p.uniforms());
  }

  /// The DOF of the last [set] (null when off).
  DofParams? get params => _params;

  /// Enables the pass for a warm-up frame with neutral constants; returns
  /// whether it was enabled.
  bool warm() {
    final was = enabled;
    _info ??= ByteData(16 * 4);
    enabled = true;
    return was;
  }

  @override
  String get name => 'TtDepthOfField';

  @override
  RenderStage get stage => RenderStage.afterToneMapping;

  @override
  Set<RenderInput> get inputs => const {RenderInput.depth};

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
  static final _point = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );

  void _draw(
    gpu.Texture target,
    gpu.Shader fragment, {
    Map<String, gpu.Texture> textures = const {},
    Map<String, ByteData> uniforms = const {},
    Set<String> pointSampled = const {},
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
      b.setTexture(
        key,
        value,
        sampler: pointSampled.contains(key) ? _point : _linearClamp,
      );
    }
    b.bind(pass, fragment, uniformTransients);
    drawCompat(pass, 6);
    _run.done(cb);
  }

  final _run = PassRun();

  static final _nearWeights = dofGaussianWeights(5);
  static final _farWeightsAt = [
    dofGaussianWeights(DofParams.farBlurRadiusAt(0)),
    dofGaussianWeights(DofParams.farBlurRadiusAt(1)),
  ];

  static ByteData _blurInfo(
    double sx,
    double sy,
    int mode,
    int radius,
    List<double> w,
  ) {
    double at(int i) => i < w.length ? w[i] : 0;
    return ByteData.sublistView(
      Float32List.fromList([
        sx, sy, 0, 0, //
        mode.toDouble(), radius.toDouble(), 0, 0, //
        at(0), at(1), at(2), at(3), //
        at(4), at(5), 0, 0,
      ]),
    );
  }

  @override
  void execute(RenderPassContext ctx) {
    final info = _info;
    final depth = ctx.sceneDepthLinear;
    if (info == null || depth == null) return;
    final p = _params;
    final w = ctx.dimensions.width.toInt(), h = ctx.dimensions.height.toInt();
    final q = quality == 0 ? 0 : 1;
    // One chain per size and level for every host (shared_targets.dart).
    final t = _shared.get((w, h, q), () => _Targets(w, h, q));
    final u = {'DofInfo': info};
    // Pass 39: colour + coc at full size (depth read at the pixel).
    _draw(
      t.full,
      _prepare,
      textures: {'input_color': ctx.currentColor, 'input_depth': depth},
      uniforms: u,
      pointSampled: const {'input_depth'},
    );
    // Pass 41: half size.
    _draw(t.half, _copy, textures: {'source_image': t.full});
    // Passes 42/43: steps are the target's texel × sDofResolutionFraction
    // (sBackbufferParams is 1/size of the pass's own target).
    final rf = DofParams.resolutionFractionAt(q);
    final hx = rf / t.nearH.width, vy = rf / t.nearV.height;
    _draw(
      t.nearH,
      _blur,
      textures: {'source_image': t.half},
      uniforms: {...u, 'DofBlurInfo': _blurInfo(hx, 0, 0, 5, _nearWeights)},
    );
    _draw(
      t.farH,
      _blur,
      textures: {'source_image': t.half},
      uniforms: {...u, 'DofBlurInfo': _blurInfo(hx, 0, 1, 5, _nearWeights)},
    );
    _draw(
      t.nearV,
      _blur,
      textures: {'source_image': t.nearH},
      uniforms: {...u, 'DofBlurInfo': _blurInfo(0, vy, 2, 5, _nearWeights)},
    );
    _draw(
      t.farV,
      _blur,
      textures: {'source_image': t.farH},
      uniforms: {...u, 'DofBlurInfo': _blurInfo(0, vy, 1, 5, _nearWeights)},
    );
    // Passes 46/47 (DOF_FAR_BLUR_4x): only when Max - Far > 0.5; the
    // composite weighs them by 0 otherwise.
    var farV2 = t.farV;
    if (p == null || p.farTwice) {
      final ff = DofParams.farResolutionFractionAt(q);
      final r = DofParams.farBlurRadiusAt(q);
      _draw(
        t.farH2,
        _blur,
        textures: {'source_image': t.farV},
        uniforms: {
          ...u,
          'DofBlurInfo': _blurInfo(
            ff / t.farH2.width,
            0,
            1,
            r,
            _farWeightsAt[q],
          ),
        },
      );
      _draw(
        t.farV2,
        _blur,
        textures: {'source_image': t.farH2},
        uniforms: {
          ...u,
          'DofBlurInfo': _blurInfo(
            0,
            ff / t.farV2.height,
            1,
            r,
            _farWeightsAt[q],
          ),
        },
      );
      farV2 = t.farV2;
    }
    _run.submit();
    ctx.applyShader(
      _composite,
      textures: {
        'dof_full': t.full,
        'near_v': t.nearV,
        'far_v1': t.farV,
        'far_v2': farV2,
      },
      uniforms: u,
    );
  }
}
