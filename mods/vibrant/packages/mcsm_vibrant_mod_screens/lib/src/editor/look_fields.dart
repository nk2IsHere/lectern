// The values that the look's editor shows, with their names and ranges.
import 'weather_fields.dart';

/// The scenes that a value acts in. The light of the older games' scenes is
/// baked into their textures, and the look relights them.
enum FieldUse { all, live, baked }

/// A value of the look in the editor. [key] is `section.name` as in the files
/// of the moods.
sealed class LookField {
  const LookField(this.key, this.label, this.help, {this.use = FieldUse.all});
  final String key, label, help;
  final FieldUse use;

  bool usedIn({required bool baked}) => switch (use) {
    FieldUse.all => true,
    FieldUse.live => !baked,
    FieldUse.baked => baked,
  };
}

/// A number from [least] to [most]. A [curve] over 1 gives small numbers more
/// of the slider.
class NumberField extends LookField {
  const NumberField(
    super.key,
    super.label,
    super.help, {
    super.use,
    this.least = 0,
    this.most = 2,
    this.standard = 1,
    this.curve = 1,
    this.digits = 2,
  });
  final double least, most, standard, curve;
  final int digits;
}

/// A colour in linear light whose brightness goes up to [most].
class ColourField extends LookField {
  const ColourField(
    super.key,
    super.label,
    super.help, {
    super.use,
    this.most = 2,
    this.standard = const [1, 1, 1],
  });
  final double most;
  final List<double> standard;
}

/// A value that is on or off, as 1 and 0 or as true and false.
class SwitchField extends LookField {
  const SwitchField(
    super.key,
    super.label,
    super.help, {
    super.use,
    this.words = false,
    this.standard = false,
  });

  /// Whether the file has `true` and `false`.
  final bool words, standard;
}

/// One of the words [choices].
class ChoiceField extends LookField {
  const ChoiceField(
    super.key,
    super.label,
    super.help, {
    super.use,
    required this.choices,
    required this.standard,
  });
  final List<String> choices;
  final String standard;
}

/// The direction towards the sun as a vector, which the editor shows as a
/// height and a compass direction.
class DirectionField extends LookField {
  const DirectionField(super.key, super.label, super.help, {super.use});
}

const _live = FieldUse.live, _baked = FieldUse.baked;

/// Every value of the editor.
const lookFields = <LookField>[
  ...weatherFields,
  NumberField(
    'light.sun_height',
    'Height',
    'The degrees over the horizon. 0 keeps the place that the scene gives '
        'the sun.',
    use: _live,
    most: 90,
    standard: 0,
    digits: 0,
  ),
  NumberField(
    'light.sun_turn',
    'Turn',
    'The degrees by which the sun stands further around.',
    use: _live,
    least: -180,
    most: 180,
    standard: 0,
    digits: 0,
  ),
  NumberField(
    'light.sun',
    'Strength',
    'The factor of the sun or of the moon.',
    use: _live,
    most: 5,
  ),
  ColourField(
    'light.sun_tint',
    'Colour',
    'The factors of the colour that the scene gives the sun.',
    use: _live,
    most: 2.5,
  ),
  DirectionField(
    'relight.toward',
    'Position',
    'The place of the sun that relights the scene. Without one the look '
        'takes it from the scene.',
    use: _baked,
  ),
  ColourField(
    'relight.sun',
    'Colour',
    'The light of the sun that relights the scene.',
    use: _baked,
    most: 16,
    standard: [3, 2.4, 1.7],
  ),
  NumberField(
    'sky.share',
    'New Sky',
    'The share of the original sky that these colours replace.',
    most: 1,
    standard: 0,
  ),
  ColourField('sky.zenith', 'Above', 'The colour above.', most: 3),
  ColourField('sky.horizon', 'Horizon', 'The colour at the horizon.', most: 3),
  NumberField(
    'sky.blend',
    'Blend',
    'The height over the horizon in which the two colours blend.',
    least: 0.01,
    standard: 0.25,
  ),
  ColourField(
    'sky.warm',
    'Glow at the Sun',
    'The colour at the horizon on the side of the sun.',
    most: 4,
    standard: [1, 0.45, 0.2],
  ),
  NumberField(
    'sky.warm_share',
    'Glow Strength',
    'The strength of that colour. Orange over a blue sky turns grey in '
        'between when it is high.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'sky.warm_width',
    'Glow Width',
    'The degrees to each side of the sun at which half of it is left.',
    least: 5,
    most: 170,
    standard: 60,
    digits: 0,
  ),
  NumberField(
    'sky.warm_height',
    'Glow Height',
    'Its height over the horizon.',
    least: 0.01,
    most: 1,
    standard: 0.2,
  ),
  NumberField(
    'sky.halo',
    'Halo',
    'The strength of the light around the disc of the sun or the moon.',
    most: 4,
    standard: 0,
  ),
  NumberField(
    'sky.halo_size',
    'Halo Size',
    '1 reaches about 15 degrees.',
    least: 0.1,
    most: 5,
  ),
  ColourField('sky.halo_colour', 'Halo Colour', 'The colour of the halo.'),
  ColourField(
    'sky.disc',
    'Disc',
    'The factors of the disc of the sun or the moon.',
    most: 6,
  ),
  NumberField('sky.stars', 'Stars', 'The brightness of the stars.', most: 10),
  SwitchField(
    'sky.clouds',
    'Block Clouds',
    'Clouds of solid blocks in the place of the original ones.',
  ),
  ColourField(
    'sky.cloud_sun',
    'Clouds in the Light',
    'The colour of the sides of the clouds.',
    most: 4,
  ),
  ColourField(
    'sky.cloud_shade',
    'Clouds from Below',
    'The colour of their underside.',
    most: 3,
  ),
  NumberField(
    'sky.haze',
    'Distance Haze',
    'The share of the sky\'s colour that a thing takes per 100 metres.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'sky.haze_from',
    'Haze From',
    'The distance in metres at which that haze starts.',
    most: 400,
    standard: 40,
    digits: 0,
  ),
  NumberField(
    'sky.light',
    'Sky in the Shade',
    'The share of the sky\'s hue in the light of the shade and of the air.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'fog.density',
    'Density',
    'The light that the air scatters. More of it makes shafts visible and '
        'dark places grey.',
    most: 0.08,
    standard: 0,
    curve: 3,
    digits: 4,
  ),
  NumberField(
    'fog.sun',
    'Sun in the Air',
    'The strength of the shafts of the sun and of spotlights.',
    most: 30,
    standard: 0,
    curve: 2,
  ),
  NumberField(
    'fog.shafts',
    'Beams',
    'The strength of the light where it falls between shade, as through '
        'leaves or a window. 0 leaves the air as an even haze.',
    most: 6,
    standard: 0,
  ),
  NumberField(
    'fog.even',
    'Haze Beside Beams',
    'The share of the sun that air in the open keeps.',
    most: 1,
  ),
  NumberField(
    'fog.cells',
    'Steps',
    'The width in metres of the steps of a beam, 0 for smooth ones.',
    standard: 0,
  ),
  NumberField(
    'fog.hides',
    'Hides What Is Behind',
    'At 0 the air only adds light and dark places stay dark.',
    most: 1,
  ),
  NumberField(
    'fog.start',
    'Starts At',
    'The distance in metres from the camera at which the air begins.',
    most: 40,
    standard: 0,
    curve: 2,
    digits: 1,
  ),
  ColourField(
    'fog.sun_tint',
    'Colour of Beams',
    'The factors of the colour that the sun gives the beams.',
    most: 3,
  ),
  NumberField(
    'fog.clear',
    'Clear Air',
    'The part of that light that the air leaves out. It keeps the places '
        'far from the sun clear.',
    standard: 0,
  ),
  NumberField(
    'fog.rays',
    'Rays',
    'How strongly clouds or waves cut the light into rays.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'fog.ray_width',
    'Ray Width',
    'In metres, about 2 under water and 24 under clouds.',
    least: 0.1,
    most: 60,
    standard: 2,
    curve: 2,
    digits: 1,
  ),
  NumberField(
    'fog.anisotropy',
    'Forward Glow',
    'Higher values keep the glow closer to the sun.',
    most: 0.95,
    standard: 0,
  ),
  ColourField(
    'fog.colour',
    'Fog Colour',
    'The factors of the colour of the fog, which is that of the shade.',
    most: 4,
  ),
  NumberField(
    'fog.ambient',
    'Fog Brightness',
    'The light from all sides in the air. At 0 the fog only darkens.',
    most: 6,
    standard: 0,
  ),
  NumberField(
    'fog.flash',
    'Lightning in the Fog',
    'The share by which the light of the scene\'s sky, such as lightning, '
        'lights the fog, the dust and the rain.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'fog.lamps',
    'Lamps in the Air',
    'The halo in the air around lamps and torches.',
    most: 10,
    standard: 0,
    curve: 2,
  ),
  NumberField(
    'fog.lamp_shafts',
    'Shafts of Lamps',
    'Spreads the halo of a lamp, so that things before it cut shafts.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'fog.smoke',
    'Drifting Smoke',
    'Lets the air drift in clouds. At 0 it is even.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'fog.height_falloff',
    'Stays Low',
    'Higher values keep the air near the ground.',
    most: 0.5,
    standard: 0,
    curve: 2,
    digits: 3,
  ),
  NumberField(
    'fog.distance',
    'Distance',
    'The depth in metres at which this air stops growing.',
    least: 2,
    most: 500,
    standard: 100,
    digits: 0,
  ),
  NumberField(
    'fog.far',
    'Up to the Horizon',
    'How dense this air is behind that depth, over mountains and the sky at the horizon.',
    most: 4,
    standard: 0,
  ),
  NumberField(
    'fog.sky',
    'Before the Sky',
    'The share of the air in front of the sky and the clouds.',
    most: 1,
  ),
  NumberField(
    'fog.scene_share',
    'Original Fog',
    'The share of the scene\'s own fog that adds to the density.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'fog.whiten',
    'Whiter Shafts',
    'The part of the sun\'s colour that turns to grey in the air.',
    most: 1,
    standard: 0,
  ),
  ColourField(
    'fog.beam',
    'Light From Above',
    'A light that only the air shows, for places without a sun of their '
        'own.',
    most: 20,
    standard: [0, 0, 0],
  ),
  ColourField(
    'light.ambient',
    'Light in the Shade',
    'The factors of the light that the scene has in the shade.',
    use: _live,
    most: 5,
  ),
  NumberField(
    'light.occlusion',
    'Contact Shadows',
    'How dark the seams are where blocks, plants and characters touch.',
    most: 4,
  ),
  NumberField(
    'relight.shade',
    'Light in the Shade',
    'The strength of the light from the sky.',
    use: _baked,
    least: 0.01,
    most: 2,
    standard: 0.25,
  ),
  ColourField(
    'relight.zenith',
    'From Above',
    'The light of the sky from above. A new sky gives it its hue.',
    use: _baked,
    standard: [0.2, 0.25, 0.4],
  ),
  ColourField(
    'relight.horizon',
    'From the Sides',
    'The light of the sky from the horizon.',
    use: _baked,
    standard: [0.3, 0.3, 0.35],
  ),
  ColourField(
    'relight.ground',
    'From the Ground',
    'The light that the ground throws up.',
    use: _baked,
    standard: [0.08, 0.08, 0.05],
  ),
  NumberField(
    'relight.bounce',
    'Baked Light',
    'The share of the light that the original game baked into the scene.',
    use: _baked,
    most: 1,
    standard: 0.5,
  ),
  NumberField(
    'relight.most',
    'Baked Light at Most',
    'The brightness that this light reaches at most.',
    use: _baked,
    most: 10,
    curve: 2,
  ),
  NumberField(
    'relight.unlit',
    'Baked Light at Least',
    'The least light of black places, such as the shadow of a thing that is gone.',
    use: _baked,
    most: 0.99,
  ),
  NumberField(
    'relight.rich',
    'Rich Textures',
    'The strength of the textures\' colours.',
    use: _baked,
    most: 3,
  ),
  NumberField(
    'relight.own_hue',
    'Original Hue',
    'The share of the hue that the original light has.',
    use: _baked,
    most: 1,
    standard: 0,
  ),
  NumberField(
    'relight.water',
    'Water Glow',
    'How strongly deep water shows its own colour.',
    use: _baked,
    most: 8,
  ),
  NumberField(
    'relight.mist',
    'Original Mist',
    'The share of the original mist cards.',
    use: _baked,
    most: 1,
    standard: 0,
  ),
  NumberField(
    'relight.mist_share',
    'Original Fog',
    'The share of the original fog.',
    use: _baked,
    most: 1,
  ),
  NumberField(
    'light.blocks',
    'Glowing Blocks',
    'The light that lamps, torches and lava throw around them.',
    most: 8,
    curve: 2,
  ),
  ColourField(
    'relight.blocks_tint',
    'Colour of Glowing Blocks',
    'The factors of the colour of torches and glowing blocks.',
    use: _baked,
  ),
  NumberField(
    'bloom.cells',
    'Square Glow',
    'The squares of the glow down the height of the frame. 0 is a smooth glow.',
    most: 270,
    standard: 0,
  ),
  NumberField(
    'light.lamp_step',
    'Levels of Light',
    'The step between two levels of the light of lamps. 0 is a smooth light.',
    most: 0.99,
    standard: 0,
  ),
  NumberField(
    'light.lamp_cells',
    'Squares of Light',
    'The squares of the light of lamps along a block.',
    most: 16,
    standard: 0,
  ),
  ColourField(
    'light.lamps_tint',
    'Colour of the Scene\'s Lamps',
    'The factors of the colour of the lights that the scene has itself.',
    use: _live,
    most: 5,
  ),
  NumberField(
    'light.lamps',
    'Lamps of the Scene',
    'The factor of the lights that the scene has itself.',
    use: _live,
    most: 4,
  ),
  NumberField(
    'light.emissive',
    'Windows and Lamps',
    'How bright the surfaces are that the game makes glow.',
    use: _live,
    most: 6,
  ),
  NumberField(
    'relight.lamps',
    'Lamps of the Scene',
    'The factor of the lamps in the baked light.',
    use: _baked,
    most: 5,
  ),
  NumberField(
    'relight.warmth',
    'Warm Lamps',
    'The strength of the baked light that is warm like that of lamps.',
    use: _baked,
    most: 5,
    standard: 0.5,
  ),
  NumberField(
    'relight.reach',
    'Reach of Lamps',
    'The factor of the distance that lamps light.',
    use: _baked,
    least: 0.1,
    most: 4,
  ),
  NumberField(
    'relight.lamp_hue',
    'Lamp Hue',
    'How far the hue of lamps goes towards orange.',
    use: _baked,
    least: -1,
    most: 1,
    standard: 0.2,
  ),
  NumberField(
    'light.rig',
    'Stage Lights',
    'The lights that a scene gives its characters alone.',
  ),
  NumberField(
    'light.faces',
    'Light in the Shade',
    'The light on characters that no lamp and no sun reaches.',
    use: _live,
  ),
  NumberField(
    'relight.faces_shade',
    'Light in the Shade',
    'The light on characters that no lamp and no sun reaches.',
    use: _baked,
    most: 5,
    standard: 0,
  ),
  NumberField(
    'relight.faces',
    'Sun on Characters',
    'The share of the sunlight on characters.',
    use: _baked,
    most: 1,
    standard: 0,
  ),
  NumberField(
    'relight.faces_tint',
    'Hue of the Sky',
    'The share of the sky\'s hue on characters.',
    use: _baked,
    most: 1,
    standard: 0,
  ),
  NumberField(
    'light.faces_blocks',
    'Glowing Blocks',
    'The share of the light of glowing blocks on characters.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'shadow.cast',
    'Shadow on the Ground',
    'The share of a lamp\'s light that the shadow of a character takes from '
        'the ground and the walls.',
    use: _baked,
    most: 1,
    standard: 0.7,
  ),
  NumberField(
    'light.skin_occlusion',
    'Dark Seams on Skin',
    'The contact shadows on characters. More than 0.3 makes dark patches on '
        'faces.',
    most: 1,
  ),
  NumberField(
    'shadow.skin',
    'Own Shadow',
    'The share of a light that hair, head and arms take from the skin below '
        'them.',
    most: 1,
    standard: 0.35,
  ),
  NumberField(
    'exposure.compensation',
    'Brightness',
    'In stops, where 1 is twice the light.',
    least: -3,
    most: 3,
    standard: 0,
  ),
  NumberField(
    'grade.share',
    'New Grading',
    'The share of the original colour curves and dark corners that the '
        'values below replace.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'grade.contrast',
    'Contrast',
    'The contrast around a middle grey.',
    least: 0.5,
  ),
  NumberField(
    'grade.saturation',
    'Colour',
    'The strength of all colours.',
    least: 0,
  ),
  NumberField(
    'grade.shoulder',
    'Soft White',
    'The brightness from which colours bend towards white.',
    least: 0.05,
    most: 0.95,
    standard: 0.5,
  ),
  ColourField(
    'grade.lift',
    'Black',
    'The light of black.',
    most: 0.1,
    standard: [0, 0, 0],
  ),
  NumberField(
    'exposure.adaptation',
    'Eye Adaptation',
    'How far dark and bright views move towards the middle.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'bloom.strength',
    'Strength',
    'The bloom that is added to the frame.',
    most: 3,
    standard: 0,
  ),
  NumberField(
    'bloom.glow',
    'Glowing Blocks',
    'The bloom of lamps and glowing blocks.',
    most: 10,
    standard: 0,
    curve: 2,
  ),
  NumberField(
    'bloom.core',
    'Brighter Lamps',
    'How much brighter a glowing surface gets itself.',
    most: 20,
    standard: 0,
    curve: 2,
  ),
  NumberField(
    'bloom.white',
    'White Core',
    'Lets a strong coloured glow end white in its middle.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'bloom.highlights',
    'Highlights',
    'The bloom of the sun on metal and water.',
    standard: 0,
  ),
  NumberField(
    'light.highlights',
    'Shine',
    'The strength of highlights of the sun and of lamps.',
    most: 4,
  ),
  NumberField(
    'light.sky',
    'Mirrored Sky',
    'The strength of the sky that surfaces mirror.',
    most: 3,
  ),
  NumberField(
    'light.relief',
    'Relief',
    'The depth of joints and weaves in the textures.',
  ),
  NumberField(
    'light.through',
    'Light Through Leaves',
    'The light that shines through leaves.',
    most: 4,
  ),
  ColourField(
    'water.tint',
    'Water Colour',
    'The factors of the colour of the water.',
  ),
  NumberField(
    'water.depth',
    'Water Depth',
    'Lower values make the water clearer.',
    least: 0.05,
    most: 4,
  ),
  NumberField(
    'water.caustics',
    'Caustics',
    'The web of sunlight on the ground under water.',
    most: 4,
  ),
  ChoiceField(
    'shadow.style',
    'Shadows',
    'Blocky shadows step with the texels of the textures.',
    choices: ['blocky', 'crisp', 'soft'],
    standard: 'soft',
  ),
  SwitchField(
    'bounce.on',
    'On',
    'Computes the light that blocks throw on each other.',
    words: true,
  ),
  NumberField(
    'bounce.strength',
    'Strength',
    'The strength of this light.',
    most: 4,
  ),
  NumberField(
    'bounce.mood',
    'Follows the Scene',
    'The share of the scene\'s own brightness that it keeps.',
    most: 1,
    standard: 0,
  ),
  NumberField(
    'bounce.sun',
    'From the Sun',
    'The factor of the sunlight that blocks throw on.',
    most: 4,
  ),
  NumberField(
    'bounce.glow',
    'From Glowing Blocks',
    'The factor of the light of glowing blocks.',
    most: 4,
  ),
  NumberField(
    'bounce.sky',
    'Hue of the Sky',
    'The share of the sky\'s hue in the open.',
    most: 1,
    standard: 0,
  ),
];
