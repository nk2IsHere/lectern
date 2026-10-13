// Fast-forward (docs/superpowers/specs/2026-10-13-player-debug-tools-design.md
// R6): the game's own logic, headless at full speed, to a target — no
// render, no audio, no particles, no look.
import 'package:mcsm_game/mcsm_game.dart';

/// `chore:<name>` (its next start), `line:<text>` (a voice line containing
/// it) or `t:<seconds>` (runtime time).
class FastForwardTarget {
  FastForwardTarget._({this.chore, this.line, this.time});

  factory FastForwardTarget.parse(String s) {
    final i = s.indexOf(':');
    final kind = i < 0 ? '' : s.substring(0, i);
    final v = i < 0 ? '' : s.substring(i + 1).trim();
    if (v.isEmpty) throw FormatException('a target is chore:, line: or t:', s);
    return switch (kind) {
      'chore' => FastForwardTarget._(chore: v),
      'line' => FastForwardTarget._(line: v),
      't' => FastForwardTarget._(
        time:
            double.tryParse(v) ??
            (throw FormatException('t: wants seconds', s)),
      ),
      _ => throw FormatException('a target is chore:, line: or t:', s),
    };
  }

  final String? chore, line;
  final double? time;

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
      : 't:$time';
}

class FastForwardResult {
  FastForwardResult(this.reached, this.frames, this.why);
  final bool reached;
  final int frames;

  /// Why it stopped: `target`, `limit` or `route end`.
  final String why;
}

/// Ticks [game] until [target] (or [limit] game seconds from now). Input
/// comes from [route] (a recording: its frames and their dt; after it ends,
/// 1/30 s frames without input) or [script] (an input script at 1/30 s).
/// [onProgress] is called every 300 frames; the loop yields there.
Future<FastForwardResult> fastForwardGame(
  GameSession game,
  FastForwardTarget target, {
  InputReplay? route,
  InputScriptRunner? script,
  double limit = 1200,
  void Function(double time)? onProgress,
}) async {
  final rt = game.runtime;
  final start = rt.time;
  var seen = rt.log.lines.length;
  var frames = 0;
  bool reached() {
    if (target.time case final t?) return rt.time + 1e-9 >= t;
    final lines = rt.log.lines;
    for (var i = seen; i < lines.length; i++) {
      final l = lines[i];
      if (target.chore != null &&
          l['type'] == 'chore_start' &&
          target._choreMatches('${l['file']}')) {
        return true;
      }
      if (target.line case final text?
          when l['type'] == 'line_start' &&
              '${l['text']}'.toLowerCase().contains(text.toLowerCase())) {
        return true;
      }
    }
    seen = lines.length;
    return false;
  }

  if (reached()) return FastForwardResult(true, 0, 'target');
  while (rt.time - start < limit) {
    var dt = route?.beforeTick(game);
    if (dt == null) {
      script?.beforeTick();
      dt = 1 / 30;
    }
    game.tick(dt);
    frames++;
    if (reached()) return FastForwardResult(true, frames, 'target');
    if (frames % 300 == 0) {
      onProgress?.call(rt.time);
      await Future<void>.delayed(Duration.zero);
    }
  }
  return FastForwardResult(false, frames, 'limit');
}
