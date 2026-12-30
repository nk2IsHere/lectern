// The topics of the look's editor. Each has sliders that change several values
// at once and opens the single values behind them.
import 'dart:math' as math;

import 'look_fields.dart';

/// A slider that multiplies values together. 1 is what the files have.
class QuickScale {
  const QuickScale(this.label, this.help, this.parts, {this.baked});
  final String label, help;

  /// The values of [parts] by key with the amount that a value of 0 gains for
  /// each step over 1. The first one gives the slider's place.
  final Map<String, double> parts;

  /// The same for scenes with baked light, or null for [parts].
  final Map<String, double>? baked;

  Map<String, double> partsFor({required bool baked}) =>
      baked ? this.baked ?? parts : parts;

  static const most = 4.0;

  /// The slider's place from 0 to 1 for the factor [f], a half for 1.
  static double placeOf(double f) => math.sqrt(f.clamp(0, most) / most);
  static double factorAt(double place) => place * place * most;

  /// The value of a part whose file has [base], with the factor [f].
  static double value(double base, double gain, double f) =>
      f <= 1 ? base * f : base * f + gain * (f - 1);

  /// The factor that makes [now] of [base].
  static double factorOf(double base, double gain, double now) {
    if (now <= base) return base <= 0 ? 1 : now / base;
    return base + gain <= 0 ? 1 : (now + gain) / (base + gain);
  }
}

/// A slider of the editor that is one of its values under a plain name.
class QuickField {
  const QuickField(this.key, {this.label, this.shows = const {}});
  final String key;
  final String? label;

  /// The least values of others without which a change of [key] shows nothing.
  /// The first change raises them.
  final Map<String, double> shows;
}

/// A slider from cool to warm for the colour [key], or [baked] in scenes with
/// baked light. 0 is what the files have.
class QuickWarmth {
  const QuickWarmth(this.label, this.help, this.key, {required this.baked});
  final String label, help, key, baked;

  // The powers of 2 of red and blue at the end of the slider.
  static const _red = 0.5, _blue = 1.0;

  static List<double> value(List<double> base, double warmth) => [
    base[0] * math.pow(2, _red * warmth),
    base[1],
    base[2] * math.pow(2, -_blue * warmth),
  ];

  /// The place of the slider that makes [now] of [base].
  static double warmthOf(List<double> base, List<double> now) {
    const least = 1e-4;
    double ratio(List<double> c) =>
        math.max(c[0], least) / math.max(c[2], least);
    final powers = math.log(ratio(now) / ratio(base)) / math.ln2;
    return (powers / (_red + _blue)).clamp(-1.0, 1.0);
  }
}

/// A part of the look with its sliders in [quick], each a [QuickScale], a
/// [QuickWarmth] or a [QuickField], and its single values, the common ones in [fields] and the
/// rest in [more].
class LookTopic {
  const LookTopic(
    this.title, {
    this.quick = const [],
    this.fields = const [],
    this.more = const [],
  });
  final String title;
  final List<Object> quick;
  final List<String> fields, more;

  /// The keys of all its values.
  Iterable<String> get keys => {
    for (final q in quick)
      if (q case QuickField(:final key)) key,
    ...fields,
    ...more,
  };
}

/// The field of the value [key].
LookField fieldOf(String key) => _byKey[key]!;
final _byKey = {for (final f in lookFields) f.key: f};

/// The topics in the order of the work on a scene, from the light to the
/// frame as a whole.
const lookTopics = [
  LookTopic(
    'Sun',
    quick: [
      QuickScale(
        'Sunlight',
        'How strong the sun or the moon is.',
        {'light.sun': 0.5},
        baked: {'relight.sun': 0.5},
      ),
      QuickWarmth(
        'Cool to Warm',
        'The hue of the sunlight, from blue to orange.',
        'light.sun_tint',
        baked: 'relight.sun',
      ),
    ],
    fields: ['light.sun_tint', 'relight.sun', 'sky.disc', 'sky.halo'],
    more: ['light.sun', 'sky.halo_size', 'sky.halo_colour'],
  ),
  LookTopic(
    'Shade',
    quick: [
      QuickScale(
        'Light in the Shade',
        'How bright everything is that the sun does not reach.',
        {'light.ambient': 0.3},
        baked: {'relight.shade': 0.1},
      ),
      QuickField('light.occlusion'),
    ],
    fields: [
      'light.ambient',
      'relight.zenith',
      'relight.horizon',
      'relight.bounce',
    ],
    more: [
      'relight.shade',
      'relight.ground',
      'relight.most',
      'relight.unlit',
      'relight.rich',
      'relight.own_hue',
      'shadow.style',
      'bounce.on',
      'bounce.strength',
      'bounce.mood',
      'bounce.sun',
      'bounce.glow',
      'bounce.sky',
    ],
  ),
  LookTopic(
    'Sky',
    quick: [QuickField('sky.warm_share', label: 'Sunset Glow')],
    fields: ['sky.zenith', 'sky.horizon', 'sky.warm', 'sky.stars'],
    more: [
      'sky.share',
      'sky.blend',
      'sky.warm_width',
      'sky.warm_height',
      'sky.clouds',
      'sky.cloud_sun',
      'sky.cloud_shade',
      'sky.light',
    ],
  ),
  LookTopic(
    'Fog',
    quick: [
      QuickScale(
        'Fog Amount',
        'How much fog stands in the air around the camera.',
        {'fog.density': 0.008, 'fog.ambient': 0.4, 'fog.hides': 0.3},
      ),
      QuickScale(
        'Distant Fog',
        'How much the distance fades into the colour of the sky.',
        {'sky.haze': 0.12},
        baked: {'sky.haze': 0.12, 'relight.mist': 0.2},
      ),
      QuickField('fog.far'),
      QuickField('fog.start'),
      QuickField('fog.height_falloff'),
      // Air without light of its own has no colour.
      QuickField(
        'fog.colour',
        shows: {'fog.density': 0.008, 'fog.ambient': 0.4, 'fog.hides': 0.36},
      ),
    ],
    fields: [
      'fog.density',
      'fog.ambient',
      'fog.hides',
      'fog.distance',
      'fog.far',
      'fog.smoke',
    ],
    more: [
      'sky.haze',
      'sky.haze_from',
      'fog.scene_share',
      'fog.sky',
      'relight.mist',
      'relight.mist_share',
    ],
  ),
  LookTopic(
    'Light Shafts',
    quick: [
      QuickScale(
        'Beam Strength',
        'How strongly sunlight and spotlights show in the air.',
        {'fog.sun': 2},
      ),
    ],
    fields: ['fog.shafts', 'fog.sun_tint', 'fog.even', 'fog.rays'],
    more: [
      'fog.sun',
      'fog.cells',
      'fog.ray_width',
      'fog.clear',
      'fog.anisotropy',
      'fog.whiten',
      'fog.beam',
    ],
  ),
  LookTopic(
    'Weather',
    quick: [
      QuickField('weather.embers'),
      QuickField('weather.dust'),
      QuickField('weather.rain'),
      QuickField('weather.wind_speed'),
    ],
    fields: ['fog.flash', 'weather.wind_direction', 'weather.gusts'],
    more: [
      'weather.embers_colour',
      'weather.embers_size',
      'weather.embers_rise',
      'weather.dust_colour',
      'weather.dust_size',
      'weather.dust_fall',
      'weather.rain_colour',
      'weather.rain_length',
    ],
  ),
  LookTopic(
    'Lamps',
    quick: [
      QuickScale(
        'Lamp Light',
        'How far lamps, torches and glowing blocks light what is around them.',
        {'light.blocks': 0.3, 'light.lamps': 0.3, 'fog.lamps': 0.3},
        baked: {'light.blocks': 0.3, 'relight.lamps': 0.3, 'fog.lamps': 0.3},
      ),
      QuickScale(
        'Glow',
        'How much lamps and glowing blocks shine themselves.',
        {'bloom.glow': 0.5, 'light.emissive': 0},
        baked: {'bloom.glow': 0.5, 'bloom.core': 0.3},
      ),
    ],
    fields: [
      'light.blocks',
      'relight.blocks_tint',
      'relight.warmth',
      'relight.lamp_hue',
    ],
    more: [
      'light.lamps',
      'light.lamps_tint',
      'relight.lamps',
      'relight.reach',
      'light.emissive',
      'fog.lamps',
      'fog.lamp_shafts',
      'bloom.glow',
      'bloom.core',
      'bloom.white',
      'bloom.cells',
      'light.lamp_step',
      'light.lamp_cells',
    ],
  ),
  LookTopic(
    'Characters',
    quick: [
      QuickScale(
        'Faces',
        'How bright characters are in the shade and at night.',
        {'light.faces': 0.3, 'light.rig': 0.3},
        baked: {'relight.faces_shade': 0.5, 'light.rig': 0.3},
      ),
    ],
    fields: ['light.rig', 'shadow.cast', 'shadow.skin'],
    more: [
      'light.faces',
      'relight.faces_shade',
      'relight.faces',
      'relight.faces_tint',
      'light.faces_blocks',
      'light.skin_occlusion',
    ],
  ),
  LookTopic(
    'Frame',
    quick: [
      QuickField('exposure.compensation'),
      QuickField('grade.contrast'),
      QuickField('grade.saturation'),
    ],
    fields: ['bloom.strength', 'grade.shoulder', 'grade.lift'],
    more: ['grade.share', 'exposure.adaptation', 'bloom.highlights'],
  ),
  LookTopic(
    'Blocks and Water',
    quick: [
      QuickScale(
        'Shine',
        'How strongly stone, metal and water mirror the light and the sky.',
        {'light.highlights': 0.3, 'light.sky': 0.3},
      ),
    ],
    fields: ['light.relief', 'light.through', 'water.tint', 'water.caustics'],
    more: ['light.highlights', 'light.sky', 'water.depth', 'relight.water'],
  ),
];

/// The values of the pad that places the sun.
const sunPadKeys = ['light.sun_height', 'light.sun_turn', 'relight.toward'];

/// The moods by the kind of place, for the row of buttons. A mood that no group
/// names comes last under `Other`. The time of day has a row of its own.
const moodGroups = {
  'Outdoors': [
    'bright_morning',
    'clear_noon',
    'bright_town',
    'red_desert',
    'golden_hour',
    'golden_ruins',
    'evening_forest',
    'violet_evening',
    'last_light',
    'red_dusk',
    'storm_dusk',
    'scorched_town',
    'lamp_night',
    'moon_night',
    'fair_night',
    'swamp_night',
  ],
  'Indoors': ['open_hall', 'late_hall', 'lamp_room', 'cave', 'deep_sea'],
  'Biomes': [
    'plains',
    'cherry_grove',
    'savanna',
    'desert',
    'badlands',
    'jungle',
    'taiga',
    'snowy_plains',
    'ice_spikes',
    'swamp',
    'mangrove_swamp',
    'dark_forest',
    'pale_garden',
    'mushroom_fields',
    'warm_ocean',
  ],
  'Caves': ['lush_caves', 'dripstone_caves', 'deep_dark', 'sulfur_caves'],
  'Nether': [
    'nether_wastes',
    'crimson_forest',
    'warped_forest',
    'soul_sand_valley',
    'basalt_deltas',
  ],
  'End': ['the_end', 'end_flash'],
};
