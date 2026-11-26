import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

/// The screen quad of our own programs (the one-builder plan, step P:
/// `shaders/frame/Frame/quad.*` of mcsm_look_scene, shipped with the app):
/// the quads both exes draw over their frames, the screen overlays and the
/// cursor.
abstract final class ScreenQuadProgram {
  static const vertex = 'Frame/quad.vert';
  static const pixel = 'Frame/quad.frag';
}

final _white = ConstantTexture(
  'R8G8B8A8_UNORM',
  Uint8List.fromList([255, 255, 255, 255]),
);

/// A quad of a target of [targetWidth] × [targetHeight] pixels at [rect]
/// (x, y, width, height in its pixels, y down) showing [texture]'s [uv]
/// rectangle, white when null, times [color]. [premultiplied] writes the
/// colour times its alpha, as GameApp.exe's layers take it; else straight
/// alpha, as Minecraft2.exe's back buffer does. [state] holds the blend; the
/// geometry is four strip vertices of the program's own.
// alloc: a quad's draw while it shows (an overlay, the cursor).
DrawPlan screenQuadDraw({
  required String label,
  required List<double> rect,
  required double targetWidth,
  required double targetHeight,
  required bool premultiplied,
  required DrawState state,
  TextureRef? texture,
  SamplerState sampler = const SamplerState(),
  List<double> uv = const [0, 0, 1, 1],
  List<double> color = const [1, 1, 1, 1],
}) {
  final block = Float32List.fromList([
    ...rect,
    ...uv,
    ...color,
    targetWidth,
    targetHeight,
    premultiplied ? 1 : 0,
    0,
  ]).buffer.asUint8List();
  return DrawPlan(
    label: label,
    vertex: ScreenQuadProgram.vertex,
    pixel: ScreenQuadProgram.pixel,
    geometry: const ScreenGeometry(4),
    state: state,
    viewport: [0, 0, targetWidth, targetHeight, 0, 1],
    vertexResources: StageResources(blocks: {'FrameQuad': block}),
    pixelResources: StageResources(
      blocks: {'FrameQuad': block},
      textures: {'image': texture ?? _white},
      samplers: {0: sampler},
    ),
  );
}
