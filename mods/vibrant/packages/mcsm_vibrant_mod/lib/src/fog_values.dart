// The values of the fog for one scene, the section `fog` of the mod's
// look/scenes.yml.
import 'dart:math' as math;

/// The values of the fog. A new object has no fog.
class FogValues {
  double density = 0, sceneShare = 0, heightFalloff = 0, distance = 100;
  double sky = 1, ambient = 0;

  /// The density of the air behind [distance] as a factor of the one before it,
  /// up to 4. That air goes on to the horizon with the light from all sides.
  /// Without it the furthest things have the least air.
  double far = 0;

  /// The share by which [ambient] follows the light that the scene gives its
  /// sky, up to 1.
  double flash = 0;
  double sun = 0, whiten = 0, anisotropy = 0;
  List<double> sunTint = const [1, 1, 1];
  double lamps = 0, largest = 60;

  /// How far the lamps shine into the air, up to 1, and the share of the air
  /// that drifts in clouds.
  double lampShafts = 0, smoke = 0;

  /// The strength of the sun in its beams, which are lit air beside air in
  /// shade, 0 for one light in all of the air, and the depth in metres at which the air has half of its
  /// density.
  double shafts = 0, start = 0;

  /// The share of the sun that air in the open keeps with [shafts], the width
  /// of the steps of a beam in metres and the share by which the air hides what
  /// is behind it.
  double even = 1, cells = 0, hides = 1;

  /// The light of the sun in the air that stays dark, as a factor of the mean
  /// over all directions.
  double clear = 0;

  /// The strength of the rays that waves of water above make of the beams,
  /// up to 1, and their width in metres.
  double rays = 0, rayWidth = 2;

  /// The factors of the colour that the light from all sides has in the air.
  /// A strong colour takes the place of that light's own hue ([inLight]).
  List<double> colour = const [1, 1, 1];

  /// A light from far above that only the air shows, and the direction
  /// towards it.
  List<double> beam = const [0, 0, 0], beamFrom = const [0, 1, 0];

  /// The height up to which the air has the full density, or null for the
  /// lowest height of the camera so far in the scene.
  double? base;

  /// Sets the value [name] of the section. Returns false for a name that the
  /// section does not have.
  bool set(String name, double value) {
    switch (name) {
      case 'density':
        density = value;
      case 'scene_share':
        sceneShare = value;
      case 'height_falloff':
        heightFalloff = value;
      case 'base':
        base = value;
      case 'distance':
        distance = math.max(value, 2);
      case 'sky':
        sky = value;
      case 'far':
        far = value.clamp(0, 4);
      case 'ambient':
        ambient = value;
      case 'flash':
        flash = value.clamp(0, 1);
      case 'sun':
        sun = value;
      case 'clear':
        clear = math.max(value, 0);
      case 'shafts':
        shafts = value.clamp(0, 8);
      case 'even':
        even = value.clamp(0, 1);
      case 'cells':
        cells = math.max(value, 0);
      case 'hides':
        hides = value.clamp(0, 1);
      case 'start':
        start = math.max(value, 0);
      case 'whiten':
        whiten = value;
      case 'anisotropy':
        anisotropy = value.clamp(-0.95, 0.95);
      case 'lamps':
        lamps = value;
      case 'lamp_shafts':
        lampShafts = value.clamp(0, 1);
      case 'smoke':
        smoke = value.clamp(0, 1);
      case 'largest_lamp':
        largest = value;
      case 'rays':
        rays = value.clamp(0, 1);
      case 'ray_width':
        rayWidth = math.max(value, 0.1);
      default:
        return false;
    }
    return true;
  }

  /// The factor of [ambient] in a frame whose scene gives its sky [light] times
  /// the light for which the look's sky was made.
  double lit(double light) => 1 + flash * (light - 1);

  /// The part [i] of the colour that air of [colour] has in the light [light].
  /// The further the colour is from grey, the less it takes of the hue of the
  /// light, else a red fog in the blue light of a night would be black.
  double inLight(List<double> light, int i) {
    final most = math.max(colour[0], math.max(colour[1], colour[2]));
    if (most <= 0) return 0;
    final least = math.min(colour[0], math.min(colour[1], colour[2]));
    final strong = 1 - least / most;
    final grey = 0.3 * light[0] + 0.59 * light[1] + 0.11 * light[2];
    return colour[i] * (light[i] + (grey - light[i]) * strong);
  }

  /// Sets the value [name] of the section to a colour or a direction. Returns
  /// false for a name that the section does not have as one.
  bool setVector(String name, List<double> value) {
    switch (name) {
      case 'sun_tint':
        sunTint = value;
      case 'colour':
        colour = value;
      case 'beam':
        beam = value;
      case 'beam_from':
        final [x, y, z] = value;
        final long = math.sqrt(x * x + y * y + z * z);
        if (long > 0) beamFrom = [x / long, y / long, z / long];
      default:
        return false;
    }
    return true;
  }

  /// Returns the scattering per metre for a scene whose own fog has the
  /// density [fog] in powers of 2 per metre from the distance [start] on, up
  /// to the opacity [opacity].
  double scatteringOf(double fog, double start, double opacity) {
    // A scene whose fog starts far away has clear air near the camera.
    final near = start > 0 ? 10 / (10 + start) : 1.0;
    final scene = sceneShare * fog * math.ln2 * opacity * near;
    final left = math.max(_densest - density, 0.0);
    return density + (scene < left ? scene : left);
  }

  /// The scattering per metre up to which the scene's own fog counts. 50
  /// metres of this air hide half of what is behind them.
  static const _densest = 0.014;
}
