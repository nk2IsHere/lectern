// The way from the mod's side of the interface to the game's own objects, for
// the parts of the mod that have not moved to the interface. It goes with the
// last of them.
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_chore/mcsm_chore.dart' show SliceAgent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'combat_state.dart';

final _lives = Expando<GameAgent>('agents of the game');
final _states = Expando<CombatState>('combat of a session');

/// The state whose snapshot is read or written now.
CombatState? snapping;

extension BridgeSession on GameSession {
  CombatState get combat => _states[this]!;
  set combat(CombatState s) => _states[this] = s;

  /// The mod's side of [a].
  Agent handle(GameAgent a) => combat.handle(a);
  Agent? named(String name) => switch (scenes.findAgent(name)) {
    final a? => handle(a),
    null => null,
  };
}

CombatState _stateOf(GameScene s) => _states[s]!;

/// Notes that [a] is [live] in the game of [state].
Agent bridge(CombatState state, Agent a, GameAgent live) {
  if (_lives[a] == null) {
    _lives[a] = live;
    _states[live.scene] = state;
  }
  return a;
}

/// The agent that the script gives with [value].
Agent? agentIn(LuaContext ctx, Object? value) => switch (ctx.toAgent(value)) {
  final a? => ctx.session.handle(a),
  null => null,
};

extension LiveAgent on Agent {
  GameAgent get live => _lives[this]!;
  bool get alive => live.alive;
  bool get hidden => live.hidden;
  SliceAgent get data => live.data;
  GameScene get scene => live.scene;
  (Vec, Quat) get world => live.world;
  Float64List get localTransform => live.localTransform;

  Agent? get liveParent => switch (live.parent) {
    final p? => _stateOf(scene).handle(p),
    null => null,
  };
  // alloc-cold: once per agent
  List<Agent> get liveChildren => [
    for (final c in live.children) _stateOf(scene).handle(c),
  ];

  void liveInto(Float64List out, int at) => live.worldInto(out, at);
  void placeWorld(
    double x,
    double y,
    double z,
    double qx,
    double qy,
    double qz,
    double qw,
  ) => live.placeWorld(x, y, z, qx, qy, qz, qw);
  void setLocal(
    double x,
    double y,
    double z,
    double qx,
    double qy,
    double qz,
    double qw,
  ) => live.setLocal(x, y, z, qx, qy, qz, qw);
  void putLocal(
    double x,
    double y,
    double z,
    double qx,
    double qy,
    double qz,
    double qw,
  ) => live.placeLocal(x, y, z, qx, qy, qz, qw);
}

/// Writes the numbers of the mod's agents into the snapshot of the game.
void bridgeSnap(SnapRegistry reg) => reg.codec<Agent>(
  'combat.Agent',
  writeNew: (w, a) => w.uint(a.id),
  make: (r) => snapping!.known(r.uint()),
);

extension BridgeScene on GameScene {
  // alloc-cold: once per fight
  /// The agents of the scene as the mod has them.
  List<Agent> get handles => [for (final a in agents) _stateOf(this).handle(a)];
}
