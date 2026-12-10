// Route check: replays a route headless against its dumps (usage: --help).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:vector_math/vector_math.dart' show Quaternion;

import 'src/build_mods.dart';

const _usage = r'''
Route check: replays a recorded route headless (as route_bench does) and,
at the frame of each given F12 dump, compares the game with the dump's
state.json — time, scenes, playing chores and their times, every live
agent's placement, the last event-log lines. A replay that reaches the
dump's state reports `same`; the first differences are listed otherwise.

  dart run tool/route_check.dart <route.jsonl> <dump dir>... [--slice=<dir>]
      [--events=<file>] [--preload] [--track=<agent>:<file>]
      [--compare-events=<run events.jsonl>] [--until=<t>]
      [--ignore=<field>,...]
      [--watch=<from>:<until>:<agent>,<agent>...[:<key>,<key>...]]
      [--joints=<agent>:<joint>,...]
      [--snapshots=<dir>|off] [--write-snapshots=<dir> [--keep-snapshots]]

Snapshots: the replay starts at the
latest snapshot of the route at or before its first dump (or --until),
from the route's run (`<run>/snapshots`, found from the route's path) or
--snapshots; `--snapshots=off` replays from the start. --compare-events
then compares the run's log from the snapshot on. --write-snapshots
writes the replay's own snapshots (scene opens, every 180 s) into a dir
(a run recorded before snapshots: `<run>/snapshots`).

--watch: from <from> to <until>, prints whenever one of the agents'
hidden flag, base layers or the given property keys change (a probe of
the game's state along the route; reads only).

--compare-events: the replay's event log against the recorded run's, line
by line (time, type and every field; the lines only a real-time run
writes left out), up to the replay's last frame: the first line that
differs is where the replay left the run (`same` when none). Without dump
dirs the whole route plays (or up to --until). --ignore leaves fields out
of the comparison: `--ignore=instance` for runs whose dialog instance ids
were numbered by an older build's text resolves.

The dumps must come from the run that recorded the route (their routes
are its prefixes): a run's route.jsonl with any of its dumps, or the
latest dump's route with the earlier ones.
''';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

/// The player's bootRun (apps/mcsm_player debug/saves.dart).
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

/// Event-log lines only a real-time run writes: the preloader's `hitch`,
/// the player's `held` (RenderDelay), `host` and `warning` lines.
const _uiLines = realTimeLogLines;

/// [g] against a dump's [want] (state.json); the differences, at most [max].
List<String> _compare(
  GameSession g,
  Map<String, Object?> want, {
  int max = 12,
}) {
  final out = <String>[];
  final rt = g.runtime;
  void diff(String what) {
    if (out.length < max) out.add(what);
  }

  final t = (want['time'] as num).toDouble();
  if ((rt.time - t).abs() > 1e-6) diff('time ${rt.time} vs $t');
  if (g.scenes.bottomScene?.name != want['bottomScene']) {
    diff(
      'bottom scene ${g.scenes.bottomScene?.name} vs ${want['bottomScene']}',
    );
  }
  if (rt.camera.current?.agent != want['camera']) {
    diff('camera ${rt.camera.current?.agent} vs ${want['camera']}');
  }
  final active = {
    for (final s in (want['scenes'] as List).cast<Map>())
      if (s['active'] == true) s['name'] as String,
  };
  final have = {
    for (final s in g.scenes.scenes)
      if (s.active) s.name,
  };
  if (active.length != have.length || !active.containsAll(have)) {
    diff('active scenes $have vs $active');
  }
  // Chores: name → times (a chore can play more than once).
  final chores = <String, List<double>>{};
  for (final c in rt.engine.playing) {
    (chores[c.data.name] ??= []).add(c.controller.time);
  }
  final wantChores = <String, List<double>>{};
  for (final c in (want['chores'] as List).cast<Map>()) {
    (wantChores[c['name'] as String] ??= []).add((c['time'] as num).toDouble());
  }
  for (final n in {...chores.keys, ...wantChores.keys}) {
    final a = (chores[n] ?? [])..sort();
    final b = (wantChores[n] ?? [])..sort();
    if (a.length != b.length) {
      diff('chore $n: ${a.length} playing vs ${b.length}');
      continue;
    }
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 1e-4) diff('chore $n at ${a[i]} vs ${b[i]}');
    }
  }
  // Agents: placement (the dump rounds to 4 decimals).
  final agents = <String, Map>{
    for (final a in (want['agents'] as List).cast<Map>())
      '${a['scene']}/${a['name']}': a,
  };
  var seen = 0;
  var worst = 0.0;
  String? worstName;
  for (final s in g.scenes.active) {
    for (final a in s.agents) {
      if (!a.alive) continue;
      final w = agents['${s.name}/${a.name}'];
      if (w == null) {
        diff('agent ${a.name} (${s.name}) not in the dump');
        continue;
      }
      seen++;
      final p = (w['position'] as List).cast<num>();
      final d = math.max(
        (a.world.$1.x - p[0]).abs(),
        math.max((a.world.$1.y - p[1]).abs(), (a.world.$1.z - p[2]).abs()),
      );
      if (d > worst) {
        worst = d;
        worstName = a.name;
      }
      if (w['hidden'] != a.hidden) diff('agent ${a.name} hidden ${a.hidden}');
    }
  }
  if (seen != agents.length) diff('agents $seen live vs ${agents.length}');
  if (worst > 1e-3) {
    diff('agent $worstName placed ${worst.toStringAsFixed(4)} off');
  }
  // The event log's last lines, without the lines only a real-time run
  // writes.
  final log = [
    for (final l in (want['log'] as List).cast<Map>())
      if (!_uiLines.contains(l['type'])) l,
  ];
  final lines = [
    for (final l in rt.log.lines)
      if (!_uiLines.contains(l['type'])) l,
  ];
  final n = math.min(20, log.length);
  for (var i = 1; i <= n; i++) {
    if (i > lines.length) break;
    final a = lines[lines.length - i], b = log[log.length - i];
    if (a['type'] != b['type'] ||
        ((a['t'] as num) - (b['t'] as num)).abs() > 1e-6) {
      diff('log[-$i] ${a['type']} at ${a['t']} vs ${b['type']} at ${b['t']}');
      break;
    }
  }
  return out;
}

/// The first difference between a recorded run's event log [run] and a
/// replay's [replay], up to time [until]: the lines only a real-time run
/// writes are left out, then line by line the type, time (1e-6) and every
/// other field must match. Null when they agree.
String? compareEventLogs(
  List<Map<String, Object?>> run,
  List<Map<String, Object?>> replay, {
  required double until,
  Set<String> ignore = const {},
  int skipKept = 0,
}) {
  // Up to where both logs reach: a run's events.jsonl can end before the
  // replay's last frame (a run stopped by --until or closed).
  final end = run.isEmpty
      ? until
      : math.min(until, (run.last['t'] as num).toDouble());
  bool kept(Map<String, Object?> l) =>
      !_uiLines.contains(l['type']) && (l['t'] as num) <= end + 1e-9;
  // A replay restored from a snapshot holds the log's tail: the run's lines
  // from that tail's first on.
  final a = run.where(kept).skip(skipKept).toList();
  final b = replay.where(kept).toList();
  String show(Map<String, Object?>? l) => l == null ? '(none)' : jsonEncode(l);
  final n = math.max(a.length, b.length);
  for (var i = 0; i < n; i++) {
    final x = i < a.length ? a[i] : null;
    final y = i < b.length ? b[i] : null;
    var same = x != null && y != null;
    if (same) {
      same =
          x['type'] == y['type'] &&
          ((x['t'] as num) - (y['t'] as num)).abs() <= 1e-6;
      if (same) {
        final keys = {...x.keys, ...y.keys}
          ..remove('t')
          ..removeAll(ignore);
        same = keys.every((k) => jsonEncode(x[k]) == jsonEncode(y[k]));
      }
    }
    if (!same) {
      final ctx = [
        for (var j = math.max(0, i - 3); j < i; j++) '    ${show(a[j])}',
      ];
      return 'DIFFERS at line ${i + 1} of ${a.length} (run) / ${b.length} '
          '(replay)\n  before:\n${ctx.join('\n')}\n  run:    ${show(x)}\n'
          '  replay: ${show(y)}';
    }
  }
  return null;
}

Future<void> main(List<String> args) async {
  registerBuildMods();
  if (args.contains('--help') || args.contains('-h')) {
    stdout.write(_usage);
    exit(0);
  }
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final compareEvents = _opt(args, 'compare-events');
  final until = double.tryParse(_opt(args, 'until') ?? '');
  if (pos.isEmpty ||
      (pos.length < 2 &&
          compareEvents == null &&
          _opt(args, 'watch') == null &&
          _opt(args, 'write-snapshots') == null)) {
    stderr.writeln(
      'usage: route_check <route.jsonl> <dump dir>... '
      '[--compare-events=<events.jsonl>] [--until=<t>]',
    );
    exit(2);
  }
  final replay = InputReplay.file(pos.first);
  final slice = _opt(args, 'slice') ?? convertedSlice('ep101_male');
  final dumps = [
    for (final d in pos.skip(1))
      (
        d,
        jsonDecode(File('$d/state.json').readAsStringSync())
            as Map<String, Object?>,
      ),
  ]..sort((a, b) => (a.$2['frame'] as int).compareTo(b.$2['frame'] as int));
  // As the player's real-time sim opens it (SimHost.open).
  GameSession open() {
    late final GameSession g;
    g = GameSession(
      slice,
      time: () => replay.seed + g.clock.floor(),
      // A run with saves off records no store: the replay keeps it in
      // memory, as the player's does.
      store: switch (replay.start?['store']) {
        final String store => UserStore(store, writable: false),
        _ => null,
      },
      dt: 1 / 60,
      log: (_) {},
      // --preload: the real-time player's worker-isolate preloading.
      preload: args.contains('--preload'),
    );
    return g;
  }

  final snapDir = _opt(args, 'snapshots');
  final writeDir = _opt(args, 'write-snapshots');
  final firstFrame = dumps.isEmpty
      ? null
      : (dumps.first.$2['frame'] as int) - replay.frame0;
  final registry = gameSnapRegistry(extra: registerBridgeSnap);
  final wallClock = Stopwatch()..start();
  final started = openReplay(
    replay,
    open: open,
    boot: (g) => _boot(g, replay.start!),
    frames: firstFrame,
    time: firstFrame == null && writeDir == null ? until : null,
    snapshots: snapDir != 'off' && writeDir == null,
    dirs: snapDir == null || snapDir == 'off' ? null : [snapDir],
    registry: registry,
    log: (m) => stderr.writeln(m),
  );
  final g = started.game;
  // Snapshots written here carry the audio bridge's state as the player's
  // do: a bridge made as the player makes it (after the open, before the
  // first frame), updated after each frame, its commands dropped.
  AudioBridge? bridge;
  if (writeDir != null) {
    final audio = SliceAudio.load(slice);
    final b = bridge = AudioBridge(
      g.runtime,
      audio.banks,
      const _DropSink(),
      symbols: audio.symbols,
      log: (m) => g.runtime.log.add(g.runtime.time, 'warning', {'what': m}),
      agentLive: (n) => g.scenes.findAgent(n)?.alive ?? false,
      entryLive: g.scenes.isLive,
      entrySerial: g.scenes.serialOf,
      scenes: _Scenes(g),
    );
    started.tail?.read(b, env: {AudioBridge: b});
  }
  final writer = writeDir == null
      ? null
      : ReplaySnapshots(
          writeDir,
          replay,
          // --keep-snapshots: every one stays (a check replays from each).
          prune: !args.contains('--keep-snapshots'),
          registry: registry,
          log: (m) => stderr.writeln(m),
        );
  // --track=<agent>:<file>: the agent's world position and rotation each frame.
  final track = switch (_opt(args, 'track')?.split(':')) {
    [final a, final f] => (a, File(f).openWrite()),
    _ => null,
  };
  final watch = _opt(args, 'watch')?.split(':');
  final watchFrom = watch == null ? 0.0 : double.parse(watch[0]);
  final watchUntil = watch == null ? 0.0 : double.parse(watch[1]);
  final watchAgents = watch == null ? const <String>[] : watch[2].split(',');
  final watchKeys = watch == null || watch.length < 4
      ? const <String>[]
      : watch[3].split(',');
  final watched = <String, String>{};
  void probe() {
    if (watch == null) return;
    final t = g.runtime.time;
    if (t < watchFrom || t > watchUntil) return;
    for (final n in watchAgents) {
      final a = g.scenes.findAgent(n);
      final String now;
      if (a == null || !a.alive) {
        now = 'absent';
      } else {
        final p = g.propsOf(a);
        final keys = [
          for (final k in watchKeys) '$k=${p.get(symbolOfLua(k))?.value}',
        ];
        final w = a.world.$1;
        now =
            'hidden=${a.hidden} layers=${a.baseLayers.entries.map((e) => '${e.key}:${e.value.file}').join(',')} '
            '${keys.join(' ')} y=${w.y.toStringAsFixed(1)}';
      }
      final was = watched[n];
      // Positions alone don't print a line.
      String strip(String s) => s.replaceAll(RegExp(r' y=\S+$'), '');
      if (was == null || strip(was) != strip(now)) {
        stdout.writeln('watch ${t.toStringAsFixed(4)} f${g.frame} $n: $now');
      }
      watched[n] = now;
    }
  }

  final wall = Stopwatch()..start();
  var bad = 0;
  for (final (dir, want) in dumps) {
    final frame = want['frame'] as int;
    while (g.frame < frame) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
      bridge?.update();
      writer?.afterFrame(g, tail: bridge);
      probe();
      if (track != null) {
        final a = g.scenes.findAgent(track.$1);
        final p = a?.world.$1;
        final q = a?.world.$2;
        track.$2.writeln(
          '${g.runtime.time.toStringAsFixed(4)} '
          '${p == null ? '-' : '${p.x.toStringAsFixed(4)} ${p.y.toStringAsFixed(4)} ${p.z.toStringAsFixed(4)}'}'
          '${q == null ? '' : ' ${q.x.toStringAsFixed(5)} ${q.y.toStringAsFixed(5)} ${q.z.toStringAsFixed(5)} ${q.w.toStringAsFixed(5)}'}',
        );
      }
      if (g.frame % 6000 == 0) {
        stderr.writeln(
          't=${g.runtime.time.toStringAsFixed(1)} '
          '(${(wall.elapsedMilliseconds / 1000).toStringAsFixed(0)} s)',
        );
      }
    }
    // --joints=<agent>:<joint>,...: those joints' world transforms at the
    // dump's frame (the exe's are read with probe agents attached to the
    // node: private/oracle, AgentAttachToNode + AgentGetWorldRotQuat).
    if (g.frame == frame) {
      for (final spec in _opt(args, 'joints')?.split(',') ?? const <String>[]) {
        final [agent, joint] = spec.split(':');
        final m = g.runtime.world.worldOf(agent, joint: joint);
        final t = m.getTranslation();
        final q = Quaternion.fromRotation(m.getRotation());
        String f(double v) => v.toStringAsFixed(5);
        stdout.writeln(
          'joint $agent:$joint t (${f(t.x)}, ${f(t.y)}, ${f(t.z)}) '
          'q (${f(q.x)}, ${f(q.y)}, ${f(q.z)}, ${f(q.w)})',
        );
      }
    }
    final d = g.frame == frame
        ? _compare(g, want)
        : ['the route ended at frame ${g.frame}, before $frame'];
    if (d.isNotEmpty) bad++;
    stdout.writeln(
      '${dir.split('/').last} frame $frame t ${g.runtime.time.toStringAsFixed(3)}: '
      '${d.isEmpty ? 'same' : 'DIFFERS\n  ${d.join('\n  ')}'}',
    );
  }
  // Without dumps (or past the last one): on to --until or the route's end.
  if ((compareEvents != null || watch != null || writeDir != null) &&
      (dumps.isEmpty || until != null)) {
    while (until == null || g.runtime.time < until) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
      bridge?.update();
      writer?.afterFrame(g, tail: bridge);
      probe();
      if (g.frame % 6000 == 0) {
        stderr.writeln(
          't=${g.runtime.time.toStringAsFixed(1)} '
          '(${(wall.elapsedMilliseconds / 1000).toStringAsFixed(0)} s)',
        );
      }
    }
  }
  await track?.$2.close();
  if (compareEvents != null) {
    final d = compareEventLogs(
      [
        for (final l in File(compareEvents).readAsLinesSync())
          if (l.trim().isNotEmpty) jsonDecode(l) as Map<String, Object?>,
      ],
      g.runtime.log.lines,
      until: g.runtime.time,
      ignore: {...?_opt(args, 'ignore')?.split(',')},
      skipKept: g.runtime.log.baseKept,
    );
    if (d != null) bad++;
    stdout.writeln(
      'events to t ${g.runtime.time.toStringAsFixed(3)} '
      '(frame ${g.frame}): ${d ?? 'same'}',
    );
  }
  // --events=<file>: the replay's event log (to diff with the run's).
  if (_opt(args, 'events') case final p?) {
    File(p).writeAsStringSync(g.runtime.log.toJsonLines());
  }
  if (writer != null && writer.written.isNotEmpty) {
    final ms = [for (final w in writer.written) w.$2]..sort();
    final bytes = [for (final w in writer.written) w.$3]..sort();
    stdout.writeln(
      'snapshots written: ${writer.written.length}, write ms median '
      '${ms[ms.length ~/ 2].toStringAsFixed(1)} max ${ms.last.toStringAsFixed(1)}, '
      'body median ${snapshotSize(bytes[bytes.length ~/ 2])} max '
      '${snapshotSize(bytes.last)}',
    );
  }
  stdout.writeln(
    'wall ${(wallClock.elapsedMilliseconds / 1000).toStringAsFixed(1)} s'
    '${started.snapshot == null ? ' (from the route\'s start)' : ' (from the snapshot at t ${started.snapshot!.time.toStringAsFixed(3)})'}',
  );
  exit(bad == 0 ? 0 : 1);
}

/// An audio sink that drops every command.
class _DropSink implements AudioSink {
  const _DropSink();

  @override
  void command(AudioCommand c, {double? at}) {}
}

/// The player's GameAudioScenes (sim_host.dart).
class _Scenes implements AudioScenes {
  _Scenes(this.game);
  final GameSession game;

  @override
  String? sceneOf(String agent) => game.scenes.findAgent(agent)?.scene.name;

  @override
  double timeScale(String scene) =>
      game.scenes.sceneExact(scene)?.timeScale ?? 1;

  @override
  String? get bottom => game.scenes.bottomScene?.name;

  @override
  bool drifting(String scene) =>
      game.musicDrift.any((d) => d.toLowerCase() == scene.toLowerCase());

  @override
  String? get camera => game.scenes.bottomScene?.camera?.name;
}
