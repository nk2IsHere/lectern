// Triggers (`.?AVTrigger@@`): made at agent setup for agents whose props
// inherit module_trigger. Each frame (step 18, in creation order) a trigger
// tests its Selectable box against its target's and calls its Enter/Exit
// callbacks as new threads when the target comes in or goes out (see
// formats/telltale/engine-api/walking.md, "Triggers").
import 'package:mcsm_chore/mcsm_chore.dart' show lowerName;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../api/selectable.dart' show boxesOverlap, selectableBox;
import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';

class Trigger {
  Trigger(this.s, this.agent);
  final GameSession s;
  final GameAgent agent;

  /// The agents inside (+0xc, a list of Selectables), oldest first.
  final inside = <GameAgent>[];

  /// This update's `Trigger Enabled`.
  bool _on = true;

  String _str(int k) => switch (s.propsOf(agent).get(k)?.value) {
    final String v => v,
    _ => '',
  };

  // Key symbols, hashed once (every trigger reads them each frame).
  static final _enabled = symbolOfLua('Trigger Enabled');
  static final _targetName = symbolOfLua('Trigger Target Name');
  static final _enteredCallback = symbolOfLua('Trigger Entered Callback');
  static final _exitedCallback = symbolOfLua('Trigger Exited Callback');

  bool get enabled => s.propsOf(agent).get(_enabled)?.value != false;

  /// One update. A disabled trigger tests nothing, and with
  /// [EngineRules.disabledTriggersExit] its targets inside leave it with
  /// their Exit callbacks.
  void update() {
    final on = enabled;
    if (!on &&
        (inside.isEmpty || !s.runtime.engine.rules.disabledTriggersExit)) {
      return;
    }
    _on = on;
    final box = selectableBox(s, agent);
    if (box == null) return;
    final name = _str(_targetName);
    if (name.isEmpty) {
      // Every Selectable of the trigger's scene but itself, newest first.
      // Over a copy: a callback's Lua runs nested and may add agents. The
      // copy in kept scratch, a new one only when a walk nests (perf: the
      // scene's agents copied into a new list each frame).
      final nested = _walking;
      final agents = nested
          ? agent.scene.agents.toList()
          : (_copy
              ..clear()
              ..addAll(agent.scene.agents));
      _walking = true;
      try {
        for (var i = agents.length - 1; i >= 0; i--) {
          final t = agents[i];
          if (t == agent || !t.alive) continue;
          if (selectableBox(s, t) case final tb?) {
            _test(box, t, tb, named: false);
          }
        }
      } finally {
        _walking = nested;
      }
      return;
    }
    final lower = lowerName(name);
    // By index (perf: a closure, a filter and its iterators each frame).
    final agents = agent.scene.agents;
    GameAgent? t;
    for (var i = 0; i < agents.length; i++) {
      final a = agents[i];
      if (a.alive && a.nameLower == lower) {
        t = a;
        break;
      }
    }
    if (t == null) return;
    if (selectableBox(s, t) case final tb?) _test(box, t, tb, named: true);
  }

  /// The list is updated, then the callback runs.
  void _test(
    (Vec, Vec) box,
    GameAgent target,
    (Vec, Vec) tb, {
    required bool named,
  }) {
    final now =
        _on &&
        !target.hidden &&
        boxesOverlap(agent, box, target, tb, stamp: s.placeStamp);
    final listed = inside.contains(target);
    if (now && !listed) {
      inside.add(target);
      _call(true, target, named);
    } else if (!now && listed) {
      inside.remove(target);
      _call(false, target, named);
    }
  }

  /// A named global function as a new thread — `fn(trigger)` for
  /// a named target, `fn(target, trigger)` for any Selectable; an empty name
  /// calls `<target>Entered<trigger>()` / `<target>Exited<trigger>()`.
  void _call(bool enter, GameAgent target, bool named) {
    // Lua runs now (nested): it may move agents or change their boxes.
    s.placeStamp++;
    final lua = s.lua;
    final name = _str(enter ? _enteredCallback : _exitedCallback);
    if (name.isNotEmpty) {
      final fn = lua.vm.globals.get(name);
      if (fn is! LuaFunction) return;
      lua.sm.start(fn, [
        if (!named) lua.agentTable(target),
        lua.agentTable(agent),
      ]);
      return;
    }
    final g = '${target.name}${enter ? 'Entered' : 'Exited'}${agent.name}';
    final fn = lua.vm.globals.get(g);
    if (fn is LuaFunction) lua.sm.start(fn, const []);
  }
}

final _copy = KeptList<GameAgent>();
var _walking = false;
