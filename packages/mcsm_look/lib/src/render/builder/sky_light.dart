// The light that a scene of clustered lights gives its own dome. The dome is in
// a light group of its own.
import '../constant_block.dart' show keyEnum;
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';
import '../sky_paint.dart';
import 'block_lights.dart' show BlockLight;
import 'effect_look_light.dart' show linearLight;
import 'effect_passes.dart';

/// The start of the name of a dome's agent and the names after it of agents
/// that are no dome.
const _dome = 'obj_skydome', _others = ['Stars', 'Soluna', 'Cloud'];

/// The strength of the lights on a dome over the brightness of a sky as moods
/// have it, and the power of that brightness over the strength. Night has about
/// a seventh of the strength of day there and a twentieth of its brightness.
const _scale = 4.0, _power = 1.5;

/// Gives [sky] the light of [f]'s scene on its dome.
void takeDomeLight(BuildFrame f, SkyPaint sky) {
  final group = _groupOf(f);
  if (group == null) return;
  final all = f.sceneLights;
  var r = 0.0, g = 0.0, b = 0.0;
  for (var k = 0; k < all.length; k++) {
    final l = all[k];
    // The look's own lamps are in every group.
    if (l is BlockLight ||
        l.groups & (1 << group) == 0 ||
        !lightActive(l, 0, false)) {
      continue;
    }
    // A light with a place reaches about a half of the dome.
    final lit =
        l.intensity *
        l.dimmer *
        l.diffuse *
        (l.type >= LightType.ambient ? 1.0 : 0.5);
    r += linearLight(l.colour[0]) * lit;
    g += linearLight(l.colour[1]) * lit;
    b += linearLight(l.colour[2]) * lit;
  }
  sky.takeLight(r, g, b, step: f.source.step, scale: _scale, power: _power);
}

/// The place of the dome's agent in the last frame's list, whose length it had.
int _at = -1, _of = -1;

int? _groupOf(BuildFrame f) {
  final agents = f.source.agents;
  if (agents.length != _of || _at >= 0 && !agents[_at].name.startsWith(_dome)) {
    _of = agents.length;
    _at = -1;
    for (var k = 0; k < agents.length && _at < 0; k++) {
      final name = agents[k].name;
      if (name.startsWith(_dome) && !_isOther(name)) _at = k;
    }
  }
  if (_at < 0 || !agents[_at].visible) return null;
  return lightGroup(keyEnum(agents[_at].keys, 'Render EnvLight Group', 0));
}

bool _isOther(String name) {
  for (var k = 0; k < _others.length; k++) {
    if (name.startsWith(_others[k], _dome.length)) return true;
  }
  return false;
}
