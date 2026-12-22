// The physically based surfaces of a build-time mod's look. The mod gives
// values per material and a light per scene, which the builder packs into
// the blocks that mesh/mesh_lit reads.
import 'dart:typed_data';

import 'materials/look_material.dart';

/// The physically based values of a material. A texel takes its roughness
/// and its height from its brightness in the base texture.
final class SurfaceValues {
  const SurfaceValues({
    this.listed = false,
    this.shipped = false,
    this.glows = true,
    this.metalness = 0,
    this.brightRoughness = 0.8,
    this.darkRoughness = 0.9,
    this.relief = 0,
    this.inverted = false,
    this.subsurface = 0,
    this.glass = 0,
    this.emissive = 0,
    this.emissiveFrom = 0,
    this.emissiveArea,
  });

  /// True for a material that the look lists. A blended material draws with
  /// the look's light only then.
  final bool listed;

  /// True for a material that keeps the shipped light.
  final bool shipped;

  /// False for a material that writes no glow, also where the game's own
  /// data has one.
  final bool glows;

  /// The share of a metal and of the light that comes through, 0 to 1.
  final double metalness, subsurface;

  /// The share of its own colour and of its frame that a blended material
  /// gives the light of the key light that falls through it, 0 to 1. A
  /// material with 0 casts nothing, as in the shipped look.
  final double glass;

  /// The roughness of the brightest and of the darkest texels of a block, 0
  /// to 1.
  final double brightRoughness, darkRoughness;

  /// The height of the block's bright texels over the dark ones, 0 to 1. The
  /// dark ones are higher with [inverted].
  final double relief;
  final bool inverted;

  /// The brightness of the material's own light as a factor of its colour,
  /// up to [mostEmissive]. Only the texels that are brighter than
  /// [emissiveFrom] have it, 0 to 1.
  final double emissive, emissiveFrom;

  /// The part of the texture that emits, as its left, top, right and bottom
  /// from 0 to 1, or null for the whole texture.
  final List<double>? emissiveArea;

  static const mostEmissive = 8.0;
}

/// The bits of the standard block that hold [SurfaceValues], as
/// `bodies/lit_material.glsl` reads them. Each value has a word of the
/// block, a first bit and a count of bits.
abstract final class SurfaceBits {
  static const brightRoughness = (17, 10, 8), metalness = (17, 18, 7);
  static const subsurface = (17, 25, 7), emissive = (19, 9, 8);
  static const darkRoughness = (19, 17, 5), relief = (19, 22, 5);
  static const emissiveFrom = (19, 27, 5), glass = (16, 27, 5);

  /// The bits of the field word, `LIT_<NAME>` in the GLSL.
  static const inverted = 1 << 24, noGlow = 1 << 25, area = 1 << 26;

  /// The floats of the block that hold the corners of the emissive area, two
  /// numbers of 12 bits each, which the base texture's transform leaves out.
  static const areaX = 26, areaY = 27;

  // alloc-cold: once per material's values made.
  /// Adds [v] to the standard block [block].
  static void pack(SurfaceValues v, Uint8List block) {
    final words = Uint32List.sublistView(block);
    void put((int, int, int) at, double value) {
      final (word, bit, count) = at;
      final most = (1 << count) - 1;
      words[word] |= (value.clamp(0, 1) * most).round() << bit;
    }

    put(brightRoughness, v.brightRoughness);
    put(darkRoughness, v.darkRoughness);
    put(metalness, v.metalness);
    put(subsurface, v.subsurface);
    put(emissive, v.emissive / SurfaceValues.mostEmissive);
    put(relief, v.relief);
    put(glass, v.glass);
    put(emissiveFrom, v.emissiveFrom);
    words[16] |= (v.inverted ? inverted : 0) | (v.glows ? 0 : noGlow);
    if (v.emissiveArea case final a?) {
      words[16] |= area;
      double pair(double low, double high) =>
          ((low * 4095).round() | (high * 4095).round() << 12).toDouble();
      Float32List.sublistView(block)
        ..[areaX] = pair(a[0], a[2])
        ..[areaY] = pair(a[1], a[3]);
    }
  }
}

/// The light of a scene in a look. A new object keeps the shipped strength
/// of each light.
final class SurfaceLight {
  /// The factors of the key light, of the local lights and of the ambient
  /// light with its colour.
  double sun = 1, lamps = 1;
  List<double> ambient = const [1, 1, 1];

  /// The factor of the light that a material's own data makes it emit.
  double emissive = 1;

  /// The contrast of the edge of a smooth shadow of the key light, 1 for the
  /// shipped one, and the cells per unit of length of a blocky shadow, 0 for
  /// a smooth one.
  double edge = 1, cells = 0;

  /// The reflected sky as factors of the ambient light at the surface.
  List<double> zenith = const [1, 1, 1], horizon = const [1, 1, 1];
  List<double> ground = const [0.5, 0.5, 0.5];

  /// The factors of the reflected sky, of the lights' highlights and of the
  /// light through leaves.
  double sky = 1, highlights = 1, through = 1;

  /// The reflectance of a surface that is no metal and the brightness from
  /// which a highlight blooms.
  double reflectance = 0.04, bloomFrom = 1.5;

  /// The strength of the skyline and the clouds that a smooth surface
  /// reflects, and the factor of the blocks' relief.
  double skyline = 0, relief = 1;

  /// The power of the ambient occlusion on the light in the shade, 1 for the
  /// shipped one. Higher values darken corners.
  double occlusion = 1;

  /// The rows of BufferScene that the values fill, in the order of
  /// `bodies/look_values.glsl`.
  static const rows = [1, 19, 20, 21, 22, 23];

  /// The float of BufferScene that holds [occlusion], which the exe's layout
  /// leaves out.
  static const occlusionAt = 70;

  late final Float32List _values = Float32List.fromList([
    ...ambient, emissive, //
    sun, lamps, edge, cells,
    ...zenith, sky,
    ...horizon, highlights,
    ...ground, through,
    reflectance, bloomFrom, skyline, relief,
  ]);

  /// Writes the values into the block [scene]. They no longer change after
  /// the first call.
  void write(Float32List scene) {
    scene[occlusionAt] = occlusion;
    final v = _values;
    for (var i = 0; i < rows.length; i++) {
      final at = rows[i] * 4;
      for (var k = 0; k < 4; k++) {
        scene[at + k] = v[i * 4 + k];
      }
    }
  }
}

/// The surfaces of a look. Another object of a look means other values.
abstract class SurfaceLook {
  // alloc-cold: once per draw made anew.
  /// Returns the values of [material].
  SurfaceValues valuesOf(LookMaterial material);

  // alloc-cold: a change of the shown scene.
  /// Returns the light of the scene file [scene] without its extension.
  SurfaceLight lightOf(String scene);
}
