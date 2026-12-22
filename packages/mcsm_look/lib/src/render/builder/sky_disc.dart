// The disc of the sun or the moon in a scene's sky.
import 'dart:math' as math;

import '../frame_source.dart';

/// The agent of a disc that turns around the middle of the sky, and the
/// distance of the disc from the agent's place along its own -z.
const _turning = 'obj_skydomeSoluna', _away = 678.0;

/// The agents of the scenes whose disc stands in the agent's own place.
final _standing = RegExp('^obj_(sun|moon)[A-Z]');

/// The places of the discs' agents in the last frame's list with that list's
/// length and scene, to look for them only once a scene.
final _at = <int>[];
int _of = -1;
String? _scene;

/// Writes the unit direction from [eye] to the disc that [source] shows into
/// [out]. Returns false for a sky without one.
bool skyDisc(FrameSource source, List<double> eye, List<double> out) {
  final agents = source.agents;
  final scene = source is SceneFileSource
      ? (source as SceneFileSource).scene
      : null;
  if (agents.length != _of || scene != _scene || !_holds(agents)) {
    _find(agents);
    _of = agents.length;
    _scene = scene;
  }
  for (var k = 0; k < _at.length; k++) {
    final a = agents[_at[k]];
    if (!a.visible) continue;
    final m = a.world, away = a.name == _turning ? _away : 0.0;
    final x = m[12] - away * m[8] - eye[0];
    final y = m[13] - away * m[9] - eye[1];
    final z = m[14] - away * m[10] - eye[2];
    // alloc: the argument of dart:math's functions is a num
    final long = math.sqrt(x * x + y * y + z * z);
    if (long <= 0) continue;
    out
      ..[0] = x / long
      ..[1] = y / long
      ..[2] = z / long;
    return true;
  }
  return false;
}

bool _isDisc(String name) => name == _turning || _standing.hasMatch(name);

bool _holds(List<SceneAgent> agents) {
  for (var k = 0; k < _at.length; k++) {
    if (!_isDisc(agents[_at[k]].name)) return false;
  }
  return true;
}

// alloc-cold: a change of the scene's agents.
void _find(List<SceneAgent> agents) {
  _at.clear();
  for (var k = 0; k < agents.length; k++) {
    if (_isDisc(agents[k].name)) _at.add(k);
  }
}
