// Headless game-side bench (docs/superpowers/specs/2026-10-13-performance-
// design.md R2): the golden route with the autopilot, timing the
// GameSession.onPhase sections per frame over the acceptance stretches.
// `dart run tool/bench.dart [--until=430]` (MCSM_SLICE overrides the slice).
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

const _windows = [
  ('D1 0-60', 0.0, 60.0),
  ('free walk 170-260', 170.0, 260.0),
  ('montage 380-430', 380.0, 430.0),
];

Future<void> main(List<String> args) async {
  final until = double.parse(
    args
        .firstWhere(
          (a) => a.startsWith('--until='),
          orElse: () => '--until=430',
        )
        .substring(8),
  );
  final slice =
      Platform.environment['MCSM_SLICE'] ??
      mcsmPath('converted/s1/slices/adv_forestTreehouse');
  final route = File(
    '${Directory.current.path}/../../apps/mcsm_player/tool/routes/adv_forestTreehouse.json',
  );
  final s = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed)
    ..boot()
    ..focused = true;
  final script = InputScriptRunner(
    s,
    InputScript.parse(route.readAsStringSync()),
  );
  final pilot = Autopilot(s);
  final frames = <(double, Map<String, double>)>[];
  // BENCH_FRAMES=<path>: one {"t": …} line per frame, so tools/profiler can
  // attach (dart --observe) and window on game time.
  final sink = switch (Platform.environment['BENCH_FRAMES']) {
    final String p => File(p).openWrite(),
    _ => null,
  };
  final sw = Stopwatch()..start();
  var cur = <String, double>{};
  String? phase;
  var mark = 0;
  // onPhase fires as each phase starts: the time since the last call
  // belongs to the previous phase.
  void close() {
    final now = sw.elapsedMicroseconds;
    if (phase case final p?) {
      cur['g.$p'] = (cur['g.$p'] ?? 0) + (now - mark) / 1000;
    }
    mark = now;
  }

  s.onPhase = (p) {
    close();
    phase = p;
  };
  while (s.sliceEnded == null && s.runtime.time < until) {
    cur = {};
    final t0 = sw.elapsedMicroseconds;
    script.beforeTick();
    pilot.beforeTick();
    mark = sw.elapsedMicroseconds;
    phase = null;
    s.tick(1 / 30);
    close();
    cur['game.total'] = (sw.elapsedMicroseconds - t0) / 1000;
    frames.add((s.runtime.time, cur));
    sink?.writeln('{"t": ${s.runtime.time}}');
    if (sink != null && frames.length % 30 == 0) await sink.flush();
  }
  await sink?.close();
  for (final (name, a, b) in _windows) {
    final sel = [
      for (final (t, f) in frames)
        if (t >= a && t < b) f,
    ];
    if (sel.isEmpty) continue;
    stdout.writeln('== $name: ${sel.length} frames');
    final keys = {for (final f in sel) ...f.keys}.toList()..sort();
    for (final k in keys) {
      final v = [for (final f in sel) f[k] ?? 0.0]..sort();
      double q(double p) => v[((v.length - 1) * p).round()];
      stdout.writeln(
        '${k.padRight(18)} p50 ${q(.5).toStringAsFixed(2).padLeft(7)}'
        '  p95 ${q(.95).toStringAsFixed(2).padLeft(7)}'
        '  max ${v.last.toStringAsFixed(2).padLeft(8)}',
      );
    }
  }
  // Done: exit explicitly, so worker isolates, pools or open ports (the
  // preloader's job pool, a VM service) can't keep the process alive.
  await stdout.flush();
  exit(0);
}
