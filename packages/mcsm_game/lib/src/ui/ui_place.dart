// The place and visibility of a hidden UI scene's agent as the renderer
// would draw it: the values that the play screens of the UI model bind to
// (QTE prompts, struggle meters, hearts, crafting slots). Reads only.
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show ChoreInst;
import 'package:prismarine_math/libm.dart' as libm;

import '../api/rest.dart' show cameraFov, worldToScreenInto;
import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';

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

/// Whether the scene [name] is active and the game does not hide it.
bool sceneShown(GameSession s, String name) {
  final sc = s.scenes.scene(name);
  return sc != null && sc.active && !sc.hidden;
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

/// Component [component] of [a]'s place on screen through its scene's
/// camera, or NaN while it does not draw, without a camera or behind it.
///
/// 1 and 2 are x and y in shares of the render area from its top left, 3
/// and 4 the screen height that one unit of the agent's mesh covers along
/// x and y (its distance, "Render Global Scale" and "Render Axis Scale"),
/// 5 its roll in degrees and 6 its alpha ("Render Constant Alpha" times
/// its multiply, 1 when unset).
double agentPlace(GameSession s, GameAgent a, int component) {
  final p = _places[a] ??= _Place(); // alloc: an agent's first place
  if (p.frame != s.frame || p.clock != s.clock) {
    p
      ..frame = s.frame
      ..clock = s.clock
      ..drawn = _placeInto(s, a, p.values);
  }
  return p.drawn && component >= 1 && component <= 6
      ? p.values[component - 1]
      : double.nan;
}

/// An agent's place as of one tick: the components of [agentPlace].
final class _Place {
  int frame = -1;
  double clock = double.nan;
  bool drawn = false;
  final values = Float64List(6);
}

final _places = Expando<_Place>();

bool _placeInto(GameSession s, GameAgent a, Float64List out) {
  if (!agentShown(s, a)) return false;
  final cam = peekCamera(a.scene);
  if (cam == null) return false;
  a.worldInto(_world, 0);
  final p = _screen;
  if (!worldToScreenInto(s, cam, _world[0], _world[1], _world[2], p)) {
    return false;
  }
  final depth = p[2];
  if (!(depth < 0 || depth > 0)) return false;
  final fov = cameraFov(s, cam) * 0.75 * 3.141592653589793 / 180;
  final perUnit = 0.5 / libm.tan(0.5 * fov) / depth.abs();
  out
    ..[0] = p[0]
    ..[1] = p[1]
    ..[2] = perUnit * _scale(s, a, 0)
    ..[3] = perUnit * _scale(s, a, 1)
    ..[4] = _roll(_world)
    ..[5] = _alphaOf(s, a);
  return true;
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
