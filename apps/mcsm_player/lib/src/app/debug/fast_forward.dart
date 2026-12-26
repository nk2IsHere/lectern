// Fast-forward: the game's own logic, headless at full speed, to a target — no
// render, no audio, no particles, no look.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart' show CameraCut;

/// `chore:<name>` (its next start), `line:<text>` (a voice line containing
/// it), `scene:<name>` or `t:<seconds>` (runtime time). `next:choice` is the
/// next place at which the game waits for the person, a choice or free
/// play. `next:scene` also stops at the next 3D scene, `next:cut` at the next
/// cut of the camera. `next:+<seconds>` goes on by that time and stops at an
/// open choice.
class FastForwardTarget {
  FastForwardTarget._({
    this.chore,
    this.line,
    this.time,
    this.scene,
    this.next,
    this.ahead,
    this.skims = false,
  });

  factory FastForwardTarget.parse(String s) {
    final i = s.indexOf(':');
    final kind = i < 0 ? '' : s.substring(0, i);
    final v = i < 0 ? '' : s.substring(i + 1).trim();
    if (v.isEmpty) throw FormatException(_forms, s);
    return switch (kind) {
      'chore' => FastForwardTarget._(chore: v),
      'line' => FastForwardTarget._(line: v),
      // A scene's entry: its SceneOpen as the run reaches
      // it, deterministic along the route.
      'scene' => FastForwardTarget._(scene: v),
      't' => FastForwardTarget._(
        time:
            double.tryParse(v) ??
            (throw FormatException('t: wants seconds', s)),
      ),
      'next' when v == 'choice' || v == 'scene' || v == 'cut' =>
        FastForwardTarget._(next: v),
      'next' when v.startsWith('+') => FastForwardTarget._(
        next: 'time',
        ahead:
            double.tryParse(v.substring(1)) ??
            (throw FormatException('next:+ wants seconds', s)),
      ),
      _ => throw FormatException(_forms, s),
    };
  }

  /// The target [s] of the form `next:` for a person who skips through the
  /// game. An open choice gets its first answer, and the voices that are
  /// talking there stay silent.
  factory FastForwardTarget.skim(String s) {
    final t = FastForwardTarget.parse(s);
    return FastForwardTarget._(next: t.next, ahead: t.ahead, skims: true);
  }

  static const _forms =
      'a target is chore:, line:, scene:, t:, next:choice, next:scene, '
      'next:cut or next:+<seconds>';

  final String? chore, line, scene, next;
  final double? time;

  /// The seconds from the start of the run at which it ends.
  final double? ahead;

  /// Whether the run answers choices ([FastForwardTarget.skim]).
  final bool skims;

  bool _choreMatches(String file) {
    final want = chore!.toLowerCase();
    final f = file.toLowerCase();
    return f == want || f == '$want.chore';
  }

  @override
  String toString() => chore != null
      ? 'chore:$chore'
      : line != null
      ? 'line:$line'
      : scene != null
      ? 'scene:$scene'
      : ahead != null
      ? 'next:+${ahead!.toStringAsFixed(0)}'
      : next != null
      ? 'next:$next'
      : 't:$time';
}

class FastForwardResult {
  FastForwardResult(
    this.reached,
    this.frames,
    this.why, [
    this.cuts = const [],
    this.answers = 0,
  ]);
  final bool reached;
  final int frames;

  /// The game times of the camera's cuts on the way.
  final List<double> cuts;

  /// The choices that the run has answered.
  final int answers;

  // alloc-cold: once per fast-forward.
  /// The result for the log: the way to [target] ended at the game time [at]
  /// after [took].
  String line(FastForwardTarget target, double at, Duration took) {
    final end = switch (why) {
      _ when reached => 'reached',
      'stalled' =>
        'stalled, waiting for input (a free walk or a QTE without a route?)',
      _ => 'stopped ($why)',
    };
    return 'fast-forward to $target: $end at ${at.toStringAsFixed(2)} s, '
        '$frames frames in '
        '${(took.inMilliseconds / 1000).toStringAsFixed(1)} s';
  }

  /// Why it stopped: `target`, `limit`, `choice`, `control`, `scene`, `cut` or
  /// `time` of a target `next:`, `slice end` (the game opened a scene
  /// the slice lacks) or `stalled` (no story progress —
  /// a voice line, a choice, a scene change or a cutscene chore — for
  /// [stall] game seconds: the game is waiting for input).
  final String why;
}

/// The least seconds from one cut to the next. A scene can place its camera
/// over a few ticks, which is one cut.
const cutGap = 0.2;

/// The seconds of free play that end a run to `next:`.
const _controlTime = 0.5;

/// The seconds between two tries to answer a choice, whose menu needs a moment
/// to come up, and those after which a run gives the choice back to the person.
const _answerEvery = 0.5, _answerGivesUp = 5.0;

/// The same after an answer, which the menu keeps until the line that is being
/// said has ended.
const _answerHolds = 30.0;

/// Ticks [game] until [target] (or [limit] game seconds from now). Input
/// comes from [route] (a recording: its frames and their dt; after it ends,
/// 1/30 s frames without input) or [script] (an input script at 1/30 s);
/// [autopilot] answers the struggles and QTEs on top (past the recording's
/// end only).
/// [onProgress] is called every 300 frames; the loop yields there.
/// [afterTick] runs after each frame (the audio bridge's update).
Future<FastForwardResult> fastForwardGame(
  GameSession game,
  FastForwardTarget target, {
  InputReplay? route,
  InputScriptRunner? script,
  Autopilot? autopilot,
  double limit = 1200,
  double stall = 90,
  void Function(double time)? onProgress,
  void Function()? afterTick,
}) async {
  final rt = game.runtime;
  final start = rt.time;
  // By position: a windowed log drops its oldest lines.
  var seen = rt.log.end;
  var frames = 0;
  var progress = rt.time;
  // The free play between two cutscenes can last a few frames alone.
  var control = 0.0;
  final watch = _CutWatch(game), cuts = <double>[];
  var shot = start;
  final goal =
      target.time ?? (target.ahead == null ? null : start + target.ahead!);
  var open = 0.0, ask = game.choiceOpen ? 0.0 : _answerEvery;
  var givesUp = _answerGivesUp;
  var answers = 0;
  String? waits(double dt) {
    if (target.next == null) return null;
    if (game.choiceOpen) {
      if (!target.skims) return 'choice';
      // A thing that the person can use is a choice too while they walk.
      if (!game.playerHasControl) {
        open += dt;
        if (open >= ask) {
          ask = open + _answerEvery;
          if (game.takeFirstAnswer()) {
            answers++;
            ask = givesUp = open + _answerHolds;
          }
        }
        if (open > givesUp) return 'choice';
      }
    } else if (open > 0) {
      open = 0;
      ask = _answerEvery;
      givesUp = _answerGivesUp;
    }
    if (target.ahead != null) return null;
    control = game.playerHasControl ? control + dt : 0;
    return control > _controlTime ? 'control' : null;
  }

  bool reached() {
    if (watch.next() && rt.time - shot >= cutGap) {
      cuts.add(shot = rt.time);
      if (target.next == 'cut') return true;
    }
    if (goal != null && rt.time + 1e-9 >= goal) return true;
    final log = rt.log, lines = log.lines;
    final from = seen - log.base;
    for (var i = from < 0 ? 0 : from; i < lines.length; i++) {
      final l = lines[i];
      final type = l['type'];
      if (type == 'line_start' ||
          type == 'choices' ||
          type == 'scene_open' ||
          (type == 'chore_start' && '${l['file']}'.contains('cs_'))) {
        progress = rt.time;
      }
      if (goal != null) continue;
      if (target.chore != null &&
          l['type'] == 'chore_start' &&
          target._choreMatches('${l['file']}')) {
        return true;
      }
      if (target.scene case final sc?
          when l['type'] == 'scene_open' &&
              '${l['scene']}'.toLowerCase() ==
                  sceneFileName(sc).toLowerCase()) {
        return true;
      }
      if (target.next == 'scene' &&
          l['type'] == 'scene_open' &&
          isHosted3d(game.slice, '${l['scene']}')) {
        return true;
      }
      if (target.line case final text?
          when l['type'] == 'line_start' &&
              '${l['text']}'.toLowerCase().contains(text.toLowerCase())) {
        return true;
      }
    }
    seen = log.end;
    return false;
  }

  // The camera at the start is no cut.
  watch.next();
  if (reached()) return FastForwardResult(true, 0, 'target');
  if (waits(1) case final why?) return FastForwardResult(true, 0, why);
  // A time target is reached however far it is (a late dump's `t:2905`);
  // the limit bounds the open-ended targets (a line, a chore, a scene).
  if (target.time case final t?) limit = math.max(limit, t - start + 1);
  while (rt.time - start < limit) {
    var dt = route?.beforeTick(game);
    // A recorded frame: the recording knows what comes next, so a long
    // stretch without story progress (the player idling in a free walk) is
    // no stall.
    if (dt != null) progress = rt.time;
    if (dt == null) {
      script?.beforeTick();
      dt = 1 / 30;
      // Not on a recorded frame: it holds the run's own presses (the
      // autopilot's too, when it was on), and extra presses would steer the
      // game off the recording.
      autopilot?.beforeTick();
    }
    game.tick(dt);
    afterTick?.call();
    frames++;
    if (reached()) {
      final why = target.next ?? 'target';
      return FastForwardResult(true, frames, why, cuts, answers);
    }
    if (waits(dt) case final why?) {
      return FastForwardResult(true, frames, why, cuts, answers);
    }
    if (game.sliceEnded != null) {
      return FastForwardResult(false, frames, 'slice end', cuts, answers);
    }
    if (rt.time - progress > stall) {
      return FastForwardResult(false, frames, 'stalled', cuts, answers);
    }
    if (frames % 300 == 0) {
      onProgress?.call(rt.time);
      await Future<void>.delayed(Duration.zero);
    }
  }
  return FastForwardResult(false, frames, 'limit', cuts, answers);
}

/// Follows the camera of the shown 3D scene through the game's ticks.
class _CutWatch {
  _CutWatch(this._game);
  final GameSession _game;
  final _cut = CameraCut();
  final _at = Float64List(7);

  /// Returns true when the camera of this tick does not go on from that of the
  /// last call.
  bool next() {
    final cam = _game.scenes.bottomScene?.camera;
    if (cam == null) return false;
    cam.worldInto(_at, 0);
    final x = _at[3], y = _at[4], z = _at[5], w = _at[6];
    return _cut.nextAt(
      cam.name,
      _at[0],
      _at[1],
      _at[2],
      2 * (x * z + w * y),
      2 * (y * z - w * x),
      1 - 2 * (x * x + y * y),
    );
  }
}
