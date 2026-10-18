// S1's type-6 projector lights ("Gobo Color": effect 50 ProjectedTextureColor,
// ps 5633; docs/formats/visual.md "Projector lights"): one pass per light,
// drawn into the colour buffer after Main_Alpha and before Glow, over the
// light's receivers only. GameApp.exe builds the pass only when the light's
// Light Spot Texture loads (0x6827f1); every Ep101/Ep102 Gobo Color light
// names a texture that is not in the install, so these passes stay unbuilt
// there until a later episode (or a test) gives one a texture.
import 'dart:typed_data';

import 'package:flutter_scene/gpu.dart' as bundles;
import 'package:flutter_scene/scene.dart';
// The shader library loader (0.24.3 is pinned).
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:vector_math/vector_math.dart';

/// One Gobo Color light's pass (`shaders/tt_gobo_color.frag`) on the display
/// image after tone mapping: S1 blends in display space, and this stage is
/// before the glow pass when added before it (passes run in the order they
/// were added). The pixel's position comes from the scene's linear depth;
/// the stencil of the exe's apply pass (0x680be0: Receive Shadows and the
/// light in the material's group) is a mask of the visible receivers, every
/// opaque surface drawn flat with the receivers white.
class TtGoboColor extends CustomRenderPass {
  TtGoboColor._(this.light, this._texture, this._shader);

  /// The pass for [light] projecting [texture]; null when the shader bundle
  /// has no Gobo Color fragment.
  static Future<TtGoboColor> load(TtLight light, gpu.Texture texture) async {
    final lib = await gpu.loadShaderLibraryAsync(
      await bundles.resolveShaderBundleKey(
        'tt_post',
        package: 'mcsm_look_scene',
      ),
    );
    final s = lib?['TtGoboColorFragment'];
    if (s == null) throw StateError('tt_post bundle: no TtGoboColorFragment');
    return TtGoboColor._(light, texture, s);
  }

  final TtLight light;
  final gpu.Texture _texture;
  final gpu.Shader _shader;

  /// The draw nodes whose surfaces take this light (null: every node), and
  /// the nodes that are in the G-buffer at all (opaque; null: every node).
  bool Function(Object node)? receives, opaque;

  @override
  String get name => 'TtGoboColor(${light.name})';

  @override
  RenderStage get stage => RenderStage.afterToneMapping;

  @override
  Set<RenderInput> get inputs => const {RenderInput.depth};

  static final _goboSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    widthAddressMode: gpu.SamplerAddressMode.repeat,
    heightAddressMode: gpu.SamplerAddressMode.repeat,
  );
  static final _point = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );

  static final _on = Vector4(1, 1, 1, 1), _off = Vector4.zero();

  @override
  void execute(RenderPassContext ctx) {
    final depth = ctx.sceneDepthLinear;
    if (depth == null || !goboDrawn(light)) return;
    final r = receives, o = opaque;
    final mask = ctx.drawObjects(
      filter: o == null ? const NodeFilter.all() : NodeFilter.where(o),
      colorOf: (node) => r == null || r(node) ? _on : _off,
    );
    ctx.applyShader(
      _shader,
      textures: {
        'input_depth': depth,
        'gobo_map': _texture,
        'receiver_mask': mask,
      },
      samplers: {
        'input_depth': _point,
        'gobo_map': _goboSampler,
        'receiver_mask': _point,
      },
      uniforms: {
        'PostCameraInfo': ctx.cameraInfo,
        'GoboColorInfo': ByteData.sublistView(goboColorUniforms(light)),
      },
    );
  }
}
