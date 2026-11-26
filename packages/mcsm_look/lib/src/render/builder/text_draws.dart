import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

/// The text program of our own programs (the one-builder plan, B6:
/// `shaders/frame/Frame/text.*` of mcsm_look_scene): a text's glyphs, their
/// shadows and its background box in both seasons.
abstract final class TextProgram {
  static const vertex = 'Frame/text.vert';
  static const pixel = 'Frame/text.frag';
}

/// The text program's `FrameText` block: [color] (its alpha the text's
/// alpha multiply), an identity texture matrix, and its params: [scale] on
/// the colour, [shadow] (the vertex colour with the texel's alpha),
/// [premultiplied] output.
Uint8List frameTextBlock(
  List<double> color, {
  bool shadow = false,
  bool premultiplied = false,
  double scale = 1,
}) =>
    // alloc: a text's block once per colour and kind (callers keep it)
    Float32List.fromList([
      ...color,
      1, 0, 0, 1, //
      0, 0, 0, 0,
      scale,
      shadow ? 1 : 0,
      premultiplied ? 1 : 0,
      0,
    ]).buffer.asUint8List();

/// A draw of a text's quads through the text program: [geometry] with its
/// position (register 0), texture coordinate (1) and colour (2); [camera]
/// starting with the view-projection rows, [object] with the world rows
/// (as Minecraft2.exe's BufferCamera and BufferObject begin, so S2 binds
/// its own blocks, roles among them); [text] its `FrameText` block.
DrawPlan textDraw({
  required String label,
  required InlineGeometry geometry,
  required Uint8List camera,
  required Uint8List object,
  required Uint8List text,
  required TextureRef texture,
  required SamplerState sampler,
  required DrawState state,
  required List<double> viewport,
}) => DrawPlan(
  label: label,
  vertex: TextProgram.vertex,
  pixel: TextProgram.pixel,
  geometry: geometry,
  state: state,
  viewport: viewport,
  // alloc: a text's draw while its quads are new (kept draws after)
  vertexResources: StageResources(
    // alloc: as above
    blocks: {'FrameCamera': camera, 'FrameObject': object, 'FrameText': text},
  ),
  // alloc: as above
  pixelResources: StageResources(
    // alloc: as above
    blocks: {'FrameText': text},
    // alloc: as above
    textures: {'image': texture},
    // alloc: as above
    samplers: {0: sampler},
  ),
);
