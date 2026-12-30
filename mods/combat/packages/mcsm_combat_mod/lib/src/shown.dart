// Shows and hides agents, and takes them out of the frame for a while.
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';

import 'bridge.dart';
import 'gait.dart' show rootOf;

final _visible = symbolOfLua('Runtime: Visible');
final _groups = symbolOfLua('Render Lighting Groups');
final _baked = symbolOfLua('Render Light Map Color');
final _enlighten = symbolOfLua('Render Scene Enlighten Data');

final _meshes = symbolOfLua('D3D Mesh List'), _mesh = symbolOfLua('D3D Mesh');

/// Whether the frame has the agent [a].
bool isShown(GameSession s, Agent a) {
  final p = s.propsOf(a.live);
  if (p.get(_visible)?.value == false) return false;
  return switch (p.get(_meshes)?.value) {
    final List l when l.isEmpty => p.get(_mesh)?.value != '',
    _ => true,
  };
}

// alloc-cold: some times in a fight
/// Shows the agent [a], or hides it without [on]. The session has a word for it
/// and the frame reads a property, and both have to change.
void show(GameSession s, Agent a, bool on) {
  if (!a.alive) return;
  if (a.hidden == on) s.setVisible(a.live, on);
  s.runtime
      .agentRuntimeSet(a.name, entry: a.data)
      .setLocal(_visible, 'bool', on);
}

// alloc-cold: once per agent and fight
/// Takes the agent [a] and all that hangs on it out of the frame, or gives them
/// back without [on]. A chore of the game can say in each frame that [a] is
/// visible. So the word for that stays the game's, and [a] has no mesh.
void vanish(GameSession s, Agent a, {required bool on}) {
  if (!a.alive) return;
  final own = s.runtime.agentTransientSet(a.name, entry: a.data);
  if (on) {
    final had = s.propsOf(a.live);
    own
      ..setLocal(_meshes, had.get(_meshes)?.type ?? 'list', const <Object?>[])
      ..setLocal(_mesh, had.get(_mesh)?.type ?? 'string', '');
  } else {
    own
      ..remove(_meshes)
      ..remove(_mesh);
  }
  for (final c in a.liveChildren) {
    vanish(s, c, on: on);
  }
}

// alloc-cold: once per thing and fight
/// Lets the lights of [like] reach the thing [a] that a script made. In the first
/// season each light has groups, and a thing without one is as bright by night
/// as by day. In the second season the light that comes back from the scene is in
/// its maps and in its probes. A thing without a map takes the probes, else a side
/// that no light reaches is black.
void lightAs(GameSession s, Agent like, Agent a) {
  if (s.propsOf(a.live).get(_enlighten) case final had?) {
    if (had.value case final Map data) {
      s.runtime.agentTransientSet(a.name, entry: a.data).setLocal(
        _enlighten,
        had.type,
        {...data, 'mFlags': 1},
      );
    }
  }
  final v = s.propsOf(like.live).get(_groups);
  if (v == null) return;
  s.runtime
      .agentTransientSet(a.name, entry: a.data)
      .setLocal(_groups, v.type, v.value);
}

// alloc-cold: once per block and piece
/// Lets the thing [a] that a script made count as a part of a scene with baked
/// light. It draws as a mesh with a light map that has the light [light] everywhere,
/// red, green and blue. It leaves the light groups of the figures for the one of the
/// scene. Without a light it is a loose thing again.
void belongs(GameSession s, Agent a, Float64List? light) {
  final had = s.propsOf(a.live).get(_groups);
  final own = s.runtime.agentTransientSet(a.name, entry: a.data);
  if (light == null) {
    own.remove(_baked);
    return;
  }
  if (had != null) {
    own.setLocal(_groups, had.type, const {r'$map': <Object?>[]});
  }
  // The game draws the square of a texel.
  own.setLocal(_baked, 'Color', [
    for (var i = 0; i < 3; i++) rootOf(light[i]),
    1.0,
  ]);
}
