// The physically based surfaces of a build-time mod's look. The mod gives
// values per material and a light per scene, which the builder packs into
// the blocks that mesh/mesh_lit reads.
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart'
    show FrameRole, TextureRef;

import 'materials/look_material.dart';
import 'sky_paint.dart';
import 'texture_range.dart';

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
    this.emissive = 0,
    this.emissiveFrom = 0,
    this.emissiveArea,
    this.water,
    this.glass,
    this.lamp,
    this.steps = 0,
    this.hidden = false,
    this.mixed = false,
    this.sky = SkyPart.none,
    this.lamplight = 1,
    this.dust = false,
    this.nearer = 0,
    this.lower = 0,
  });

  /// True for a material that the look lists. A blended material draws with
  /// the look's light only then.
  final bool listed;

  /// True for a material that keeps the shipped light.
  final bool shipped;

  /// True for the texture of particles that have no light of their own, such
  /// as smoke. They take the hue and the brightness of the light in a scene that
  /// the look lights anew ([BakedSceneLight]).
  final bool dust;

  /// The units by which the particles of this texture stand nearer to the camera
  /// and lower than in their own place. The flame of a torch then burns before
  /// its head, whose colours a look shows.
  final double nearer, lower;

  /// The part of the sky that the material draws while the look has a sky of
  /// its own ([SurfaceLook.skyOf]).
  final SkyPart sky;

  /// False for a material that writes no glow, also where the game's own
  /// data has one.
  final bool glows;

  /// The share of a metal and of the light that comes through, 0 to 1.
  final double metalness, subsurface;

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

  /// The look of the game's water surfaces with this material, or null to
  /// keep the shipped one.
  final WaterValues? water;

  /// The look of glass, or null for another material.
  final GlassValues? glass;

  /// The light that a block with this material gives its surroundings, or null
  /// for one that glows at most.
  final LampValues? lamp;

  /// The texels across the smooth card of a faked light, which is drawn in
  /// whole steps with the colour of [lamp] and the brightness [emissive], or 0
  /// for a surface as it is.
  final int steps;

  /// True for a blended surface that the look leaves out, such as a card whose
  /// light the look makes itself.
  final bool hidden;

  /// True for a texture of many blocks. Its texels count as dark or bright
  /// beside those around them, the ones of another texture beside the darkest
  /// and the brightest of the whole.
  final bool mixed;

  /// The share of the light of glowing blocks that the surface takes in a
  /// scene which the look lights anew, 0 to 1. A sign beside a torch would
  /// look lit from inside with all of it.
  final double lamplight;
}

/// The light of a glowing block.
final class LampValues {
  const LampValues({
    required this.colour,
    this.strength = 3,
    this.reach = 7,
    this.at,
    this.always = false,
    this.beam = false,
    this.glow = false,
  });

  /// The colour as the eye sees it, red, green and blue from 0 to 1.
  final List<double> colour;

  /// The brightness of a white surface that is a block away, about, and the
  /// distance in units of length at which the light ends.
  final double strength, reach;

  /// The height of the light in the glowing block, 0 for its lower and 1 for
  /// its upper end, or null for its middle.
  final double? at;

  /// True for a light that stays beside a light that the scene places there,
  /// which often reaches a single object alone.
  final bool always;

  /// True for a column of light, which shines along its whole length and has
  /// no shadow.
  final bool beam;

  /// True for a light that follows the glow that the game gives the texture. Its
  /// strength and its hue are those of the material's own light or of the
  /// particles with the texture, and it is off while they do not glow.
  final bool glow;
}

/// The look of glass, which has no metalness and lets no light through as a
/// leaf does.
final class GlassValues {
  const GlassValues({
    this.reflectance = 0.08,
    this.refraction = 5,
    this.shadow = 0,
  });

  /// The share of the light that a pane reflects straight on, up to
  /// [mostReflectance]. It grows towards a flat angle.
  final double reflectance;

  /// The most pixels of a frame 1080 high by which a see-through pane shifts
  /// the scene behind it, up to [mostRefraction].
  final double refraction;

  /// The share of its own colour and of its frame that a see-through pane
  /// gives the light of the key light that falls through it, 0 to 1. A pane
  /// with 0 casts nothing, as in the shipped look.
  final double shadow;

  static const mostReflectance = 0.25, mostRefraction = 8.0;
}

/// The look of water. The colour and the speed of the waves are the
/// material's.
final class WaterValues {
  const WaterValues({
    this.depth = 6,
    this.waves = 1,
    this.scale = 1,
    this.refraction = 0.25,
    this.roughness = 0.2,
    this.texture = 0,
    this.deep = 0.22,
    this.glitter = 5,
    this.streams = false,
  });

  /// The way through the water, in units of length, that hides about two
  /// thirds of the ground.
  final double depth;

  /// The strength of the waves and the count of the look's own waves per unit
  /// of length as a factor.
  final double waves, scale;

  /// The strength of the refraction and of the texture on the water.
  final double refraction, texture;
  final double roughness;

  /// The strength of the highlights of the sun and the lamps on the texels of
  /// the surface. A greater [roughness] makes more texels flash.
  final double glitter;

  /// The brightness of deep water as a factor of the light that shallow water
  /// scatters.
  final double deep;

  /// Whether the water flows, as that of a brook or of a fountain. It shows its
  /// texture and leans only where it falls. Season One's relit scenes read it.
  final bool streams;
}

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

/// The light of a scene in a look. A new object keeps the shipped strength
/// of each light.
final class SurfaceLight {
  /// The factors of the key light, of the local lights and of the ambient
  /// light with its colour.
  double sun = 1, lamps = 1;
  List<double> ambient = const [1, 1, 1];

  /// The roots of the factors of the red, green and blue of the lamps that the
  /// scene has itself, or null as they are. The characters' own lights, the lamps of the
  /// look and the lights of the sky keep their colour.
  List<double>? lampsTint;

  /// The factors of the key light's red, green and blue, up to 2, and of the
  /// lights of a character's rig, up to 2.
  List<double> sunTint = const [1, 1, 1];
  double rig = 1;

  /// The degrees of the sun over the horizon, 0 for the scene's own place,
  /// and the degrees by which it stands further around. They hold for the key
  /// lights with a shadow.
  double sunHeight = 0, sunTurn = 0;

  /// The factor of the light that a material's own data makes it emit.
  double emissive = 1;

  /// The factor of the light of glowing blocks ([LampValues]) and the share
  /// of it, 0 to 1, on a character whose rig leaves out the scene's lights.
  double blocks = 1, faceBlocks = 0;

  /// The contrast of the edge of a smooth shadow of the key light, 1 for the
  /// shipped one, and the cells per unit of length of a blocky shadow, 0 for
  /// a smooth one.
  double edge = 1, cells = 0;

  /// The cells of the light of lamps on surfaces per unit of length, 0 for one
  /// that changes with each pixel. A look has them with blocky shadows alone.
  double lampCells = 0;

  /// The step between two levels of that light in stops, 0 for one that falls
  /// off evenly. The light of the block game loses a fifth for each block, a
  /// step of 0.32.
  double lampStep = 0;

  /// The shadows on characters in the blocky style, one shade per texel of
  /// the skin. A shadow from their own body takes at most the share
  /// [skinShade] of a light, in [skinLevels] steps up to 8, and 0 for a
  /// smooth one. [skinOcclusion] is the power of the ambient occlusion on
  /// them, up to 4 and 0 for none.
  double skinShade = 0.35, skinLevels = 2, skinOcclusion = 1;

  /// The factor of [ambient] on a character that no local light and no key
  /// light reaches, up to 2.
  double faces = 1;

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
  /// shipped one and up to 2. Higher values darken corners.
  double occlusion = 1;

  /// The strength of the web of light that water bundles on the ground under
  /// it, up to 4, its cells per unit of length, up to 16, and the speed of its
  /// waves, up to 4.
  double caustics = 1, causticCells = 2, causticSpeed = 1;

  /// The share of that web, up to 1, on every block of a scene that lies
  /// under water.
  double causticsBelow = 0;

  /// The factors of the scene's water colour, up to 2, and of the depth at
  /// which the water hides its ground.
  List<double> water = const [1, 1, 1];
  double waterDepth = 1;

  /// The view depth at which the look's air ends (LookInputs.air), 0
  /// without one, and the share of the air before the sky.
  double airEnd = 0, airSky = 1;

  /// The probes that give the scene's surfaces the light of the surroundings
  /// in the place of the lightmaps, Enlighten and the ambient colours, or
  /// null to keep these.
  BounceLight? bounce;

  /// The rows of BufferScene that the values fill, in the order of
  /// `bodies/look_values.glsl`.
  static const rows = [1, 19, 20, 21, 22, 23];

  late final Float32List _values = Float32List.fromList([
    ...ambient, emissive, //
    sun, lamps, edge, packCells(cells, lampCells, lampStep),
    ...zenith, sky,
    ...horizon, highlights,
    ...ground, through,
    reflectance, bloomFrom, skyline, relief,
  ]);

  // The bits of four numbers from 0 to 1, whose last one stays below the bits
  // of a number that is none.
  static double _pack(double a, double b, double c, double d) {
    int byte(double v, int most) => (v.clamp(0, 1) * most).round();
    return (ByteData(4)..setUint32(
          0,
          byte(a, 255) |
              byte(b, 255) << 8 |
              byte(c, 255) << 16 | //
              byte(d, 126) << 24,
        ))
        .getFloat32(0);
  }

  late final double _caustics = _pack(
    caustics / 4,
    causticCells / 16,
    causticSpeed / 4,
    causticsBelow,
  );
  late final double _water = _pack(
    water[0] / 2, //
    water[1] / 2,
    water[2] / 2,
    occlusion / 2,
  );
  late final double _skin = _pack(
    skinShade,
    (skinLevels.clamp(0, 8).round() | (faceBlocks * 15).round() << 4) / 255,
    skinOcclusion * 63 / 255,
    faces / 2,
  );

  late final double _sun = _pack(
    sunTint[0] / 2, //
    sunTint[1] / 2,
    sunTint[2] / 2,
    rig / 2,
  );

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
    // The exe's block ends after the first member of this row.
    scene
      ..[airAt] = airEnd
      ..[airAt + 1] = airSky
      ..[airAt + 2] = waterDepth
      ..[skinAt] = _skin
      ..[sunAt] = _sun
      ..[waterAt] = _caustics
      ..[waterAt + 1] = _water;
  }

  /// The float of BufferScene that holds [airEnd], before [airSky].
  static const airAt = 97;

  /// The float of the exe's old fog, which no program of the app reads, for
  /// the strength of the screen's reflections (builder/look_mirror.dart).
  static const mirrorAt = 12;

  /// The float after it, for the four numbers of the key light and the rigs.
  static const sunAt = 13;

  /// The float of the exe's brush, which no program of the app reads, for the
  /// four numbers of the characters.
  static const skinAt = 11;

  /// The two floats that the exe's block leaves empty, with four numbers of 8
  /// bits each for the water and the [occlusion]. [waterDepth] follows [airSky].
  static const waterAt = 70;
}

/// The [cells] of the blocky shadows, a whole number, with those of the light of
/// lamps in the fraction, in 32nds, and the step [lampStep] between two levels
/// of that light in the fraction of these (`litWideCells`, `litLevel`).
double packCells(double cells, double lampCells, double lampStep) {
  if (cells <= 0) return 0;
  // `clamp` would make an object for each number in every frame.
  final wide = lampCells > 16.0 ? 16.0 : lampCells.roundToDouble();
  final step = lampStep > 0.98 ? 0.98 : lampStep;
  return cells.roundToDouble() + (wide + (step * 64).roundToDouble() / 64) / 32;
}

/// The light of the surroundings of a look as the pixel stages read it. The
/// open sides of the scene's cells have it for the surfaces
/// (`bodies/look_sides.glsl`), and irradiance probes in the open between them for
/// what has no cells (prismarine_gi, `Gi/bodies/gi_probes.glsl`). The look's own
/// passes fill the textures before the scene draws
/// (FrameLookPasses.beforeOpaque).
final class BounceLight {
  const BounceLight({
    required this.probes,
    required this.irradiance,
    required this.distance,
    required this.cells,
    required this.sides,
    required this.sidesLamps,
  });

  /// The role of the block `Probes`, whose bytes the look gives each frame
  /// before the surfaces draw. A pixel stage reads the grid of the probes and
  /// that of the cells, the biases and the numbers of the host, the strength of
  /// the light, the share of the mood's hue in it and that of the scene's own
  /// ambient light, and the rows that `bodies/look_sides.glsl` names.
  static final role = FrameRole('Probes');

  final TextureRef probes, irradiance, distance;

  /// The open sides of each cell, and the light on the sides from the scene and
  /// from the lamps of its lightmaps.
  final TextureRef cells, sides, sidesLamps;
}

/// The light of a look in a scene whose own light is baked into its textures.
/// The colours are linear light, 1 for the light that shows a white block as
/// white.
final class BakedSceneLight {
  const BakedSceneLight({
    required this.sun,
    required this.zenith,
    required this.horizon,
    required this.ground,
    this.toward,
    this.sideOfScene = false,
    this.shade = 0.25,
    this.bounce = 0.5,
    this.most = 1,
    this.lamps = 1,
    this.faces = 0,
    this.sky = 1,
    this.highlights = 1,
    this.relief = 1,
    this.through = 1,
    this.leafDepth = 2.5,
    this.unlit = 0,
    this.skinShade = 0.35,
    this.skinLevels = 2,
    this.skinTint = 0,
    this.faceShade = 0,
    this.cells = 16,
    this.lampCells = 0,
    this.lampStep = 0,
    this.blocks = 1,
    this.blocksTint = const [1, 1, 1],
    this.faceBlocks = 0.6,
    this.rig = 1,
    this.mist = 0,
    this.mistShare = 1,
    this.rich = 1,
    this.ownHue = 0,
    this.waterGlow = 1,
    this.warmth = 0.5,
    this.reach = 1,
    this.lampHue = 0.2,
    this.cast = 0.7,
    this.occlusion = 0,
    this.skinOcclusion = 0,
    this.key,
    this.around,
    this.water = const [1, 1, 1],
    this.waterDepth = 1,
    this.caustics = 1,
    this.causticCells = 2,
    this.causticSpeed = 1,
  });

  /// The light of the surroundings, or null to take it from the baked maps.
  final BounceLight? around;

  /// The power of the ambient occlusion, 0 for none, and that on characters.
  final double occlusion, skinOcclusion;

  /// The share of a lamp's baked light that the shadow of a character takes,
  /// and the direction towards the light of that shadow. Null takes the light
  /// that shows the characters.
  final double cast;
  final List<double>? key;

  /// The factors of the water's colour and of its depth, and the web of light
  /// on the ground under it, as [SurfaceLight] has them.
  final List<double> water;
  final double waterDepth, caustics, causticCells, causticSpeed;

  /// The sun, the sky above and at the horizon and the light from the ground.
  final List<double> sun, zenith, horizon, ground;

  /// The direction towards the sun, or null for that of the scene's shadow
  /// light. With [sideOfScene] it gives the height alone, and the sun stands on
  /// the side of that light where the scene has one.
  final List<double>? toward;
  final bool sideOfScene;

  /// The luminance that the open shade has in the baked maps. A darker place
  /// sees less of the sky.
  final double shade;

  /// The share of the baked colour in the shade, which stands for the light
  /// that blocks send back, and the greatest luminance of that light.
  final double bounce, most;

  /// The factor of the scene's own lamps and the share of the sun on
  /// characters.
  final double lamps, faces;

  /// The factors of the reflected sky, of the highlights, of the relief and of
  /// the light through leaves.
  final double sky, highlights, relief, through;

  /// The units of length of leaves that take most of the sunlight that falls
  /// through them.
  final double leafDepth;

  /// The least light of a place in the baked map as a share of the scene's open
  /// shade, up to 0.99, in the colour of the horizon. A map can hold the shadow of
  /// a thing that is gone in the story, which is black without it.
  final double unlit;

  /// The share of a light that a character's own shadow takes, the steps of
  /// that shadow and 0 for a smooth one, and the share by which the hues of
  /// the sun and of the sky tint the light of its rig.
  final double skinShade, skinLevels, skinTint;

  /// The factor of the light of the sky on characters, which their rig does not
  /// change. With it they can be seen from sides that no shot of the game shows.
  final double faceShade;

  /// The cells of the blocky shadows per unit of length, 0 for smooth edges.
  final double cells;

  /// The cells and the levels of the light of lamps, as
  /// [SurfaceLight.lampCells] and [SurfaceLight.lampStep].
  final double lampCells, lampStep;

  /// The factor of the light of glowing blocks ([LampValues]) and the share of
  /// it on characters.
  final double blocks, faceBlocks;

  /// The factors of the colour of that light, as a scene has torches of a
  /// colour of its own.
  final List<double> blocksTint;

  /// The factor of the lights that the scene gives its characters alone. The
  /// sky and the lamps around them give the rest.
  final double rig;

  /// The share by which the scene's own mist takes the hue of the [horizon].
  final double mist;

  /// The share of the scene's own mist that stays.
  final double mistShare;

  /// The factor of the colour of the baked light, 1 for the original one, and
  /// the share of its hue in the light of the sky, which keeps the colour that
  /// a place is known for.
  final double rich, ownHue;

  /// The factor of the light that deep water sends back in its own colour.
  final double waterGlow;

  /// The factor of [LampValues.reach].
  final double reach;

  /// How much more red than blue the light of a lamp is in the baked maps, as
  /// a share of the red, from which [warmth] holds. A negative number takes
  /// all baked light as the light of lamps, as in a scene at night.
  final double lampHue;

  /// The share of the warm light in the baked maps that stays where no sun
  /// and no glowing block explains it, as the light of a lamp.
  final double warmth;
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
