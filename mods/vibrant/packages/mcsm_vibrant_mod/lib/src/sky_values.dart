// The values of the sky for one mood, the section `sky` of its file, and what
// they give the light of the scene.
import 'dart:math' as math;

import 'package:lectern_mod/look.dart' show SkyColours;

/// The values of the sky and of the far distance. A new object changes
/// nothing.
class SkyValues {
  /// The share of the shipped sky that the look's colours replace, and the
  /// height over the horizon in which the two colours blend.
  double share = 0, blend = 0.25;
  List<double> zenith = const [0, 0, 0], horizon = const [0, 0, 0];

  /// The colour at the horizon on the side of the sun, its strength, the
  /// degrees on each side of the sun at which half of it is left and its height
  /// over the horizon.
  List<double> warm = const [0, 0, 0];
  double warmShare = 0, warmWidth = 60, warmHeight = 0.2;

  /// The strength of the halo around the disc of the sun or the moon, its
  /// colour and its size, where 1 reaches about 15 degrees.
  double halo = 0, haloSize = 1;
  List<double> haloColour = const [1, 1, 1];

  /// The factors of the disc's colours and the brightness of the stars.
  List<double> disc = const [1, 1, 1];
  double stars = 1;

  /// Whether the clouds are solid blocks with the colours [cloudSun] of their
  /// sides in the light and [cloudShade] of their underside.
  bool clouds = false;
  List<double> cloudSun = const [1, 1, 1], cloudShade = const [1, 1, 1];

  /// The share of the sky's colour that a thing takes per 100 metres behind
  /// [hazeFrom].
  double haze = 0, hazeFrom = 40;

  /// The share of the sky's hue in the light of the shade and of the air.
  double light = 0;

  /// The brightness of the scene's light on its own dome for which the colours
  /// were made, or 0 for the one at the scene's opening.
  double sceneLight = 0;

  /// Sets the value [name] of the section to a number. Returns false for a
  /// name that the section does not have as one.
  bool set(String name, double value) {
    switch (name) {
      case 'share':
        share = value.clamp(0, 1);
      case 'blend':
        blend = value.clamp(0.01, 2);
      case 'warm_share':
        warmShare = value.clamp(0, 1);
      case 'warm_width':
        warmWidth = value.clamp(5, 170);
      case 'warm_height':
        warmHeight = value.clamp(0.01, 2);
      case 'halo':
        halo = value;
      case 'halo_size':
        haloSize = value.clamp(0.1, 10);
      case 'stars':
        stars = value.clamp(0, 20);
      case 'clouds':
        clouds = value > 0;
      case 'haze':
        haze = value.clamp(0, 1);
      case 'haze_from':
        hazeFrom = value < 0 ? 0 : value;
      case 'light':
        light = value.clamp(0, 1);
      case 'scene_light':
        sceneLight = value < 0 ? 0 : value;
      default:
        return false;
    }
    return true;
  }

  /// Sets the value [name] of the section to a colour. Returns false for a
  /// name that the section does not have as one.
  bool setColour(String name, List<double> value) {
    switch (name) {
      case 'zenith':
        zenith = value;
      case 'horizon':
        horizon = value;
      case 'warm':
        warm = value;
      case 'halo_colour':
        haloColour = value;
      case 'disc':
        disc = value;
      case 'cloud_sun':
        cloudSun = value;
      case 'cloud_shade':
        cloudShade = value;
      default:
        return false;
    }
    return true;
  }

  /// The sky for the meshes and the haze of the scene [scene], or null for a
  /// mood that changes nothing.
  SkyColours? paintOf(String scene) => share <= 0 && halo <= 0 && haze <= 0
      ? null
      : SkyColours(
          scene: scene,
          sceneLight: sceneLight,
          zenith: zenith,
          horizon: horizon,
          blend: blend,
          share: share,
          warm: warm,
          warmShare: warmShare,
          // The power of (1 + cos a) / 2 that gives a half at the width.
          warmPower:
              math.log(0.5) /
              math.log(0.5 + 0.5 * math.cos(warmWidth * math.pi / 180)),
          warmHeight: warmHeight,
          haze: haze < 1 ? -math.log(1 - haze) / 100 : 1,
          hazeFrom: hazeFrom,
          halo: haloColour,
          haloStrength: halo,
          haloSize: haloSize,
          disc: disc,
          stars: stars,
          clouds: clouds && share > 0,
          cloudSun: cloudSun,
          cloudShade: cloudShade,
        );

  /// The mean colour around the horizon with the sun's side in it.
  List<double> get around => _mix(horizon, warm, 0.3 * warmShare);

  /// The colours of the light that a face turned up and one turned to the side
  /// take from the whole sky.
  List<double> get fromAbove => _mix(zenith, around, 0.4);
  List<double> get fromSides => _mix(around, zenith, 0.25);

  /// Returns the factors [own] of a light with the hue of [colour] in the place
  /// of theirs by the share [by] of the painted sky. Their brightness stays.
  List<double> tinted(List<double> own, List<double> colour, double by) {
    final grey = _grey(own), bright = _grey(colour), s = share * by;
    if (s <= 0 || bright <= 0) return own;
    return _mix(own, [for (final c in colour) c / bright * grey], s);
  }

  /// The factors that the sky gives the light of the shade and of the air.
  List<double> get tint => tinted(const [1, 1, 1], fromAbove, light);

  static double _grey(List<double> c) => 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2];

  static List<double> _mix(List<double> a, List<double> b, double t) => [
    for (var i = 0; i < 3; i++) a[i] + (b[i] - a[i]) * t,
  ];
}
