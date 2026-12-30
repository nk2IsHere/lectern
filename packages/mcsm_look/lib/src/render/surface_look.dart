// The physically based surfaces of a build-time mod's look. The mod gives
// values per material and a light per scene, which the builder packs into
// the blocks that mesh/mesh_lit reads.
import 'dart:typed_data';

import 'package:lectern_mod/look.dart';

import 'materials/look_material.dart';
import 'sky_paint.dart';
import 'texture_range.dart';

export 'package:lectern_mod/look.dart'
    show
        BakedSceneLight,
        BounceLight,
        GlassValues,
        LampValues,
        SurfaceLight,
        SurfaceTable,
        SurfaceValues,
        WaterValues,
        packCells;

/// The bits of the standard block that hold [SurfaceValues], as
/// `bodies/lit_material.glsl` reads them. Each value has a word of the
/// block, a first bit and a count of bits.
abstract final class SurfaceBits {
  static const brightRoughness = (17, 10, 8), metalness = (17, 18, 7);
  static const subsurface = (17, 25, 7), emissive = (19, 9, 8);
  static const darkRoughness = (19, 17, 5), relief = (19, 22, 5);
  static const emissiveFrom = (19, 27, 5), glassShadow = (16, 28, 4);

  /// The bits of the field word, `LIT_<NAME>` in the GLSL.
  static const inverted = 1 << 24, noGlow = 1 << 25, area = 1 << 26;
  static const glass = 1 << 27;

  /// The floats of the block that hold the corners of the emissive area, two
  /// numbers of 12 bits each, which the base texture's transform leaves out.
  static const areaX = 26, areaY = 27;

  /// The floats of the block that hold the texture's range of brightness,
  /// which the normal map's transform leaves out. Both are 0 without one and
  /// the second is negative for a [SurfaceValues.mixed] texture.
  static const dark = 34, bright = 35;

  // alloc-cold: once per material's values made.
  /// Adds [v] and the [range] of the base texture to the standard block
  /// [block].
  static void pack(SurfaceValues v, Uint8List block, {BrightnessRange? range}) {
    if (v.mixed) {
      Float32List.sublistView(block)[bright] = -1;
    } else if (range != null) {
      Float32List.sublistView(block)
        ..[dark] = range.dark
        ..[bright] = range.bright;
    }
    final words = Uint32List.sublistView(block);
    void put((int, int, int) at, double value) {
      final (word, bit, count) = at;
      final most = (1 << count) - 1;
      words[word] |= (value.clamp(0, 1) * most).round() << bit;
    }

    put(brightRoughness, v.brightRoughness);
    put(darkRoughness, v.darkRoughness);
    // Glass has its two values in the place of these.
    final pane = v.glass;
    put(
      metalness,
      pane == null
          ? v.metalness
          : pane.reflectance / GlassValues.mostReflectance,
    );
    put(
      subsurface,
      pane == null
          ? v.subsurface
          : pane.refraction / GlassValues.mostRefraction,
    );
    put(emissive, v.emissive / SurfaceValues.mostEmissive);
    put(relief, v.relief);
    put(glassShadow, pane?.shadow ?? 0);
    put(emissiveFrom, v.emissiveFrom);
    words[16] |=
        (v.inverted ? inverted : 0) |
        (v.glows ? 0 : noGlow) |
        (pane == null ? 0 : glass);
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

/// The surfaces of a look. Another object of a look means other values.
abstract class SurfaceLook {
  // alloc-cold: once per draw made anew.
  /// Returns the values of [material].
  SurfaceValues valuesOf(LookMaterial material);

  // alloc-cold: once per set drawn anew.
  /// Returns the values of a surface with the base texture [texture] in a
  /// scene with baked light, or null to keep its shipped light.
  SurfaceValues? valuesOfTexture(String texture) => null;

  // alloc-cold: a change of the shown scene.
  /// Returns the light that takes the place of the baked one in the scene
  /// file [scene] without its extension, or null for a scene that keeps it.
  BakedSceneLight? bakedLightOf(String scene) => null;

  // alloc-cold: a change of the shown scene.
  /// Returns the light of the scene file [scene] without its extension.
  SurfaceLight lightOf(String scene);

  // alloc-cold: once per scene listing.
  /// Returns the light of [lightOf] for a listing of [scene], which another
  /// scene may be shown beside.
  SurfaceLight listedLightOf(String scene) => lightOf(scene);

  // alloc-cold: a change of the shown scene.
  /// Returns the sky of the scene file [scene] without its extension, or null
  /// for a scene that keeps the shipped one. The scene's own colours are
  /// display values with [displayValues].
  SkyPaint? skyOf(String scene, {required bool displayValues}) => null;

  // alloc-cold: once per texture that an agent swaps in.
  /// Returns the light of a block with the base texture [texture] in the place
  /// of its material's own.
  LampValues? lampOf(String texture) => null;

  // alloc-cold: once per primitive of an agent.
  /// Returns the light of the mesh [mesh], a file name without its extension,
  /// or null for one whose texture tells whether it is a lamp. Many things share
  /// a plain white texture with the cone of a beam.
  LampValues? lampOfMesh(String mesh) => null;

  /// The most glowing blocks that light a frame and those of them that cast
  /// shadows. A look with 0 has no block lights.
  int get blockLights => 0;
  int get blockShadows => 0;

  /// The reflections of the drawn scene in smooth surfaces, 0 for none, 1 for
  /// a short march and 2 for a long one.
  int get reflections => 0;
}

/// The surfaces of a look whose values are the [table] of a mod.
final class TableSurfaces extends SurfaceLook {
  TableSurfaces(
    this.table, {
    required SurfaceLight Function(String scene) light,
    SurfaceLight Function(String scene)? listed,
    BakedSceneLight? Function(String scene)? baked,
    SkyPaint? Function(String scene, bool displayValues)? sky,
    this.blockLights = 0,
    this.blockShadows = 0,
    this.reflections = 0,
  }) : _light = light,
       _listed = listed,
       _baked = baked,
       _sky = sky;

  final SurfaceTable table;
  final SurfaceLight Function(String scene) _light;
  final SurfaceLight Function(String scene)? _listed;
  final BakedSceneLight? Function(String scene)? _baked;
  final SkyPaint? Function(String scene, bool displayValues)? _sky;

  // alloc-cold: a change of the light of a scene.
  /// The same surfaces as another object, for a scene with another light.
  TableSurfaces renewed() => TableSurfaces(
    table,
    light: _light,
    listed: _listed,
    baked: _baked,
    sky: _sky,
    blockLights: blockLights,
    blockShadows: blockShadows,
    reflections: reflections,
  );

  @override
  SurfaceValues valuesOf(LookMaterial material) => table.ofTexture(
    material.base?.stem ?? material.textures['diffuseTexture']?.stem ?? '',
  );

  @override
  SurfaceValues? valuesOfTexture(String texture) => table.ofTexture(texture);

  @override
  SurfaceLight lightOf(String scene) => _light(scene);

  @override
  SurfaceLight listedLightOf(String scene) => (_listed ?? _light)(scene);

  @override
  BakedSceneLight? bakedLightOf(String scene) => _baked?.call(scene);

  @override
  SkyPaint? skyOf(String scene, {required bool displayValues}) =>
      _sky?.call(scene, displayValues);

  @override
  final int blockLights, blockShadows, reflections;

  @override
  LampValues? lampOf(String texture) => table.ofTexture(texture).lamp;

  @override
  LampValues? lampOfMesh(String mesh) => table.lampOfMesh(mesh);
}
