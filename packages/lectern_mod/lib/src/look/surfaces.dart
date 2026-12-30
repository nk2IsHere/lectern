// The values that a look gives the materials of the game.

/// What a material of the sky draws. The order is the one of the numbers that
/// the shaders read.
enum SkyPart { none, dome, clouds, disc, stars, halo }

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
  /// the look lights anew.
  final bool dust;

  /// The units by which the particles of this texture stand nearer to the camera
  /// and lower than in their own place. The flame of a torch then burns before
  /// its head, whose colours a look shows.
  final double nearer, lower;

  /// The part of the sky that the material draws while the look has a sky of
  /// its own.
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

/// The values of a look for every material. An entry takes a material when one
/// of its patterns fits the whole name of the base texture, in which `*` stands
/// for any text. The first entry that takes one wins.
final class SurfaceTable {
  // alloc-cold: once per change of the options.
  SurfaceTable({
    required this.fallback,
    this.materials = const [],
    this.meshes = const [],
  }) : _materials = [
         for (final m in materials) ([for (final p in m.$1) _pattern(p)], m.$2),
       ],
       _meshes = [
         for (final m in meshes) ([for (final p in m.$1) _pattern(p)], m.$2),
       ];

  /// The values of a texture that no entry takes.
  final SurfaceValues fallback;

  /// The entries with their patterns.
  final List<(List<String>, SurfaceValues)> materials;

  /// The meshes that are lamps by their name, whatever their texture is.
  final List<(List<String>, LampValues)> meshes;

  final List<(List<RegExp>, SurfaceValues)> _materials;
  final List<(List<RegExp>, LampValues)> _meshes;
  final _byTexture = <String, SurfaceValues>{};

  /// The values of a material with the base texture [name].
  SurfaceValues ofTexture(String name) => _byTexture[name] ??= _find(name);

  // alloc-cold: once per texture.
  SurfaceValues _find(String name) {
    for (final (patterns, values) in _materials) {
      if (patterns.any((p) => p.hasMatch(name))) return values;
    }
    return fallback;
  }

  // alloc-cold: once per primitive of an agent.
  /// The light of the mesh [mesh], or null.
  LampValues? lampOfMesh(String mesh) {
    for (final (patterns, lamp) in _meshes) {
      if (patterns.any((p) => p.hasMatch(mesh))) return lamp;
    }
    return null;
  }

  static RegExp _pattern(String p) =>
      RegExp('^${p.split('*').map(RegExp.escape).join('.*')}\$');
}
