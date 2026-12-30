// The light that a look gives a scene.
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart'
    show FrameRole, TextureRef;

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
