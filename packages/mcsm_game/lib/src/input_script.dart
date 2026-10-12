// Scripted input for capture runs (spec "Input"): time-triggered and
// event-triggered clicks and key presses, posted through the engine's own
// input path so the game's handlers see what a player's input makes.
import 'dart:convert';

import 'api/rest.dart' show worldToScreen;
import 'api/selectable.dart' show boxCentre, selectableBox;
import 'input.dart';
import 'session.dart';

/// One step: a trigger ([at] seconds of runtime time, or [after] seconds
/// after the [onChoices]-th `choices` event) and an action ([click] an agent,
/// or press the key [vk]).
class InputStep {
  InputStep({this.at, this.onChoices, this.after = 0, this.click, this.vk});
  final double? at;
  final int? onChoices;
  final double after;
  final String? click;
  final int? vk;
}

class InputScript {
  InputScript(this.steps);
  final List<InputStep> steps;

  /// A JSON list of steps, each with a trigger — `"at": s`, or
  /// `"on": "choices", "n": k, "after": s` — and an action —
  /// `"click": agent` or `"key": vk` (a number or a `0x` string).
  factory InputScript.parse(String text) {
    final list = jsonDecode(text);
    if (list is! List) {
      throw const FormatException('an input script is a JSON list');
    }
    return InputScript([
      for (final e in list.cast<Map>())
        () {
          final key = switch (e['key']) {
            final num n => n.toInt(),
            final String s when s.startsWith('0x') => int.parse(
              s.substring(2),
              radix: 16,
            ),
            final String s => int.parse(s),
            _ => null,
          };
          final click = e['click'] as String?;
          if ((click == null) == (key == null)) {
            throw FormatException('a step wants one of "click" or "key": $e');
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

  void beforeTick() {
    final s = session;
    for (final e in _release) {
      s.post(e);
    }
    _release.clear();
    final t = s.runtime.time;
    final choices = [
      for (final l in s.runtime.log.lines)
        if (l['type'] == 'choices') l['t']! as double,
    ];
    for (final step in script.steps) {
      if (_done.contains(step)) continue;
      final n = step.onChoices;
      final when = n == null
          ? step.at!
          : (choices.length >= n ? choices[n - 1] + step.after : null);
      if (when == null || t + 1e-9 < when) continue;
      _done.add(step);
      if (step.vk case final vk?) {
        s.post(InputEvent(vk, 0));
        _release.add(InputEvent(vk, 1));
        continue;
      }
      final p = _screenOf(step.click!);
      if (p == null) {
        s.log('input script: no agent ${step.click} on screen');
        continue;
      }
      s.hostCursor = (x: p.$1, y: p.$2);
      final at = s.pick(p.$1, p.$2);
      s.post(InputEvent(0x1080, 0, x: p.$1, y: p.$2, agent: at));
      _release.add(InputEvent(0x1080, 1, x: p.$1, y: p.$2, agent: at));
    }
  }

  /// The agent's Selectable box centre (else its origin) through its
  /// scene's camera.
  (double, double)? _screenOf(String name) {
    final a = session.scenes.findAgent(name);
    if (a == null || !a.alive) return null;
    final (p, q) = a.world;
    final box = selectableBox(session, a);
    final at = box == null ? p : p + q.rotate(boxCentre(box));
    final v = worldToScreen(session, a.scene.camera, at);
    return v == null ? null : (v.x, v.y);
  }
}
