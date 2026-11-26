import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../constant_block.dart' show BufferMember;
import 'frame_context.dart';
import 'screen_quads.dart';

/// The colour grading program of our own programs (the one-builder plan,
/// F: `shaders/frame/Frame/post_color.frag` of mcsm_look_scene over the
/// screen quad's vertex stage), both seasons' FX_PostColor.
abstract final class PostColorProgram {
  static const pixel = 'Frame/post_color.frag';
}

/// The `FramePost` block's size in vec4s (post_color.frag).
const framePostVec4s = 21;

/// The grading of [source] into a target of [width] × [height] with
/// [post] (the `FramePost` block, [framePostVec4s] vec4s), sampled through
/// [sampler]; the depth of field's layers and the radial blur's copy where
/// its stages read them (the source and [sampler] elsewhere).
// alloc: a grading draw while its inputs hold (the callers keep it)
DrawPlan postColorDraw({
  required String label,
  required TextureRef source,
  required SamplerState sampler,
  required Uint8List post,
  required int width,
  required int height,
  TextureRef? dofStored,
  TextureRef? dofFar,
  TextureRef? dofNear,
  TextureRef? radialInput,
  Map<int, SamplerState>? samplers,
}) {
  final w = width.toDouble(), h = height.toDouble();
  // alloc: as above
  final quad = Float32List.fromList([
    0, 0, w, h, //
    0, 0, 1, 1,
    1, 1, 1, 1,
    w, h, 0, 0,
  ]).buffer.asUint8List();
  return DrawPlan(
    label: label,
    vertex: ScreenQuadProgram.vertex,
    pixel: PostColorProgram.pixel,
    geometry: const ScreenGeometry(4),
    state: screenState,
    // alloc: as above
    viewport: [0, 0, w, h, 0, 1],
    // alloc: as above
    vertexResources: StageResources(blocks: {'FrameQuad': quad}),
    // alloc: as above
    pixelResources: StageResources(
      // alloc: as above
      blocks: {'FramePost': post},
      // alloc: as above
      textures: {
        'source': source,
        'dofStored': dofStored ?? source,
        'dofFar': dofFar ?? source,
        'dofNear': dofNear ?? source,
        'radialInput': radialInput ?? source,
      },
      samplers:
          samplers ??
          // alloc: as above
          {0: sampler, 1: sampler, 2: sampler, 3: sampler, 4: sampler},
    ),
  );
}

/// The `FramePost` block for Minecraft2.exe's FX_PostColor with [features]
/// from the bytes of its BufferPost [post] (member table [postMembers]) and
/// its camera's buffer-to-exposed scale [exposed]: the curves, vignette and
/// levels as the exe's fill wrote them, the new depth of field's composite
/// (bicubic at medium quality) and the radial blur. POST_TONEMAP_DOF's far
/// curves are left out: they blend in by BufferBrush's far plane, which
/// FX_PostColor's draw binds none of, so their weight is 0.
// alloc-cold: a grading block made when its inputs change (the callers keep
// its draw).
Uint8List framePostOfExe(
  Uint8List post,
  Map<String, BufferMember> postMembers,
  double exposed,
  List<String> features,
) {
  final p = Float32List.sublistView(post);
  double m(String name, [int e = 0, int k = 0]) {
    final b = postMembers[name];
    return b == null ? 0 : p[b.offset + e * 4 + k];
  }

  final out = Float32List(framePostVec4s * 4);
  var o = 0;
  void put(double x, double y, double z, double w) {
    out[o++] = x;
    out[o++] = y;
    out[o++] = z;
    out[o++] = w;
  }

  double b(String f) => features.contains(f) ? 1 : 0;
  final curve = !features.contains('POST_TONEMAP')
      ? 0.0
      : features.contains('POST_TONEMAP_FILMIC')
      ? 3.0
      : features.contains('POST_TONEMAP_INTENSITY')
      ? 2.0
      : 1.0;
  put(b('POST_TONEMAP_RGB'), curve, b('POST_VIGNETTE_TINT'), b('POST_LEVELS'));
  put(0, 0, 1, exposed);
  put(
    m('sTonemapParams', 0, 0),
    m('sTonemapParams', 0, 1),
    m('sTonemapParams', 0, 2),
    m('sTonemapParams', 0, 3),
  );
  for (final name in ['sTonemapRGBToeCoeffs', 'sTonemapRGBShoulderCoeffs']) {
    for (var e = 0; e < 4; e++) {
      put(m(name, e, 0), m(name, e, 1), m(name, e, 2), 0);
    }
  }
  put(
    m('sTonemapRGBCutoffs', 0, 0),
    m('sTonemapRGBCutoffs', 0, 1),
    m('sTonemapRGBCutoffs', 0, 2),
    m('sTonemapRGBWhitePoint'),
  );
  for (final name in ['sTonemapToeCoeff', 'sTonemapShoulderCoeff']) {
    put(m(name, 0, 0), m(name, 0, 1), m(name, 0, 2), m(name, 0, 3));
  }
  put(m('sTonemapCutoff'), m('sTonemapWhitePoint'), 0, 0);
  put(
    m('sVignetteTint', 0, 0),
    m('sVignetteTint', 0, 1),
    m('sVignetteTint', 0, 2),
    m('sVignetteTint', 0, 3),
  );
  put(m('sVignetteStart'), m('sVignetteRange'), m('sVignetteFalloff'), 0);
  put(m('sLevelScalar'), m('sLevelAdder'), m('sLevelIntensity'), 0);
  final dof = features.contains('POST_NEW_DEPTH_OF_FIELD')
      ? (features.contains('POST_NEW_DEPTH_OF_FIELD_MEDIUM_QUALITY')
            ? 2.0
            : 1.0)
      : 0.0;
  put(dof, b('POST_RADIAL_BLUR'), 0, 0);
  put(
    m('sDofFarRadiusRescale'),
    m('sDepthOfFieldFarMax'),
    m('sDepthOfFieldNearMax'),
    m('sDofCoverageBoost'),
  );
  put(
    m('sRadialBlurInRadius'),
    m('sRadialBlurInvDeltaRadius'),
    m('sRadialBlurIntensity'),
    exposed,
  );
  return out.buffer.asUint8List();
}
