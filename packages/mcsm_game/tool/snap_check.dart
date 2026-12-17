// Snapshot check: replays a route
// and, at each --at time, writes a snapshot of the game, reads it into a
// fresh session and checks the restored session against the original:
//
// - the restored session's own snapshot is byte for byte the original's;
// - with --diff (JIT, dart:mirrors), field by field (snap_diff.dart);
// - with --then=<frames>, both play on along the route and every frame's
//   chore output, event-log lines and placement are compared.
//
// --save=<prefix> writes each snapshot's bytes to <prefix>-<t>.snap, for a
// comparison of two builds' snapshots byte for byte.
//
//   dart run tool/snap_check.dart <route.jsonl> --slice=<dir> --at=<t>,<t>...
//       [--then=<frames>] [--diff] [--max=<n>] [--from-snapshot=<file>]
//       [--write-bench=<n>] [--trace] [--stats] [--save=<prefix>]
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'snap_diff.dart';
import 'src/build_mods.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void _boot(GameSession g, Map<String, Object?> start) {
  final set = g.bootEpisodeSet;
  switch (start['kind']) {
    case 'continue':
      g.bootContinue(set, save: start['save'] as String?);
    case 'load':
      g.bootLoadGame(set, start['bundle']! as String);
    case 'debug':
      g.bootDebugEntry(
        set,
        start['script']! as String,
        start['command'] as String?,
      );
    case 'episode':
      g.bootEpisode(set, choices: start['choices'] as String? ?? 'random');
    default:
      g.boot();
  }
}

/// The process-wide counters one session runs on (two sessions in one
/// process take turns with them).
class _Counters {
  (int, int) lua = luaSnapCounters();
  int serial = GameAgent.nextSerial;
  void save() {
    lua = luaSnapCounters();
    serial = GameAgent.nextSerial;
  }

  void load() {
    luaRestoreCounters(lua);
    GameAgent.nextSerial = serial;
  }
}

class _Hash {
  int h = 0xcbf29ce484222325;
  final _bd = ByteData(8);
  void i(int v) => h = (h ^ v) * 0x100000001b3;
  // Every NaN hashes as one value. A NaN's sign differs by CPU and by the
  // Dart VM's tier. The engine reads only NaN-ness.
  void d(double v) {
    if (v.isNaN) return i(0x7ff8000000000000);
    _bd.setFloat64(0, v);
    i(_bd.getInt64(0));
  }

  void s(String v) {
    for (final c in v.codeUnits) {
      i(c);
    }
    i(-1);
  }

  void j(JointValue? v) {
    if (v == null) return i(7);
    final q = v.rotation, t = v.translation;
    for (final x in [q.x, q.y, q.z, q.w, t.x, t.y, t.z]) {
      d(x);
    }
  }
}

/// The frame's fingerprint: every agent state's output, every live agent's
/// placement and hidden flag, the clock and frame.
String _fingerprint(GameSession g) {
  final h = _Hash()
    ..i(g.frame)
    ..d(g.runtime.time)
    ..d(g.clock);
  for (final MapEntry(:key, :value) in g.runtime.states.entries) {
    h.s(key);
    value.pose.forEach((k, v) {
      h.s(k);
      h.j(v);
    });
    value.properties.forEach((k, v) {
      h.s(k);
      h.s('$v');
    });
    value.transientProperties.forEach((k, v) {
      h.s(k);
      h.s('$v');
    });
    h.j(value.mover);
    h.d(value.moverWeight);
  }
  for (final s in g.scenes.active) {
    for (final a in s.agents) {
      h.s(a.name);
      h.i(a.hidden ? 1 : 0);
      final (p, q) = a.world;
      for (final x in [p.x, p.y, p.z, q.x, q.y, q.z, q.w]) {
        h.d(x);
      }
    }
  }
  return h.h.toRadixString(16);
}

Future<void> main(List<String> args) async {
  registerBuildMods();
  final routePath = args.firstWhere((a) => !a.startsWith('--'));
  final slice = _opt(args, 'slice')!;
  final at = [
    for (final t in (_opt(args, 'at') ?? '').split(',')) double.parse(t),
  ];
  final then = int.tryParse(_opt(args, 'then') ?? '') ?? 0;
  final diff = args.contains('--diff');
  final trace = args.contains('--trace');
  final max = int.tryParse(_opt(args, 'max') ?? '') ?? 60;
  final replay = InputReplay.file(routePath);
  final reg = gameSnapRegistry();
  GameSession open() {
    late final GameSession g;
    g = GameSession(
      slice,
      time: () => replay.seed + g.clock.floor(),
      store: switch (replay.start?['store']) {
        final String s => UserStore(s, writable: false),
        _ => null,
      },
      dt: 1 / 60,
      log: (_) {},
    );
    return g;
  }

  final a = open();
  // --from-snapshot=<file>: the original starts restored from a snapshot of
  // the route (later points sooner; the checks are the same).
  if (_opt(args, 'from-snapshot') case final path?) {
    final snap = GameSnapshot.open(path)!;
    if (replay.hashAt(snap.frames) != snap.routeHash) {
      throw ArgumentError('$path is not a snapshot of this route');
    }
    a.readSnapshot(reg, snap.body());
    replay.skipTo(snap.frames);
  } else {
    replay.bootWindow(a);
    _boot(a, replay.start!);
  }
  final ca = _Counters();
  var bad = 0;
  final wall = Stopwatch()..start();
  for (final target in at) {
    ca.load();
    while (a.runtime.time < target) {
      final dt = replay.beforeTick(a);
      if (dt == null) break;
      a.tick(dt);
    }
    ca.save();
    stdout.writeln(
      '--- t ${a.runtime.time.toStringAsFixed(3)} frame ${a.frame} '
      '(replayed in ${(wall.elapsedMilliseconds / 1000).toStringAsFixed(0)} s)',
    );
    try {
      final sw = Stopwatch()..start();
      final lastWriter = <SnapWriter?>[null, null];
      final bytes = a.writeSnapshot(
        reg,
        trace: trace,
        inspect: (w) => lastWriter[0] = w,
      );
      final writeMs = sw.elapsedMicroseconds / 1000;
      // --write-bench=<n>: the write timed n more times (warm).
      final benchN = int.tryParse(_opt(args, 'write-bench') ?? '') ?? 0;
      if (benchN > 0) {
        final ms = <double>[];
        // BENCH_FRAMES=<path>: {"t": 1} before the timed writes and
        // {"t": 2} after, the window that the observe tool of tools/profiler samples.
        final frames = switch (Platform.environment['BENCH_FRAMES']) {
          final String p => File(p),
          _ => null,
        };
        frames?.writeAsStringSync('{"t": 1}\n', mode: FileMode.append);
        if (frames != null) sleep(const Duration(seconds: 2));
        for (var i = 0; i < benchN; i++) {
          final s2 = Stopwatch()..start();
          a.writeSnapshot(reg);
          ms.add(s2.elapsedMicroseconds / 1000);
        }
        frames?.writeAsStringSync('{"t": 2}\n', mode: FileMode.append);
        if (frames != null) sleep(const Duration(seconds: 2));
        ms.sort();
        stdout.writeln(
          'write warm: min ${ms.first.toStringAsFixed(1)} median '
          '${ms[ms.length ~/ 2].toStringAsFixed(1)} ms',
        );
      }
      if (_opt(args, 'save') case final prefix?) {
        File(
          '$prefix-${a.runtime.time.toStringAsFixed(3)}.snap',
        ).writeAsBytesSync(bytes);
      }
      final gz = gzip.encode(bytes);
      if (args.contains('--stats')) {
        for (final (k, b, c) in lastWriter[0]!.traceStats().take(40)) {
          stdout.writeln(
            '  ${b.toString().padLeft(10)} ${c.toString().padLeft(8)} $k',
          );
        }
      }
      stdout.writeln(
        'write ${writeMs.toStringAsFixed(1)} ms, ${bytes.length} bytes '
        '(${gz.length} gzipped)',
      );
      sw.reset();
      final b = open();
      b.readSnapshot(reg, bytes);
      final cb = _Counters();
      stdout.writeln(
        'read ${(sw.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms',
      );
      ca.load();
      final again = b.writeSnapshot(
        reg,
        trace: trace,
        inspect: (w) => lastWriter[1] = w,
      );
      var first = -1;
      final n = again.length < bytes.length ? again.length : bytes.length;
      for (var i = 0; i < n; i++) {
        if (again[i] != bytes[i]) {
          first = i;
          break;
        }
      }
      if (first < 0 && again.length != bytes.length) first = n;
      if (lastWriter[0]!.unknownKinds.isNotEmpty) {
        stdout.writeln(
          'unknown container kinds: ${lastWriter[0]!.unknownKinds}',
        );
      }
      if (first >= 0) {
        bad++;
        stdout.writeln(
          'RE-SNAPSHOT DIFFERS at byte $first of ${bytes.length} / ${again.length}',
        );
        if (trace) {
          stdout
            ..writeln('  original: ${lastWriter[0]!.at(first)}')
            ..writeln('  restored: ${lastWriter[1]!.at(first)}');
        }
        final la = a.runtime.log.lines, lb = b.runtime.log.lines;
        final tailA = la.sublist(la.length - lb.length);
        for (var i = 0; i < lb.length; i++) {
          if (jsonEncode(tailA[i]) != jsonEncode(lb[i])) {
            stdout.writeln(
              '  log tail line $i: ${jsonEncode(tailA[i])} vs ${jsonEncode(lb[i])}',
            );
            break;
          }
        }
      } else {
        stdout.writeln('re-snapshot: same bytes');
      }
      if (diff) {
        // The clocks of the live session's bindings are in its chore store.
        a.runtime.engine.releaseClocks();
        final d = deepDiff(a, b, rules: snapDiffRules, max: max);
        if (d.isEmpty) {
          stdout.writeln('diff: same');
        } else {
          bad++;
          stdout.writeln('diff: ${d.length} differences');
          for (final l in d) {
            stdout.writeln('  $l');
          }
        }
      }
      if (then > 0) {
        final rb = InputReplay.file(routePath)..skipTo(replay.played);
        final aLog = a.runtime.log.lines.length;
        final bLog = b.runtime.log.lines.length;
        var aNext = aLog, bNext = bLog;
        String? div;
        for (var f = 0; f < then && div == null; f++) {
          ca.load();
          final da = replay.beforeTick(a);
          if (da == null) break;
          a.tick(da);
          ca.save();
          cb.load();
          final db = rb.beforeTick(b);
          if (db == null) break;
          b.tick(db);
          cb.save();
          final fa = _fingerprint(a), fb = _fingerprint(b);
          final la = a.runtime.log.lines, lb = b.runtime.log.lines;
          final newA = [for (final l in la.sublist(aNext)) jsonEncode(l)];
          final newB = [for (final l in lb.sublist(bNext)) jsonEncode(l)];
          aNext = la.length;
          bNext = lb.length;
          if (newA.join('\n') != newB.join('\n')) {
            div =
                'frame ${a.frame} t ${a.runtime.time}: event log\n'
                '    straight: ${newA.join('\n              ')}\n'
                '    restored: ${newB.join('\n              ')}';
          } else if (fa != fb) {
            div =
                'frame ${a.frame} t ${a.runtime.time}: chore output or placement';
          }
        }
        ca.load();
        if (div != null) {
          bad++;
          stdout.writeln('forward: DIFFERS at $div');
        } else {
          stdout.writeln('forward: $then frames the same');
        }
      }
    } on Object catch (e, st) {
      // A codec gap or a failed read: report it and go on with the next
      // point (the original's counters back).
      ca.load();
      bad++;
      stdout.writeln(
        'FAILED: $e\n${st.toString().split('\n').take(12).join('\n')}',
      );
    }
  }
  exit(bad == 0 ? 0 : 1);
}
