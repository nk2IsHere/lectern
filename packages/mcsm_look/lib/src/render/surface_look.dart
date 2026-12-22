// The physically based surfaces of a build-time mod's look. The mod gives
// values per material and a light per scene, which the builder packs into
// the blocks that mesh/mesh_lit reads.
import 'dart:typed_data';

import 'materials/look_material.dart';

/// The physically based values of a material.
final class SurfaceValues {
  const SurfaceValues({
    this.listed = false,
    this.shipped = false,
    this.glows = true,
    this.split = false,
    this.metalness = 0,
    this.roughness = 0.85,
    this.variation = 0,
    this.relief = 0,
    this.subsurface = 0,
    this.emissive = 0,
    this.emissiveFrom = 0,
  });

  /// True for a material that the look lists. A blended material draws with
  /// the look's light only then.
  final bool listed;

  /// True for a material that keeps the shipped light.
  final bool shipped;

  /// False for a material that writes no glow, also where the game's own
  /// data has one.
  final bool glows;

  /// True for a texture that mixes blocks, whose texels take their
  /// metalness and roughness from their colour.
  final bool split;

  /// The share of a metal and of the light that comes through, 0 to 1, and
  /// the roughness, 0 to 1.
  final double metalness, roughness, subsurface;

  /// The roughness that a bright texel loses and a dark one gains, 0 to 1.
  final double variation;

  /// The height of a bright texel over a dark one, 0 to 1.
  final double relief;

  /// The brightness of the material's own light as a factor of its colour,
  /// up to [mostEmissive]. Only the texels that are brighter than
  /// [emissiveFrom] have it, 0 to 1.
  final double emissive, emissiveFrom;

  static const mostEmissive = 8.0;
}

/// The bits of the standard block that hold [SurfaceValues], as
/// `bodies/lit_material.glsl` reads them. Each value has a word of the
/// block, a first bit and a count of bits.
abstract final class SurfaceBits {
  static const roughness = (17, 10, 8), metalness = (17, 18, 7);
  static const subsurface = (17, 25, 7), emissive = (19, 9, 8);
  static const variation = (19, 17, 5), relief = (19, 22, 5);
  static const emissiveFrom = (19, 27, 5);

  /// The bits of the field word, `LIT_<NAME>` in the GLSL.
  static const split = 1 << 24, noGlow = 1 << 25;

  // alloc-cold: once per material's values made.
  /// Adds [v] to the standard block [block].
  static void pack(SurfaceValues v, Uint8List block) {
    final words = Uint32List.sublistView(block);
    void put((int, int, int) at, double value) {
      final (word, bit, count) = at;
      final most = (1 << count) - 1;
      words[word] |= (value.clamp(0, 1) * most).round() << bit;
    }

    put(roughness, v.roughness);
    put(metalness, v.metalness);
    put(subsurface, v.subsurface);
    put(emissive, v.emissive / SurfaceValues.mostEmissive);
    put(variation, v.variation);
    put(relief, v.relief);
    put(emissiveFrom, v.emissiveFrom);
    words[16] |= (v.split ? split : 0) | (v.glows ? 0 : noGlow);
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

  /// The contrast of the edge of the key light's shadow, 1 for the shipped
  /// one, and the cells per unit of length of a blocky shadow, 0 for a
  /// smooth one.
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
  /// reflects, and the share of the key light's colour that turns white.
  double skyline = 0, white = 0;

  /// The rows of BufferScene that the values fill, in the order of
  /// `bodies/look_values.glsl`.
  static const rows = [1, 19, 20, 21, 22, 23];

  late final Float32List _values = Float32List.fromList([
    ...ambient, emissive, //
    sun, lamps, edge, cells,
    ...zenith, sky,
    ...horizon, highlights,
    ...ground, through,
    reflectance, bloomFrom, skyline, white,
  ]);

  /// Writes the values into the block [scene]. They no longer change after
  /// the first call.
  void write(Float32List scene) {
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
