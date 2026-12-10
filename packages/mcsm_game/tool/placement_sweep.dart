// Placement sweep: replays a route headless and flags, frame by frame,
// drawn agents placed where no walk or chore would put them (usage: --help).
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'placement_sweep/checks.dart';
import 'src/build_mods.dart';

const _usage = r'''
Placement sweep: replays a recorded route headless (as route_check does)
and, after every drawn frame (RenderDelay's held frames show nothing new),
looks at the agents the shown camera sees (the render step's view test,
DrawnAgents) and flags:

  origin           unattached, at the world origin, its entry away from it
  near-origin      a character within 2.5 m of the origin, its entry and
                   the camera over 10 m away (an in-place clip with nothing
                   under it)
  parent-origin    at its parent's origin while its scene entry stands away
  jump, turn       moved or turned further between two drawn frames than a
                   walk or chore carries an agent, with no camera cut or
                   scene change between them (a prop held on a bone only
                   when its parent changed: jump-reattach)
  attach-mismatch  its Location Info names another parent than its node's
  off-parent       held on a bone of a parent more than 5 m away
  shown-on-hidden  drawn on a hidden parent

Findings are grouped by kind and the chore placing the agent (its
highest-priority playing chore, else its parent's), one line a group with
the agents it holds.

  dart run tool/placement_sweep.dart <route.jsonl> [--slice=<dir>]
      [--from=<t>] [--until=<t>] [--snapshots=<dir>|off]
      [--kinds=<kind>,...] [--all=<file>] [--speed=<m/s>] [--origin=<m>]
      [--track=<agent>,...] [--lua=<chunk>]

--from starts at the latest snapshot before it (the run's `snapshots`, or
--snapshots; `off` replays from the route's start) and reports from it;
--all writes every finding, one a line; --track prints the agents' world
place, view and placing chore after every frame from --from, --lua a
chunk's results.
''';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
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
  if (pos.isEmpty) {
    stderr.write(_usage);
    exit(2);
  }
  final replay = InputReplay.file(pos.first);
  final header = jsonDecode(File(pos.first).readAsLinesSync().first) as Map;
  final slice =
      _opt(args, 'slice') ??
      (header['slice'] as String? ?? convertedSlice('ep201_male'));
  final from = double.tryParse(_opt(args, 'from') ?? '') ?? 0;
  final until = double.tryParse(_opt(args, 'until') ?? '') ?? double.infinity;
  final kinds = _opt(args, 'kinds')?.split(',').toSet();
  // --track=<agent>,...: each one's world, view and chore every frame.
  final track = _opt(args, 'track')?.split(',') ?? const <String>[];
  // --lua=<chunk>: run on the main state after every frame, its results
  // printed (a probe of the game's own state; reads only).
  final luaEach = _opt(args, 'lua');
  GameSession open() {
    late final GameSession g;
    g = GameSession(
      slice,
      time: () => replay.seed + g.clock.floor(),
      store: switch (replay.start?['store']) {
        final String store => UserStore(store, writable: false),
        _ => null,
      },
      dt: 1 / 60,
      log: (_) {},
    );
    return g;
  }

  final snapDir = _opt(args, 'snapshots');
  final started = openReplay(
    replay,
    open: open,
    boot: (g) => bootStart(g, replay.start!),
    time: from > 0 ? from : null,
    snapshots: snapDir != 'off',
    dirs: snapDir == null || snapDir == 'off' ? null : [snapDir],
    log: (m) => stderr.writeln(m),
  );
  final g = started.game;
  final sweep = PlacementSweep(
    g,
    limits: SweepLimits(
      speed: double.tryParse(_opt(args, 'speed') ?? '') ?? 12,
      origin: double.tryParse(_opt(args, 'origin') ?? '') ?? 0.05,
    ),
  );
  // --all=<file>: every finding as it is made.
  final all = switch (_opt(args, 'all')) {
    final path? => File(path).openWrite(),
    null => null,
  };
  if (all != null) {
    sweep.onFinding = (f) {
      if (kinds != null && !kinds.contains(f.kind)) return;
      all.writeln(
        '${f.t.toStringAsFixed(3)} f${f.frame} ${f.kind} ${f.agent} | '
        '${f.chore} | ${f.detail}',
      );
    };
  }
  final wall = Stopwatch()..start();
  while (g.runtime.time < until) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
    if (g.runtime.time < from) continue;
    sweep.afterFrame();
    if (luaEach != null) {
      stdout.writeln(
        'lua ${g.runtime.time.toStringAsFixed(3)} f${g.frame} '
        '${g.lua.sm.doString(luaEach).join(' ')}',
      );
    }
    for (final name in track) {
      final a = g.scenes.findAgent(name);
      final w = a?.world;
      stdout.writeln(
        'track ${g.runtime.time.toStringAsFixed(3)} f${g.frame} $name '
        '${w == null ? 'absent' : '${w.$1.x.toStringAsFixed(3)} ${w.$1.y.toStringAsFixed(3)} ${w.$1.z.toStringAsFixed(3)} '
                  'q ${w.$2.x.toStringAsFixed(3)} ${w.$2.y.toStringAsFixed(3)} ${w.$2.z.toStringAsFixed(3)} ${w.$2.w.toStringAsFixed(3)}'} '
        'drawn ${sweep.drawnPlace(name)?.map((v) => v.toStringAsFixed(3)).join(' ')} '
        'parent ${a?.parent?.name}@${a?.parent?.scene.name} '
        '${a?.hidden == true ? 'hidden ' : ''}'
        '${g.drawnAgents?.inView.contains(name.toLowerCase()) == true ? 'in view ' : ''}'
        '${g.render.drawn ? '' : 'held '}'
        'cam ${g.scenes.bottomScene?.camera?.name} '
        '| ${sweep.choreOf(name, sweep.topChores())}',
      );
    }
    if (g.frame % 12000 == 0) {
      stderr.writeln(
        't=${g.runtime.time.toStringAsFixed(1)} '
        '(${(wall.elapsedMilliseconds / 1000).toStringAsFixed(0)} s, '
        '${sweep.count} findings)',
      );
    }
  }
  final groups = [
    for (final e in sweep.groups.entries)
      if (kinds == null || kinds.contains(e.value.first.kind)) e.value,
  ]..sort((a, b) => a.first.t.compareTo(b.first.t));
  stdout.writeln(
    'placement sweep of ${pos.first}: t ${from.toStringAsFixed(1)}–'
    '${g.runtime.time.toStringAsFixed(1)}, ${sweep.frames} drawn frames, '
    '${sweep.cuts} cuts, ${groups.length} groups',
  );
  for (final grp in groups) {
    final f = grp.first, w = grp.worst;
    final names = grp.agents.keys.toList();
    stdout.writeln(
      '${f.kind.padRight(15)} ${f.chore} | ${names.length} agent'
      '${names.length == 1 ? '' : 's'} (${names.take(4).join(', ')}'
      '${names.length > 4 ? ', …' : ''}) | ${grp.count} frames in '
      '${grp.stretches} stretch${grp.stretches == 1 ? '' : 'es'}, '
      't ${f.t.toStringAsFixed(2)}–${grp.last.t.toStringAsFixed(2)}; '
      'worst ${w.agent} at ${w.t.toStringAsFixed(3)} (frame ${w.frame}): '
      '${w.detail}',
    );
  }
  await all?.close();
  stderr.writeln(
    'wall ${(wall.elapsedMilliseconds / 1000).toStringAsFixed(1)} s'
    '${started.snapshot == null ? ' (from the route\'s start)' : ' (from the snapshot at t ${started.snapshot!.time.toStringAsFixed(3)})'}',
  );
  exit(0);
}
