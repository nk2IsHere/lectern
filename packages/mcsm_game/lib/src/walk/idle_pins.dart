// The exe's idle phases set into a comparison run. A WalkAnimator idle
// starts at a random time and speed drawn from the engine's never-seeded
// second generator, whose state depends on everything drawn since launch
// (formats/telltale/lua-runtime.md "The engine's second generator"), so a
// run's idles differ in phase from the oracle's. For comparisons the
// oracle's idle times and speeds, read when a chore starts
// (private/oracle/harness/idle_pins.lua), are set into the run at the same
// moment. Never in normal play: only a run start's `idlePins` sets them.
import 'package:mcsm_lua/mcsm_lua.dart' show f32;

import '../scenes/scenes.dart';
import '../session/session.dart';

/// One agent's idle controller state as the oracle read it.
class IdlePin {
  IdlePin(this.agent, this.scene, this.time, this.timeScale);
  final String agent;
  final String? scene;
  final double time;

  /// Null when the oracle saw no advance (a stopped idle) or the idle was
  /// replaced while it measured.
  final double? timeScale;
}

/// A run start's `idlePins`, `at` (a chore file) and `pins` (each with
/// `agent`, `scene`, `time`, `scale`): the oracle's idle controllers after the
/// frame [at] first started in; set into the session after the frame its
/// log first shows [at] start.
class IdlePins {
  IdlePins(this.at, this.pins);

  /// From the start's value or the harness query's output (a one-element
  /// list of it).
  factory IdlePins.fromJson(Object? json) {
    final m = (json is List ? json.single : json)! as Map;
    return IdlePins('${m['at']}'.toLowerCase(), [
      for (final p in (m['pins'] as List? ?? const []).cast<Map>())
        if (p['changed'] != true)
          IdlePin(
            '${p['agent']}',
            p['scene'] as String?,
            (p['time'] as num).toDouble(),
            (p['scale'] as num?)?.toDouble(),
          ),
    ]);
  }

  final String at;
  final List<IdlePin> pins;
  bool _due = false;

  /// Pins set into the session (null until applied), and the frame.
  int? applied;
  int? appliedFrame;

  /// The agents whose idles were set.
  final pinned = <GameAgent>[];

  /// Watches [g]'s log for [at]'s start.
  void attach(GameSession g) {
    g.runtime.log.listen((line) {
      if (applied == null &&
          line['type'] == 'chore_start' &&
          '${line['file']}'.toLowerCase() == at) {
        _due = true;
      }
    });
  }

  /// After a frame: the pins, once [at] has started.
  void afterTick(GameSession g) {
    if (!_due || applied != null) return;
    var n = 0;
    for (final p in pins) {
      GameAgent? a;
      for (final s in g.scenes.active) {
        if (p.scene != null && s.nameLower != p.scene!.toLowerCase()) continue;
        for (final x in s.agents) {
          if (x.nameLower == p.agent.toLowerCase()) a = x;
        }
      }
      // Only idles the run started at random (WalkAnimator's start); a
      // dialog's or style's idle starts the same on both sides.
      final c = a?.baseLayers['Walk Animation - Idle']?.controller;
      if (a == null || c == null || !g.idleStartsRandom(a)) continue;
      c.time = f32(p.time);
      if (p.timeScale case final s?) {
        // The oracle's scale is measured over frames: its float is the
        // nearest whose advance gives the measured time.
        c.timeScale = f32(s);
      }
      pinned.add(a);
      n++;
    }
    applied = n;
    appliedFrame = g.frame;
    g.log('idle pins: $n of ${pins.length} set at $at');
  }
}
