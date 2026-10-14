// Scripted input for capture runs (spec "Input"): time-triggered and
// event-triggered clicks and key presses, posted through the engine's own
// input path so the game's handlers see what a player's input makes.
import 'dart:convert';

import 'package:mcsm_lua/mcsm_lua.dart' show LuaFunction;

import 'api/rest.dart' show worldToScreen;
import 'api/selectable.dart' show boxCentre, selectableBox;
import 'input.dart';
import 'scenes.dart' show sceneFileName;
import 'session.dart';

/// One step: a trigger ([at] seconds of runtime time, or [after] seconds
/// after the [onChoices]-th `choices` event; with [scene], counted from that
/// scene's first open and its choices only) and an action ([click] an agent,
/// press the key [vk] — held for [hold] seconds when set — [move] the
/// cursor by a relative offset, or [aim] at an agent).
class InputStep {
  InputStep({
    this.at,
    this.onChoices,
    this.after = 0,
    this.click,
    this.vk,
    this.hold,
    this.move,
    this.aim,
    this.scene,
  });
  final double? at;

  /// The scene (`adv_forestStage`, `.scene` optional) the step's time and
  /// choices count from (episode routes).
  final String? scene;
  final int? onChoices;
  final double after;
  final String? click;
  final int? vk;
  final double? hold;
  final (double, double)? move;

  /// An agent to aim at: a relative move by its screen position minus the
  /// game's reticle position (`ReticleController_GetScreenPos`), or minus
  /// the cursor when the game has no reticle.
  final String? aim;
}

int? _vk(Object? v) => switch (v) {
  final num n => n.toInt(),
  final String s when s.startsWith('0x') => int.parse(
    s.substring(2),
    radix: 16,
  ),
  final String s => int.parse(s),
  _ => null,
};

class InputScript {
  InputScript(this.steps);
  final List<InputStep> steps;

  /// A JSON list of steps, each with a trigger — `"at": s`, or
  /// `"on": "choices", "n": k, "after": s` — and an action —
  /// `"click": agent`, `"key": vk` (a number or a `0x` string; mouse
  /// buttons press at the cursor), `"hold": [vk, seconds]`,
  /// `"move": [dx, dy]` (render-area fractions) or `"aim": agent`.
  factory InputScript.parse(String text) {
    final list = jsonDecode(text);
    if (list is! List) {
      throw const FormatException('an input script is a JSON list');
    }
    return InputScript([
      for (final e in list.cast<Map>())
        () {
          final hold = e['hold'];
          final move = e['move'];
          final key = _vk(hold is List && hold.isNotEmpty ? hold[0] : e['key']);
          final click = e['click'] as String?;
          final aim = e['aim'] as String?;
          final actions = [click, e['key'], hold, move, aim].nonNulls.length;
          if (actions != 1 ||
              (click == null && move == null && aim == null && key == null)) {
            throw FormatException(
              'a step wants one of "click", "key", "hold", "move" or "aim": $e',
            );
          }
          if (hold != null && (hold is! List || hold.length != 2)) {
            throw FormatException('"hold" is [vk, seconds]: $e');
          }
          if (move != null && (move is! List || move.length != 2)) {
            throw FormatException('"move" is [dx, dy]: $e');
          }
          final on = e['on'];
          if (on != null && on != 'choices') {
            throw FormatException('unknown trigger "on": $on');
          }
          if (on == null && e['at'] is! num) {
            throw FormatException('a step wants "at" or "on": $e');
          }
          return InputStep(
            at: (e['at'] as num?)?.toDouble(),
            onChoices: on == null ? null : (e['n'] as num? ?? 1).toInt(),
            after: (e['after'] as num? ?? 0).toDouble(),
            click: click,
            vk: key,
            hold: hold is List ? (hold[1] as num).toDouble() : null,
            move: move is List
                ? ((move[0] as num).toDouble(), (move[1] as num).toDouble())
                : null,
            aim: aim,
            scene: e['scene'] as String?,
          );
        }(),
    ]);
  }
}

/// Runs a script against a session: call [beforeTick] before each tick.
class InputScriptRunner {
  InputScriptRunner(this.session, this.script);
  final GameSession session;
  final InputScript script;
  final _done = <InputStep>{};
  final _release = <InputEvent>[];

  /// The host cursor this script last placed.
  ({double x, double y})? _placed;

  /// Held keys' releases, by runtime time.
  final _held = <(double, int)>[];

  /// The runtime time [scene] first opened (its `scene_open`), else null.
  double? _openedAt(String scene) {
    final file = sceneFileName(scene).toLowerCase();
    if (_opened[file] case final t?) return t;
    for (final l in session.runtime.log.lines) {
      if (l['type'] == 'scene_open' && '${l['scene']}'.toLowerCase() == file) {
        return _opened[file] = (l['t'] as num).toDouble();
      }
    }
    return null;
  }

  final _opened = <String, double>{};

  void beforeTick() {
    final s = session;
    // A cursor the script set holds for one dispatch: the game's own warps
    // (the reticle re-centres it every frame) then stand. A real host's
    // pointer (the player's mouse) is left alone.
    if (_placed != null && s.hostCursor == _placed) s.hostCursor = null;
    _placed = null;
    for (final e in _release) {
      s.post(e);
    }
    _release.clear();
    final t = s.runtime.time;
    for (final h in [..._held]) {
      if (t + 1e-9 < h.$1) continue;
      _held.remove(h);
      s.post(InputEvent(h.$2, 1));
    }
    final choices = [
      for (final l in s.runtime.log.lines)
        if (l['type'] == 'choices') l['t']! as double,
    ];
    for (final step in script.steps) {
      if (_done.contains(step)) continue;
      // A scene's step waits for the scene and counts from its open.
      var base = 0.0;
      if (step.scene case final sc?) {
        final opened = _openedAt(sc);
        if (opened == null) continue;
        base = opened;
      }
      final n = step.onChoices;
      final mine = [
        for (final c in choices)
          if (c + 1e-9 >= base) c,
      ];
      final when = n == null
          ? base + step.at!
          : (mine.length >= n ? mine[n - 1] + step.after : null);
      if (when == null || t + 1e-9 < when) continue;
      _done.add(step);
      if (step.move case (final dx, final dy)) {
        s.hostCursor = _placed = (x: s.cursor.x + dx, y: s.cursor.y + dy);
        continue;
      }
      if (step.aim case final name?) {
        final p = aimCursorAt(s, name);
        if (p == null) {
          s.log('input script: no agent $name on screen');
          continue;
        }
        s.hostCursor = _placed = p;
        continue;
      }
      if (step.vk case final vk?) {
        if (step.hold case final secs?) {
          s.post(InputEvent(vk, 0));
          _held.add((t + secs, vk));
          continue;
        }
        if (vk == 0x1080 || vk == 0x1081) {
          // A mouse button presses where the cursor is.
          final (x, y) = (s.cursor.x, s.cursor.y);
          final at = s.pick(x, y);
          s.post(InputEvent(vk, 0, x: x, y: y, agent: at));
          _release.add(InputEvent(vk, 1, x: x, y: y, agent: at));
          continue;
        }
        s.post(InputEvent(vk, 0));
        _release.add(InputEvent(vk, 1));
        continue;
      }
      final p = agentScreenPos(s, step.click!);
      if (p == null) {
        s.log('input script: no agent ${step.click} on screen');
        continue;
      }
      s.hostCursor = _placed = (x: p.$1, y: p.$2);
      final at = s.pick(p.$1, p.$2);
      s.post(InputEvent(0x1080, 0, x: p.$1, y: p.$2, agent: at));
      _release.add(InputEvent(0x1080, 1, x: p.$1, y: p.$2, agent: at));
    }
  }
}

/// The host cursor that puts the game's aim on agent [name]: the cursor moved
/// by the agent's screen position minus the game's reticle position
/// (`ReticleController_GetScreenPos`), or minus the cursor when the game has
/// no reticle; null when the agent isn't live.
({double x, double y})? aimCursorAt(GameSession s, String name) {
  final p = agentScreenPos(s, name);
  if (p == null) return null;
  final (ax, ay) = _aimPoint(s);
  return (x: s.cursor.x + p.$1 - ax, y: s.cursor.y + p.$2 - ay);
}

/// The game's reticle position, else the cursor.
(double, double) _aimPoint(GameSession s) {
  final fn = s.lua.vm.globals.get('ReticleController_GetScreenPos');
  if (fn is LuaFunction) {
    final r = s.lua.sm.pcallMain(fn, const []);
    final v = r.isEmpty ? null : s.lua.objects.vectors.of(r.first);
    if (v != null) return (v[0].toDouble(), v[1].toDouble());
  }
  return (s.cursor.x, s.cursor.y);
}

/// Agent [name]'s Selectable box centre (else its origin) through its
/// scene's camera.
(double, double)? agentScreenPos(GameSession s, String name) {
  final a = s.scenes.findAgent(name);
  if (a == null || !a.alive) return null;
  final (p, q) = a.world;
  final box = selectableBox(s, a);
  final at = box == null ? p : p + q.rotate(boxCentre(box));
  final v = worldToScreen(s, a.scene.camera, at);
  return v == null ? null : (v.x, v.y);
}
