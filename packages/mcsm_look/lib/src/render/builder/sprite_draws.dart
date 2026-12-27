import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

/// The sprite program of our own programs (the one-builder plan, B6 and
/// B7: `shaders/frame/Frame/sprite.*` of mcsm_look_scene): a text's glyphs,
/// their shadows and its background box in both seasons, and S1's
/// particles.
abstract final class SpriteProgram {
  static const vertex = 'Frame/sprite.vert';
  static const pixel = 'Frame/sprite.frag';
}

/// The sprite program's `FrameSprite` block: [color] (for a text its alpha
/// the alpha multiply), an identity texture matrix, and its params: [scale]
/// on the colour, [shadow] (the vertex colour with the texel's alpha),
/// [premultiplied] output, [alphaZero] (alpha written as 0). One that is [deep]
/// writes its depth and leaves out what is nearly clear.
Uint8List frameSpriteBlock(
  List<double> color, {
  bool shadow = false,
  bool premultiplied = false,
  bool alphaZero = false,
  bool deep = false,
  double scale = 1,
}) =>
    // alloc: a sprite's block once per colour and kind (callers keep it)
    Float32List.fromList([
      ...color,
      1, 0, 0, 1, //
      0, 0, 0, 0,
      scale,
      shadow ? 1 : 0,
      deep
          ? 2
          : premultiplied
          ? 1
          : 0,
      alphaZero ? 1 : 0,
    ]).buffer.asUint8List();

/// A draw of a sprite's quads through the sprite program: [geometry] with its
/// position (register 0), texture coordinate (1) and colour (2); [camera]
/// starting with the view-projection rows, [object] with the world rows
/// (as Minecraft2.exe's BufferCamera and BufferObject begin, so S2 binds
/// its own blocks, roles among them); [sprite] its `FrameSprite` block.
DrawPlan spriteDraw({
  required String label,
  required InlineGeometry geometry,
  required Uint8List camera,
  required Uint8List object,
  required Uint8List sprite,
  required TextureRef texture,
  required SamplerState sampler,
  required DrawState state,
  required List<double> viewport,
}) => DrawPlan(
  label: label,
  vertex: SpriteProgram.vertex,
  pixel: SpriteProgram.pixel,
  geometry: geometry,
  state: state,
  viewport: viewport,
  // alloc: a sprite's draw while its quads are new (kept draws after)
  vertexResources: StageResources(
    // alloc: as above
    blocks: {
      'FrameCamera': camera,
      'FrameObject': object,
      'FrameSprite': sprite,
    },
  ),
  // alloc: as above
  pixelResources: StageResources(
    // alloc: as above
    blocks: {'FrameSprite': sprite},
    // alloc: as above
    textures: {'image': texture},
    // alloc: as above
    samplers: {0: sampler},
  ),
);

/// GameApp.exe's 72-byte mesh vertices (position, normal, two texture
/// coordinates, colour, tangent) as the sprite program reads them:
/// position, the first texture coordinate, the float colour. S1's texts and
/// particles are made in it.
const meshVertexSprites = {
  0: ('R32G32B32_FLOAT', 0),
  1: ('R32G32_FLOAT', 24),
  2: ('R32G32B32A32_FLOAT', 40),
};

/// An identity object's world rows, for sprites made in the world.
final spriteIdentityObject = Float32List.fromList([
  1, 0, 0, 0, //
  0, 1, 0, 0,
  0, 0, 1, 0,
]).buffer.asUint8List();
