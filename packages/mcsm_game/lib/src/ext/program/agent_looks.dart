// The looks that a mod gives an agent. Each takes several properties of the
// game together.
import 'dart:math' as math;

import '../../lua/objects.dart' show symbolOfLua;
import '../../scenes/scenes.dart';
import '../../session/session.dart';

final _visible = symbolOfLua('Runtime: Visible');
final _groups = symbolOfLua('Render Lighting Groups');
final _baked = symbolOfLua('Render Light Map Color');
final _meshes = symbolOfLua('D3D Mesh List'), _mesh = symbolOfLua('D3D Mesh');
final _enlighten = symbolOfLua('Render Scene Enlighten Data');
final _alpha = symbolOfLua('Render Constant Alpha');

/// Whether the frame has the agent [a].
bool agentIsShown(GameSession s, GameAgent a) {
  final p = s.propsOf(a);
  if (p.get(_visible)?.value == false) return false;
  return switch (p.get(_meshes)?.value) {
    final List l when l.isEmpty => p.get(_mesh)?.value != '',
    _ => true,
  };
}

// alloc-cold: some times in a fight
/// Shows the agent [a], or hides it without [on]. The session has a word for it
/// and the frame reads a property, and both have to change.
void showAgent(GameSession s, GameAgent a, bool on) {
  if (!a.alive) return;
  if (a.hidden == on) s.setVisible(a, on);
  s.runtime
      .agentRuntimeSet(a.name, entry: a.data)
      .setLocal(_visible, 'bool', on);
}

// alloc-cold: once per agent and fight
/// Takes the agent [a] and all that hangs on it out of the frame with [on]. A
/// chore of the game can say in each frame that [a] is visible. The word for
/// that stays the game's, and [a] has no mesh.
void vanishAgent(GameSession s, GameAgent a, {required bool on}) {
  if (!a.alive) return;
  final own = s.runtime.agentTransientSet(a.name, entry: a.data);
  if (on) {
    final had = s.propsOf(a);
    own
      ..setLocal(_meshes, had.get(_meshes)?.type ?? 'list', const <Object?>[])
      ..setLocal(_mesh, had.get(_mesh)?.type ?? 'string', '');
  } else {
    own
      ..remove(_meshes)
      ..remove(_mesh);
  }
  for (final c in a.children) {
    vanishAgent(s, c, on: on);
  }
}

/// Lets the [share] of [a] and of all that hangs on it show.
void fadeAgent(GameSession s, GameAgent a, double share) {
  final own = s.runtime.agentTransientSet(a.name, entry: a.data);
  // alloc: a number that changed, in the frames in which it does
  share >= 1 ? own.remove(_alpha) : own.setLocal(_alpha, 'float', share);
  final kids = a.children;
  for (var i = 0; i < kids.length; i++) {
    fadeAgent(s, kids[i], share);
  }
}

// alloc-cold: once per thing and fight
/// Lets the lights of [like] reach the thing [a] that a script made. In the first
/// season each light has groups, and a thing without one is as bright by night
/// as by day. In the second season the light that comes back from the scene is in
/// its maps and in its probes. A thing without a map takes the probes, else a side
/// that no light reaches is black.
void lightAgentLike(GameSession s, GameAgent a, GameAgent like) {
  if (s.propsOf(a).get(_enlighten) case final had?) {
    if (had.value case final Map<Object?, Object?> data) {
      s.runtime.agentTransientSet(a.name, entry: a.data).setLocal(
        _enlighten,
        had.type,
        {...data, 'mFlags': 1},
      );
    }
  }
  final v = s.propsOf(like).get(_groups);
  if (v == null) return;
  s.runtime
      .agentTransientSet(a.name, entry: a.data)
      .setLocal(_groups, v.type, v.value);
}

// alloc-cold: once per thing
/// Draws the thing [a] as a mesh with a light map that has the light [r], [g],
/// [b] everywhere. It leaves the light groups of the figures for the one of the
/// scene.
void bakeLightOn(GameSession s, GameAgent a, double r, double g, double b) {
  final had = s.propsOf(a).get(_groups);
  final own = s.runtime.agentTransientSet(a.name, entry: a.data);
  if (had != null) {
    own.setLocal(_groups, had.type, const {r'$map': <Object?>[]});
  }
  // The game draws the square of a texel.
  own.setLocal(_baked, 'Color', [
    math.sqrt(r),
    math.sqrt(g),
    math.sqrt(b),
    1.0,
  ]);
}

// alloc-cold: once per thing
/// Makes [a] a loose thing again.
void takeBakedLight(GameSession s, GameAgent a) =>
    s.runtime.agentTransientSet(a.name, entry: a.data).remove(_baked);

final _lightGroups = symbolOfLua('Light Groups');
final _litMeshes = symbolOfLua('Dynamic on LightMap');
final _lamp = symbolOfLua('Light Look Lamp');
final _isOn = symbolOfLua('Light Turned On');

/// The parts of the names of lights that light the sky or a page.
const _above = ['sky', 'moon', 'star', 'cloud', 'logo', 'ui_', 'lens'];

// alloc-cold: once per light
/// Lets the light [a] that a script made reach all that the lights in the scene of
/// [figure] reach. A group of the first season has its own lights. The light is
/// off then.
void joinLightsOf(GameSession s, GameAgent a, GameAgent figure) {
  final all = <String, Object?>{};
  var type = '';
  for (final o in figure.scene.agents) {
    final name = o.nameLower;
    if (!name.contains('light_') || _above.any(name.contains)) continue;
    final v = s.propsOf(o).get(_lightGroups);
    if (v?.value case final List<Object?> groups) {
      type = v!.type;
      for (final g in groups) {
        all['$g'] = g;
      }
    }
  }
  if (type.isEmpty) return;
  s.runtime.agentTransientSet(a.name, entry: a.data)
    ..setLocal(_lightGroups, type, [...all.values])
    ..setLocal(_litMeshes, 'bool', true)
    ..setLocal(_lamp, 'bool', true)
    ..setLocal(_isOn, 'bool', false);
}
