// Snapshot check (spec 2026-10-29-state-snapshots, R4): replays a route
// and, at each --at time, writes a snapshot of the game, reads it into a
// fresh session and checks the restored session against the original:
//
// - the restored session's own snapshot is byte for byte the original's;
// - with --diff (JIT, dart:mirrors), field by field (snap_diff.dart);
// - with --then=<frames>, both play on along the route and every frame's
//   chore output, event-log lines and placement are compared.
//
//   dart run tool/snap_check.dart <route.jsonl> --slice=<dir> --at=<t>,<t>...
//       [--then=<frames>] [--diff] [--max=<n>] [--from-snapshot=<file>]
//       [--write-bench=<n>] [--trace] [--stats]
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_snap/mcsm_snap.dart';

import 'snap_diff.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void _boot(GameSession g, Map<String, Object?> start) {
  final set = g.slice.episodeSet ?? 'Minecraft101';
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
  void d(double v) {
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

const _diffIgnore = [
  // Wiring a fresh session makes (closures, hooks) and replication toward a
  // replica, which starts fresh.
  'GameSession.onCursorSet', 'GameSession.onPost', 'GameSession.onTick',
  'GameSession.onHostChange', 'GameSession.onFrameTime',
  'GameSession.onPhase', 'GameSession.onPoseRelease',
  'GameSession.onJobStats', 'GameSession.log', 'GameSession.time',
  'GameSession.onNewLua',
  // Caches of the slice's files and memos (recomputed the same).
  'GameSession._wboxFiles', 'GameSession._fonts', 'GameSession._textureSizes',
  'GameSession._choreLayers', 'GameSession._choreCameraMemo',
  'GameSession._lookedAt', 'GameSession.agentMap', 'GameSession.preloader',
  'GameSession.apiBound',
  'SliceIndex.*', 'DialogLibrary.*', 'SliceLuaHost.*', 'UserStore.*',
  'PropSet._visit', 'PropSet._keysMemo', 'PropSet._keysAt',
  'PropSet._keysVisit', 'PropSet._queued', 'PropSet._sent', 'PropSet._all',
  'PropSet._struct', 'PropSet._dirtyKeys', 'PropertyStore._load',
  'PropertyStore._tracking', 'PropertyStore._dirty', 'PropertyStore._byId',
  'PropertyStore.onReplicated',
  'Runtime._xByExact', 'Runtime._xEpoch', 'Runtime._orderKeys',
  'Runtime._orderRanks', 'Runtime._orderPerm', 'Runtime._applyKeys',
  'Runtime._applyValues', 'Runtime._applyRanks', 'Runtime.chorePlayed',
  'Runtime.onTouch', 'Runtime.liveVersion', 'Runtime._nodes',
  'Runtime.scheduler',
  'AgentWorld._sentLocation', 'AgentWorld._sentPoses',
  'AgentWorld._sentAbsolute', 'AgentWorld._sentAnchors',
  'AgentWorld._anchorStamp', 'AgentWorld._anchorGen',
  'AgentWorld._anchorScratch', 'AgentWorld._sceneLocations',
  'AgentWorld.agentExists', 'AgentWorld.timeScaleOf', 'AgentWorld.nodes',
  'ChoreEngine._hosts', 'ChoreEngine._groupMasks', 'ChoreEngine._clips',
  'ChoreEngine._propClips', 'ChoreEngine._transientKeysOf',
  'ChoreEngine._animatedOf', 'ChoreEngine._arena', 'ChoreEngine._mixPool',
  'ChoreEngine._frame', 'ChoreEngine._events', 'ChoreEngine._attachments',
  'ChoreEngine.lookAtInput', 'ChoreEngine.locationOf',
  'ChoreEngine.nodeLocalOf', 'ChoreEngine.ruleTest',
  'ChoreEngine.bottomScene', 'ChoreEngine.pathWorld', 'ChoreEngine._seen',
  'ChoreEngine._ended',
  'ChoreInst._loader', 'ChoreInst._sceneAgent', 'ChoreInst._knownMissing',
  'ChoreInst._ruleTest',
  // A manifest entry's JSON is the slice's data, decoded lazily: a copied
  // scene's entries share sub-lists with the original's depending on which
  // was decoded first. Values the game holds from it are named by origin.
  'SliceAgent._json',
  'ProblemSet.onAdd', 'EventLog._listeners', 'EventLog.forward',
  'IdleManager._play', 'CameraDirector._rt', 'PropertyView._onChange',
  'PropertyView._changes', 'ChoreHandle._scheduler', 'ChoreHandle._done',
  'GameAgent.selectableBoxCache', 'GameAgent.placedBox',
  'GameScene.choreCameraOf', 'GameScene.nodeOf', 'GameScene._init',
  'SceneManager.onLiveChanged', 'SceneManager.hooks',
  'LuaContext.api', 'LuaObjects.onBadValue', 'LuaObjects.copyObject',
  'LuaObjects.properties', 'LuaObjects.resourceLoads',
  'LuaObjects.embeddedSet', 'LuaObjects._langText',
  'ScriptManager.frameNumber', 'ScriptManager.flushCounter',
  'ScriptManager._log', 'LuaVm.host', 'LuaVm.compiler', 'LuaVm.profile',
  'DlgManager.onChoicesRegistered', 'DlgManager.onChoiceTaken',
  'DlgManager.onLogicRan', 'DlgManager.onNodeEventBegin',
  'DlgManager.onNodeEventEnd', 'DlgManager.random',
  'RuleEngine._warn', 'SubtitleManager._dialogInstance',
  'SubtitleManager.call', 'InputMappers._log', 'InputMappers._files',
  'EventLogger.onStored', 'StyleSystem._guides',
  'LuaChunk.fromHost', 'LuaProto.constHash', 'GameSession.luaStates',
  'LuaContext.bootObjects', 'LuaObjects.containerMetaObjects',
  'LuaContext.generation',
  // Lazily decoded or sampled slice data (the same values).
  'Curve._times', 'Curve._values', 'Curve._tangents', 'Curve._sorted',
  'Curve._hint', 'ChoreData._agentNames', 'PropSet.snapOrigin',
  'PropSet.snapDirty', 'PropSet.snapChildrenBase',
  // The event log holds its tail (compared line by line on its own).
  'EventLog.lines', 'EventLog.base', 'EventLog.baseKept',
  // Chore data (its key values reach agent states and sets as they are;
  // they are never changed in place).
  'ChoreData.*', 'ResourceData.*', 'Control.*', 'AgentData.*',
];

Future<void> main(List<String> args) async {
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
        // {"t": 2} after, the window tools/profiler/observe.sh samples.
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
        final d = deepDiff(a, b, rules: DiffRules(_diffIgnore), max: max);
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
