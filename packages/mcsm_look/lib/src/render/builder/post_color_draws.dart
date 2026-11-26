import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import 'frame_context.dart';
import 'screen_quads.dart';

/// The colour grading program of our own programs (the one-builder plan,
/// F: `shaders/frame/Frame/post_color.frag` of mcsm_look_scene over the
/// screen quad's vertex stage), both seasons' FX_PostColor.
abstract final class PostColorProgram {
  static const pixel = 'Frame/post_color.frag';
}

/// The `FramePost` block's size in vec4s (post_color.frag).
const framePostVec4s = 18;

/// The grading of [source] into a target of [width] × [height] with
/// [post] (the `FramePost` block, [framePostVec4s] vec4s), sampled through
/// [sampler].
// alloc: a grading draw while its inputs hold (the callers keep it)
DrawPlan postColorDraw({
  required String label,
  required TextureRef source,
  required SamplerState sampler,
  required Uint8List post,
  required int width,
  required int height,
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
      textures: {'source': source},
      // alloc: as above
      samplers: {0: sampler},
    ),
  );
}
