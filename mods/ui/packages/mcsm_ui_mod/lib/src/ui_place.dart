// The place and visibility of a hidden UI scene's agent as the renderer
// would draw it: the values that the play screens of the UI model bind to
// (QTE prompts, struggle meters, hearts, crafting slots). Reads only.
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show ChoreInst;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show KeyClock, PropertyStore;
import 'package:prismarine_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart' show Matrix4;

final _visible = symbolOfLua('Runtime: Visible');
final _globalScale = symbolOfLua('Render Global Scale');
final _axisScale = symbolOfLua('Render Axis Scale');
final _alpha = symbolOfLua('Render Constant Alpha');
final _alphaMultiply = symbolOfLua('Render Constant Alpha Multiply');

/// Whether [a] draws: alive, not hidden, its "Runtime: Visible" not false,
/// in an active scene that the game does not hide.
bool agentShown(GameSession s, GameAgent a) =>
    a.alive &&
    !a.hidden &&
    a.scene.active &&
    !a.scene.hidden &&
    s.propsOf(a).get(_visible)?.value != false;

/// One key's value in an agent's property set, read again only after a
/// write or removal of that key in any set, a change of any set's parents,
/// a snapshot's read or another agent. A key that does not change then
/// costs no property read a frame.
final class KeyWatch {
  KeyWatch(this.crc);

  final int crc;
  KeyClock? _clock;
  PropertyStore? _of;
  GameAgent? _agent;
  int _count = -1, _struct = -1, _reads = -1;
  Object? _value;

  /// The value of [crc] in [a]'s set as [s]'s tick left it.
  Object? value(GameSession s, GameAgent a) {
    final props = s.runtime.props;
    if (!identical(props, _of)) {
      _of = props;
      _clock = props.keyClockOf(crc);
      _count = -1;
    }
    final count = _clock!.count;
    if (count != _count ||
        props.structClock != _struct ||
        props.snapReads != _reads ||
        !identical(a, _agent)) {
      _count = count;
      _struct = props.structClock;
      _reads = props.snapReads;
      _agent = a;
      _value = s.propsOf(a).get(crc)?.value;
    }
    return _value;
  }
}

/// [agentShown] of one agent through a [KeyWatch] of its "Runtime:
/// Visible".
final class ShownWatch {
  // alloc: once per agent reader
  final _key = KeyWatch(_visible);

  bool shown(GameSession s, GameAgent a) =>
      a.alive &&
      !a.hidden &&
      a.scene.active &&
      !a.scene.hidden &&
      _key.value(s, a) != false;
}

/// The camera that [scene] draws with, without the dead-camera clean-up
/// that [GameScene.camera] makes.
GameAgent? peekCamera(GameScene scene) {
  final chore = scene.choreCameraOf?.call(scene);
  if (chore != null) return chore;
  for (final c in scene.cameraLayer) {
    if (c.alive) return c;
  }
  return null;
}

final _screen = Float64List(3), _world = Float64List(7);
final _local = Float64List(6);

/// The mesh's origin and its x, y and z axes in the agent's own space,
/// before its render scale: the identity's unless a joint moves the mesh.
final _mesh = Float64List(12);

/// Component [component] of [a]'s place on screen through its scene's
/// camera, or NaN while it does not draw, without a camera or behind it.
/// 1 and 2 are x and y in shares of the render area, 3 and 4 the view
/// heights of one unit of its mesh along x and y, 5 its roll in degrees, 6
/// its alpha ("Render Constant Alpha" times its multiply). 7 to 12 are the
/// offsets in view heights, y down, of one unit along the mesh's x, y and
/// z through the projection. 13 to 15 are the mesh's origin in the
/// camera's space, 16 to 24 its scaled x, y and z axes there and 25 the
/// focal length in view heights, for a projection point by point. A mesh
/// skinned to the one [joint], such as S2's QTE arrow, draws where the
/// joint's pose moves it from its rest.
double agentPlace(
  GameSession s,
  GameAgent a,
  int component, [
  String joint = '',
]) {
  final values = agentPlaces(s, a, joint);
  return values != null && component >= 1 && component <= placeComponents
      ? values[component - 1]
      : double.nan;
}

/// Every component of [agentPlace] in order, from 1, or null while the
/// agent does not draw. The list is the agent's own and holds the place
/// until the next tick's read.
Float64List? agentPlaces(GameSession s, GameAgent a, [String joint = '']) {
  final p = _places[a] ??= _Place(); // alloc: an agent's first place
  if (p.frame != s.frame || p.clock != s.clock) {
    p
      ..frame = s.frame
      ..clock = s.clock
      ..drawn = _placeInto(s, a, p, joint);
  }
  return p.drawn ? p.values : null;
}

/// The number of components of [agentPlace].
const placeComponents = 25;

/// An agent's place as of one tick: the components of [agentPlace].
final class _Place {
  int frame = -1;
  double clock = double.nan;
  bool drawn = false;
  // alloc: an agent's kept place, made at its first read
  final values = Float64List(placeComponents);

  /// The version of the agent's chain that [kx], [ky], [kz] and [alpha]
  /// were read at.
  int keysAt = -1;
  double kx = 1, ky = 1, kz = 1, alpha = 1;

  /// The joint's rest pose inverted, read once, and its pose now.
  Matrix4? rest;
  String restOf = '';
  final posed = Matrix4.zero(); // alloc: an agent's kept place
}

final _places = Expando<_Place>();

/// A camera's place and lens as one tick left them, which every agent that
/// it draws reads.
final class _CameraNow {
  int frame = -1, height = -1;
  double clock = double.nan;
  // alloc: a camera's kept place, made at its first read
  final world = Float64List(7);
  double focal = 0, tanHalf = 0;
}

final _cameras = Expando<_CameraNow>();

_CameraNow _cameraNow(GameSession s, GameAgent cam) {
  final c = _cameras[cam] ??= _CameraNow(); // alloc: a camera's first read
  final height = s.display.renderHeight;
  if (c.frame != s.frame || c.clock != s.clock || c.height != height) {
    c
      ..frame = s.frame
      ..clock = s.clock
      ..height = height
      ..focal = screenFocal(s, cam)
      ..tanHalf = libm.tan(
        0.5 * (cameraFov(s, cam) * 0.75 * 3.141592653589793 / 180),
      );
    cam.worldInto(c.world, 0);
  }
  return c;
}

/// With `MCSM_UI_PARTS=1`, the ticks of the parts of [_placeInto]: the
/// shown check and the camera, the agent's place, its point on screen and
/// the rest.
final placeStats = Platform.environment['MCSM_UI_PARTS'] == '1'
    ? Int64List(4)
    : null;
final _placeClock = Stopwatch()..start();

int _placeLap(Int64List? st, int k, int t) {
  if (st == null) return 0;
  final now = _placeClock.elapsedTicks;
  st[k] += now - t;
  return now;
}

bool _placeInto(GameSession s, GameAgent a, _Place place, String joint) {
  final st = placeStats;
  var t = st == null ? 0 : _placeClock.elapsedTicks;
  if (!agentShown(s, a)) return false;
  final cam = peekCamera(a.scene);
  if (cam == null) return false;
  t = _placeLap(st, 0, t);
  final out = place.values, w = _world, m = _mesh, l = _local;
  a.worldInto(w, 0);
  _meshInto(s, a, place, joint, m);
  // The scale and the alpha come from the agent's keys, read again only
  // when its chain's version moved.
  final version = s.propsOf(a).deepVersion;
  if (version != place.keysAt) {
    place
      ..keysAt = version
      ..kx = _scale(s, a, 0)
      ..ky = _scale(s, a, 1)
      ..kz = _scale(s, a, 2)
      ..alpha = _alphaOf(s, a);
  }
  final kx = place.kx, ky = place.ky, kz = place.kz;
  t = _placeLap(st, 1, t);
  // The mesh's origin in the world: the agent's place plus its rotated,
  // scaled offset.
  Quat.rotateOf(w[3], w[4], w[5], w[6], m[0] * kx, m[1] * ky, m[2] * kz, l, 0);
  final ox = w[0] + l[0], oy = w[1] + l[1], oz = w[2] + l[2];
  final p = _screen;
  if (!worldToScreenInto(s, cam, ox, oy, oz, p)) return false;
  t = _placeLap(st, 2, t);
  final depth = p[2];
  if (!(depth < 0 || depth > 0)) return false;
  final cn = _cameraNow(s, cam);
  final perUnit = 0.5 / cn.tanHalf / depth.abs();
  out
    ..[0] = p[0]
    ..[1] = p[1]
    ..[2] = perUnit * kx
    ..[3] = perUnit * ky
    ..[4] = _roll(w)
    ..[5] = place.alpha;
  final c = cn.world;
  Quat.toLocalOf(c[3], c[4], c[5], c[6], c[0], c[1], c[2], ox, oy, oz, l, 0);
  final x = l[0], y = l[1], z = l[2] == 0 ? -1e-6 : l[2];
  final f = cn.focal / s.display.renderHeight;
  for (var axis = 0; axis < 3; axis++) {
    final at = 3 + axis * 3;
    Quat.rotateOf(
      w[3],
      w[4],
      w[5],
      w[6],
      m[at] * kx,
      m[at + 1] * ky,
      m[at + 2] * kz,
      l,
      3,
    );
    Quat.toLocalOf(c[3], c[4], c[5], c[6], 0, 0, 0, l[3], l[4], l[5], l, 3);
    // worldToScreenInto puts a point at (w/2 - x f/z, h/2 - y f/z), and a
    // step d along an axis moves it by -f (d z - p d.z) / z^2.
    out
      ..[6 + axis * 2] = -f * (l[3] * z - x * l[5]) / (z * z)
      ..[7 + axis * 2] = -f * (l[4] * z - y * l[5]) / (z * z)
      ..[15 + axis * 3] = l[3]
      ..[16 + axis * 3] = l[4]
      ..[17 + axis * 3] = l[5];
  }
  out
    ..[12] = x
    ..[13] = y
    ..[14] = z
    ..[24] = f;
  _placeLap(st, 3, t);
  return true;
}

/// [joint]'s rest pose in [a]'s root space, inverted, or null without it.
Matrix4? _restInverse(GameSession s, GameAgent a, String joint) =>
    switch (s.runtime.world.jointLocal(a.name, joint, pose: const {})) {
      // alloc: once per agent and joint, kept by its place
      final rest? => Matrix4.inverted(rest),
      null => null,
    };

/// Writes the mesh's origin and its x, y and z axes in [a]'s own space to
/// [m]: those of the joint's posed · rest⁻¹ for a [joint], else the
/// identity's.
void _meshInto(
  GameSession s,
  GameAgent a,
  _Place place,
  String joint,
  Float64List m,
) {
  for (var i = 0; i < 12; i++) {
    m[i] = i == 3 || i == 7 || i == 11 ? 1 : 0;
  }
  if (joint.isEmpty) return;
  final world = s.runtime.world;
  if (place.restOf != joint) {
    place
      ..restOf = joint
      ..rest = _restInverse(s, a, joint);
  }
  final rest = place.rest;
  if (rest == null) return;
  final posed = world.jointLocal(a.name, joint, into: place.posed);
  if (posed == null) return;
  posed.multiply(rest);
  final e = posed.storage;
  for (var i = 0; i < 3; i++) {
    m
      ..[i] = e[12 + i]
      ..[3 + i] = e[i]
      ..[6 + i] = e[4 + i]
      ..[9 + i] = e[8 + i];
  }
}

double _scale(GameSession s, GameAgent a, int axis) {
  final props = s.propsOf(a);
  final g = props.get(_globalScale)?.value;
  final v = props.get(_axisScale)?.value;
  final k = v is List && v.length > axis && v[axis] is num
      ? (v[axis] as num).toDouble()
      : 1.0;
  return (g is num ? g.toDouble() : 1.0) * k;
}

double _alphaOf(GameSession s, GameAgent a) {
  final props = s.propsOf(a);
  final c = props.get(_alpha)?.value;
  if (c is! num || c < 0) return 1;
  final m = props.get(_alphaMultiply)?.value;
  return c.toDouble() * (m is num ? m.toDouble() : 1.0);
}

/// The time over the length, 0 to 1, of the newest playing chore whose
/// file is [chore] (lower case, with its extension), or NaN when none
/// plays.
double choreProgress(GameSession s, String chore) {
  // The engine keeps its playing chores in a list.
  final list = s.runtime.engine.playing as List<ChoreInst>;
  for (var i = list.length - 1; i >= 0; i--) {
    final inst = list[i];
    if (!_sameLower(inst.data.name, chore)) continue;
    final c = inst.controller;
    if (!(c.length > 0)) return 0;
    final p = c.time / c.length;
    return p < 0 ? 0 : (p > 1 ? 1 : p);
  }
  return double.nan;
}

bool _sameLower(String a, String lower) {
  if (a.length != lower.length) return false;
  for (var i = 0; i < a.length; i++) {
    var c = a.codeUnitAt(i);
    if (c >= 65 && c <= 90) c += 32;
    if (c != lower.codeUnitAt(i)) return false;
  }
  return true;
}

/// The roll about the view axis of the rotation in w[3..6], in degrees.
double _roll(Float64List w) {
  final x = w[3], y = w[4], z = w[5], q = w[6];
  return libm.atan2(2 * (q * z + x * y), 1 - 2 * (y * y + z * z)) *
      180 /
      3.141592653589793;
}
