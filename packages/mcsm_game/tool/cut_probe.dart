// Cut probe: replays a recorded route headless and prints, for every frame
// inside the given game-time windows, the bottom scene's camera, its world
// position as the frame's EnginePostUpdate saw it and as the frame ends,
// the light rig (`lightrig_rig`) and every agent whose world position moved
// more than 0.25 units in that frame: the frame order at camera cuts.
//
//   dart run tool/cut_probe.dart <route.jsonl> <from>:<until>... [--slice=<dir>]
//       [--agents=<a,b>] [--joints=<agent:joint,...>] [--chore=<name part>]
//       [--chores-of=<agent>] [--pre=<lua>] [--lua=<lua>] [--dt=<s>]
//       [--cuts] [--snapshots=<dir>|off]
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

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

String _v(Vec v) =>
    '${v.x.toStringAsFixed(3)},${v.y.toStringAsFixed(3)},${v.z.toStringAsFixed(3)}';
String _q(Quat q) =>
    '${q.x.toStringAsFixed(4)},${q.y.toStringAsFixed(4)},${q.z.toStringAsFixed(4)},${q.w.toStringAsFixed(4)}';

Future<void> main(List<String> args) async {
  registerBuildMods();
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final replay = InputReplay.file(pos.first);
  final windows = [
    for (final w in pos.skip(1))
      (double.parse(w.split(':')[0]), double.parse(w.split(':')[1])),
  ];
  final until = windows.map((w) => w.$2).reduce((a, b) => a > b ? a : b);
  final slice = _opt(args, 'slice') ?? convertedSlice('ep102_male');
  GameSession open() {
    late final GameSession g;
    g = GameSession(
      slice,
      time: () => replay.seed + g.clock.floor(),
      store: switch (replay.start!['store']) {
        final String s => UserStore(s, writable: false),
        _ => null,
      },
      // --dt: the session's nominal step (1/30 for the corpus's routes).
      dt: double.tryParse(_opt(args, 'dt') ?? '') ?? 1 / 60,
      log: (_) {},
    );
    return g;
  }

  // --snapshots=<dir>|off: start at the latest snapshot of the route before
  // the first window (the route's run's `snapshots` by default).
  final snapDir = _opt(args, 'snapshots');
  final from = windows.map((w) => w.$1).reduce((a, b) => a < b ? a : b);
  final g = openReplay(
    replay,
    open: open,
    boot: (g) => _boot(g, replay.start!),
    time: from,
    snapshots: snapDir != 'off',
    dirs: snapDir == null || snapDir == 'off' ? null : [snapDir],
    log: (m) => stderr.writeln(m),
  ).game;
  // --pre=<chunk>: Lua run once on the main state before the first frame;
  // --lua=<chunk>: run after every frame in a window, its results printed.
  if (_opt(args, 'pre') case final pre?) {
    for (final x in g.lua.sm.doString(pre)) {
      stdout.writeln('pre: $x');
    }
  }
  final luaEach = _opt(args, 'lua');
  bool inWindow(double t) => windows.any((w) => t >= w.$1 && t <= w.$2);
  Vec? postCam;
  g.onPhase = (p) {
    if (p != 'postUpdate' || !inWindow(g.runtime.time)) return;
    postCam = g.scenes.bottomScene?.camera?.world.$1;
  };
  final last = <GameAgent, Vec>{};
  final choreFilter = _opt(args, 'chore');
  // --cuts: only a line per camera cut (another camera agent, or the same one
  // jumping more than a unit), saying whether the light rig turned in the cut
  // frame or the next, and whether the cut frame was drawn; then the totals.
  final cutsOnly = args.contains('--cuts');
  (String?, Vec?, Quat?)? prev;
  (double, int, bool, bool)? pending; // a cut: t, frame, drawn, rig turned
  var cuts = 0, rigSame = 0, rigLate = 0, staleDrawn = 0;
  while (g.runtime.time < until) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    postCam = null;
    g.tick(dt);
    final t = g.runtime.time;
    if (cutsOnly) {
      if (!inWindow(t)) {
        prev = null;
        pending = null;
        continue;
      }
      final cam = g.scenes.bottomScene?.camera;
      final rig = g.scenes.findAgent('lightrig_rig');
      final now = (
        cam?.name,
        cam?.world.$1,
        rig != null && rig.alive ? rig.world.$2 : null,
      );
      bool turned(Quat? a, Quat? b) =>
          a != null &&
          b != null &&
          ((a.x - b.x).abs() +
                  (a.y - b.y).abs() +
                  (a.z - b.z).abs() +
                  (a.w - b.w).abs()) >
              1e-4;
      if (pending case (final ct, final cf, final drawn, final same)?) {
        final late = !same && turned(prev?.$3, now.$3);
        if (same) rigSame++;
        if (late) {
          rigLate++;
          if (drawn) staleDrawn++;
        }
        stdout.writeln(
          'cut ${ct.toStringAsFixed(4)} f$cf ${drawn ? 'drawn' : 'held'} '
          'rig ${same
              ? 'same frame'
              : late
              ? 'NEXT FRAME'
              : 'unchanged'}',
        );
        pending = null;
      }
      final p = prev;
      if (p != null && now.$2 != null && p.$2 != null) {
        final jump = now.$1 != p.$1 || (now.$2! - p.$2!).length > 1.0;
        if (jump) {
          cuts++;
          pending = (t, g.frame, g.render.drawn, turned(p.$3, now.$3));
        }
      }
      prev = now;
      continue;
    }
    if (!inWindow(t)) {
      last.clear();
      continue;
    }
    final sc = g.scenes.bottomScene;
    final cam = sc?.camera;
    final b = StringBuffer(
      '${t.toStringAsFixed(4)} f${g.frame} '
      '${g.render.drawn ? '' : 'HELD '}'
      'cam=${cam?.name} ${cam == null ? '' : _v(cam.world.$1)}'
      '${postCam == null || cam == null || (postCam! - cam.world.$1).length < 1e-4 ? '' : ' (postUpdate saw ${_v(postCam!)})'}',
    );
    if (sc != null) {
      b.write(' layer=${g.choreLayer(sc)} chorecam=${g.choreCamera(sc)?.name}');
    }
    for (final n in (_opt(args, 'agents') ?? '').split(',')) {
      if (n.isEmpty) continue;
      final a = g.scenes.findAgent(n);
      if (a == null || !a.alive) continue;
      b.write(
        ' $n=${_v(a.world.$1)}/${_q(a.world.$2)}'
        ' local=${_v(a.localPos)}/${_q(a.localQuat)} parent=${a.parent?.name}:${a.parentNode.toRadixString(16)}',
      );
    }
    for (final n in (_opt(args, 'joints') ?? '').split(',')) {
      if (n.isEmpty) continue;
      final [agent, joint] = n.split(':');
      final m = g.runtime.world.worldOf(agent, joint: joint);
      final p = m.getTranslation();
      b.write(
        ' $n=${p.x.toStringAsFixed(3)},${p.y.toStringAsFixed(3)},${p.z.toStringAsFixed(3)}',
      );
      final la = g.runtime.debugLookAt[agent];
      if (la != null) {
        for (final MapEntry(:key, :value) in la.entries) {
          b.write(
            ' la$key=${value.x.toStringAsFixed(2)},${value.y.toStringAsFixed(2)}',
          );
        }
      }
    }
    final rig = g.scenes.findAgent('lightrig_rig');
    if (rig != null && rig.alive) b.write(' rig=${_q(rig.world.$2)}');
    final moved = <String>[];
    for (final s in g.scenes.active) {
      for (final a in s.agents) {
        if (!a.alive) continue;
        final w = a.world.$1;
        final p = last[a];
        last[a] = w;
        if (p == null || identical(a, cam) || identical(a, rig)) continue;
        final d = (w - p).length;
        if (d > 0.25) moved.add('${a.name}:${d.toStringAsFixed(2)}');
      }
    }
    // --chores-of=<agent>: the playing chores that hold the agent.
    final choresOf = _opt(args, 'chores-of');
    if (choreFilter != null || choresOf != null) {
      for (final i in g.runtime.engine.playing) {
        if (choreFilter != null && !i.data.name.contains(choreFilter)) continue;
        if (choresOf != null &&
            !i.agents.any((a) => a.sceneAgent == choresOf)) {
          continue;
        }
        b.write(
          ' [${i.data.name} ${i.controller.time.toStringAsFixed(3)}'
          ' x${i.controller.timeScale} s${i.controller.sceneScale}'
          ' p${i.controller.priority} c${i.controller.contribution.toStringAsFixed(3)}]',
        );
      }
    }
    if (luaEach != null) {
      b.write(' lua=${g.lua.sm.doString(luaEach).join(',')}');
    }
    if (moved.isNotEmpty) {
      b.write(' moved[${moved.length}] ${moved.take(8).join(' ')}');
    }
    stdout.writeln(b);
  }
  if (cutsOnly) {
    stdout.writeln(
      'cuts $cuts: rig turned in the cut frame $rigSame, the next frame '
      '$rigLate ($staleDrawn of them with the cut frame drawn)',
    );
  }
}
