import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import 'frame_context.dart' show screenState;
import 'screen_quads.dart';

/// Our FinalResolve for the extended range (`shaders/frame/Frame/
/// final_resolve.frag` of mcsm_look_scene over the screen quad's vertex
/// stage). It keeps the levels' range above 1, which the exe's program clamps.
abstract final class ExtendedResolveProgram {
  static const pixel = 'Frame/final_resolve.frag';
}

/// The draw of [source] into the back buffer's rectangle at [x], [y] of
/// [width] x [height] with the frame's BufferScene [scene], sampled through
/// [sampler]. The draw of the last frame comes back while its inputs hold.
DrawPlan extendedResolveDraw({
  required TextureRef source,
  required SamplerState sampler,
  required Uint8List scene,
  required int x,
  required int y,
  required int width,
  required int height,
}) {
  final m = _last;
  if (m != null &&
      identical(m.scene, scene) &&
      m.source == source &&
      m.x == x &&
      m.y == y &&
      m.width == width &&
      m.height == height) {
    return m.draw;
  }
  return _make(source, sampler, scene, x, y, width, height);
}

// alloc-cold: a resolve whose inputs changed.
DrawPlan _make(
  TextureRef source,
  SamplerState sampler,
  Uint8List scene,
  int x,
  int y,
  int width,
  int height,
) {
  final w = width.toDouble(), h = height.toDouble();
  final quad = Float32List.fromList([
    0, 0, w, h, //
    0, 0, 1, 1,
    1, 1, 1, 1,
    w, h, 0, 0,
  ]).buffer.asUint8List();
  final draw = DrawPlan(
    label: 'finalResolve',
    vertex: ScreenQuadProgram.vertex,
    pixel: ExtendedResolveProgram.pixel,
    geometry: const ScreenGeometry(4),
    state: screenState,
    viewport: [x.toDouble(), y.toDouble(), w, h, 0, 1],
    vertexResources: StageResources(blocks: {'FrameQuad': quad}),
    pixelResources: StageResources(
      blocks: {'BufferScene': scene},
      textures: {'source': source},
      samplers: {0: sampler},
    ),
  );
  _last = (
    scene: scene,
    source: source,
    x: x,
    y: y,
    width: width,
    height: height,
    draw: draw,
  );
  return draw;
}

({
  Uint8List scene,
  TextureRef source,
  int x,
  int y,
  int width,
  int height,
  DrawPlan draw,
})?
_last;
