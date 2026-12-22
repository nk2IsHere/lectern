// The values of the fog for one scene, the section `fog` of the mod's
// look/scenes.yml.
import 'dart:math' as math;

/// The values of the fog. A new object has no fog.
class FogValues {
  double density = 0, sceneShare = 0, heightFalloff = 0, distance = 100;
  double cover = 0, sky = 1, ambient = 0;
  double sun = 0, open = 1, whiten = 0, anisotropy = 0;
  double lamps = 0, largest = 60;

  /// The height up to which the air has the full density, or null for the
  /// camera's height.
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
      case 'cover':
        cover = value;
      case 'sky':
        sky = value;
      case 'ambient':
        ambient = value;
      case 'sun':
        sun = value;
      case 'open':
        open = value;
      case 'whiten':
        whiten = value;
      case 'anisotropy':
        anisotropy = value.clamp(-0.95, 0.95);
      case 'lamps':
        lamps = value;
      case 'largest_lamp':
        largest = value;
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
    final sum = density + sceneShare * fog * math.ln2 * opacity * near;
    return sum < _densest ? sum : _densest;
  }

  /// The largest scattering per metre, at which 10 metres of air show half
  /// of the light that they receive.
  static const _densest = 0.07;
}
