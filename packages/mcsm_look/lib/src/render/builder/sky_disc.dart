// The disc of the sun or the moon in a scene's sky.
import 'dart:math' as math;
import 'dart:typed_data';

import '../frame_source.dart';

/// The agent of a disc that turns around the middle of the sky, and the
/// distance of the disc from the agent's place along its own -z.
const _turning = 'obj_skydomeSoluna', _away = 678.0;

/// Whether the mesh of [agent] is the disc of a sun or a moon that the look has
/// placed anew. Its own place no longer says whether the view shows it.
bool isMovedDisc(SceneAgent agent) => discMoves && agent.name == _turning;

/// Whether the look places the sun of the frame being built
/// (effect_look.dart takeSurfaces).
bool discMoves = false;

final _movedWorld = Float32List(16);

double _long(Float32List m, int row) => math.sqrt(
  // alloc: the argument of dart:math's functions is a num
  m[row] * m[row] + m[row + 1] * m[row + 1] + m[row + 2] * m[row + 2],
);

/// Returns the world matrix [own] of the disc's agent for a disc that stands in
/// the direction [to] from [eye]. Its size and its side stay.
Float32List movedDiscWorld(Float32List own, List<double> to, List<double> eye) {
  final m = _movedWorld;
  final wide = _long(own, 0), high = _long(own, 4), deep = _long(own, 8);
  // A sun straight above has the x axis beside it.
  // alloc: the argument of dart:math's functions is a num
  final flat = math.sqrt(to[0] * to[0] + to[2] * to[2]);
  final rx = flat > 1e-6 ? -to[2] / flat : 1.0;
  final rz = flat > 1e-6 ? to[0] / flat : 0.0;
  // The triple product of the axes keeps its sign, thus the side of the mesh
  // that shows stays.
  final turn =
      own[0] * (own[5] * own[10] - own[6] * own[9]) -
      own[1] * (own[4] * own[10] - own[6] * own[8]) +
      own[2] * (own[4] * own[9] - own[5] * own[8]);
  final side = turn < 0 ? -1.0 : 1.0;
  final zx = -to[0], zy = -to[1], zz = -to[2];
  // The up axis is the cross product of the z and the x axis.
  final ux = zy * rz, uy = zz * rx - zx * rz, uz = -zy * rx;
  m
    ..[0] = rx * wide * side
    ..[1] = 0
    ..[2] = rz * wide * side
    ..[3] = 0
    ..[4] = ux * high
    ..[5] = uy * high
    ..[6] = uz * high
    ..[7] = 0
    ..[8] = zx * deep
    ..[9] = zy * deep
    ..[10] = zz * deep
    ..[11] = 0
    ..[12] = eye[0]
    ..[13] = eye[1]
    ..[14] = eye[2]
    ..[15] = 1;
  return m;
}

/// The agents of the scenes whose disc stands in the agent's own place.
final _standing = RegExp('^obj_(sun|moon)[A-Z]');

/// The places of the discs' agents in the last frame's list with that list's
/// length and scene, to look for them only once a scene.
final _at = <int>[];
final _names = <String>[];
int _of = -1;
String? _scene;

/// Writes the unit direction from [eye] to the disc that [source] shows into
/// [out]. Returns false for a sky without one.
bool skyDisc(FrameSource source, List<double> eye, Float64List out) {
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

bool _holds(List<SceneAgent> agents) {
  for (var k = 0; k < _at.length; k++) {
    if (agents[_at[k]].name != _names[k]) return false;
  }
  return true;
}

// alloc-cold: a change of the scene's agents.
void _find(List<SceneAgent> agents) {
  _at.clear();
  _names.clear();
  for (var k = 0; k < agents.length; k++) {
    final name = agents[k].name;
    if (name != _turning && !_standing.hasMatch(name)) continue;
    _at.add(k);
    _names.add(name);
  }
}
