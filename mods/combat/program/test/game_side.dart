// The mod and the game from the side of a test. The mod runs as a part that
// Lectern makes in the isolate of the test, thus a test reaches into the fight.
import 'dart:typed_data';

import 'package:combat_program/combat.dart';
import 'package:lectern_mod/game.dart';
import 'package:mcsm_chore/mcsm_chore.dart' show SliceAgent;
import 'package:mcsm_game/mcsm_game.dart';

/// The mod's part, with a function that runs the code of a test in a call of the
/// game. The mod can ask the game for something in such a call alone.
final class _TestPart extends CombatPart {
  static void Function(_TestPart part)? _body;

  @override
  Map<String, ScriptFunction> get functions => {
    ...super.functions,
    'Test': (_) {
      _body!(this);
      return const [];
    },
  };
}

/// Registers the mod for the sessions of a test.
void registerCombat() =>
    GameExtensions.replace(GameProgram.ofCode(combatMod, _TestPart.new));

/// The parts of the sessions that a test asked for.
final _parts = <(CombatPart, GameProgramState)>[];

GameProgramState? stateOf(GameSession g) =>
    g.extensions.stateOf(combatMod) as GameProgramState?;

/// The session and the part of the call that runs now.
(GameSession, CombatPart)? _now;

/// Runs [body] in a call of the mod of [g], as if a script had called it.
T within<T>(GameSession g, T Function() body) => _run(g, (_) => body());

T _run<T>(GameSession g, T Function(CombatPart part) body) {
  // In such a call already.
  if (_now case (final at, final part) when identical(at, g)) return body(part);
  late T result;
  (Object, StackTrace)? error;
  final had = _now;
  _TestPart._body = (part) {
    _now = (g, part);
    try {
      result = body(part);
    } catch (e, stack) {
      error = (e, stack);
    }
  };
  g.lua.sm.doString('$combatTable.Test()');
  _now = had;
  if (error case (final e, final stack)) Error.throwWithStackTrace(e, stack);
  return result;
}

/// The mod's part of [g], or null without the mod or before the first scripts.
CombatPart? partOf(GameSession g) {
  final state = stateOf(g);
  if (state == null || g.lua.vm.globals.get(combatTable) == null) return null;
  final part = _run(g, (part) => part);
  if (!_parts.any((p) => identical(p.$1, part))) _parts.add((part, state));
  return part;
}

extension FoeInCall on Foe {
  /// Gives the agent its place, after a test has moved the feet.
  void writeIn(GameSession g) => within(g, write);
}

/// The mod's side of the agents that a test asked for. A restore makes new agents.
final _handles = Expando<Agent>();

extension GameSide on GameSession {
  /// The mod's side of the agent [a].
  Agent handle(GameAgent a) => _handles[a] ??= named(a.name)!;
  Agent? named(String name) => _run(this, (part) => part.agent(name));
}

/// The game's side of the mod's agents.
extension LiveAgent on Agent {
  GameAgent get live => _parts.firstWhere((p) => isOf(p.$1)).$2.rows.agents[id];
  bool get hidden => live.hidden;
  SliceAgent get data => live.data;
  (Vec, Quat) get world => live.world;
  Float64List get localTransform => live.localTransform;
  void liveInto(Float64List out, int at) => live.worldInto(out, at);
}

final _visible = symbolOfLua('Runtime: Visible');
final _meshes = symbolOfLua('D3D Mesh List'), _mesh = symbolOfLua('D3D Mesh');

GameAgent _liveOf(Object a) => a is Agent ? a.live : a as GameAgent;

/// Whether the frame of [s] has [a], an agent of the mod or of the game.
bool isShown(GameSession s, Object a) {
  final p = s.propsOf(_liveOf(a));
  if (p.get(_visible)?.value == false) return false;
  return switch (p.get(_meshes)?.value) {
    final List<Object?> l when l.isEmpty => p.get(_mesh)?.value != '',
    _ => true,
  };
}

/// Shows the agent [a], or hides it without [on], as a script of the game does.
void show(GameSession s, GameAgent a, bool on) {
  if (a.hidden == on) s.setVisible(a, on);
  s.runtime
      .agentRuntimeSet(a.name, entry: a.data)
      .setLocal(_visible, 'bool', on);
}
