// Triggers (`.?AVTrigger@@`, ctor 0x6d75b0; REPORT-freewalk Q6b): made at
// agent setup for agents whose props inherit module_trigger. Each frame
// (step 18, 0x6d83a0, in creation order) a trigger tests its Selectable box
// against its target's (0x6d7d90) and calls its Enter/Exit callbacks as new
// threads (0x6d79b0) when the target comes in or goes out.
import 'package:mcsm_lua/mcsm_lua.dart';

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

  /// One update (0x6d83a0's body).
  void update() {
    if (!enabled) return;
    final box = selectableBox(s, agent);
    if (box == null) return;
    final name = _str(_targetName);
    if (name.isEmpty) {
      // Every Selectable of the trigger's scene but itself, newest first.
      for (final t in agent.scene.agents.reversed.toList()) {
        if (t == agent || !t.alive) continue;
        if (selectableBox(s, t) case final tb?) {
          _test(box, t, tb, named: false);
        }
      }
      return;
    }
    final lower = name.toLowerCase();
    final t = agent.scene.agents
        .where((a) => a.alive && a.nameLower == lower)
        .firstOrNull;
    if (t == null) return;
    if (selectableBox(s, t) case final tb?) _test(box, t, tb, named: true);
  }

  /// 0x6d7d90: the list is updated, then the callback runs.
  void _test(
    (Vec, Vec) box,
    GameAgent target,
    (Vec, Vec) tb, {
    required bool named,
  }) {
    final now =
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

  /// 0x6d79b0: a named global function as a new thread — `fn(trigger)` for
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
