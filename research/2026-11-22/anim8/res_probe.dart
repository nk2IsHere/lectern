// Replays a recorded route headless and, every frame in [from, until],
// prints for each agent named: every playing chore resource that binds it
// (resource index, name, priority, controller time, contribution and
// additive mix, nested chores included), the chore engine's mover mix for
// it (value and weight), its Location Info and its node's local transform.
//   (research/2026-11-22/anim7/res_probe.dart with --snap-at taking a comma
//   list of times, --slice=<dir> and --store=<dir> for a slice and a save
//   store at other paths than the route's header names, and --pos-only printing each agent's world place
//   and visibility alone.)
//   cp res_probe.dart <worktree>/packages/mcsm_game/tool/ (the native
//   assets' hooks run for a package's own entry points), then from there:
//   dart run tool/res_probe.dart <route.jsonl> <from> <until> <agent>,...
//       [--joints=<name>,...] [--no-res] [--snapshots=<dir>]
//       [--snap-at=<t>,... --snap-dir=<dir>] [--slice=<dir>] [--store=<dir>] [--pos-only]
//       [--props=<key>;...]
// --snap-at writes a snapshot of the replay at that time into --snap-dir,
// so a later probe starts there (--snapshots=<dir>).
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_game/mcsm_game.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

String _f(double v) => v.toStringAsFixed(5);

Future<void> main(List<String> args) async {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final route = pos[0];
  final from = double.parse(pos[1]), until = double.parse(pos[2]);
  final agents = pos[3].split(',');
  final replay = InputReplay.file(route);
  final header = jsonDecode(File(route).readAsLinesSync().first) as Map;
  final slice = _opt(args, 'slice') ?? header['slice'] as String;
  final snapDir = _opt(args, 'snapshots');
  final snapTimes = [
    for (final v in (_opt(args, 'snap-at') ?? '').split(','))
      if (double.tryParse(v) case final double d) d,
  ];
  final snapAt = snapTimes.isEmpty ? null : snapTimes.first;
  final posOnly = args.contains('--pos-only');
  final props = _opt(args, 'props')?.split(';') ?? const <String>[];
  final snapOut = _opt(args, 'snap-dir');
  final joints = _opt(args, 'joints')?.split(',') ?? const <String>[];
  final quiet = args.contains('--no-res');
  final mouth = _opt(args, 'mouth');
  GameSession open() {
    late final GameSession g;
    g = GameSession(
      slice,
      time: () => replay.seed + g.clock.floor(),
      store: switch (_opt(args, 'store') ?? replay.start?['store']) {
        final String store => UserStore(store, writable: false),
        _ => null,
      },
      dt: 1 / 60,
      log: (_) {},
    );
    return g;
  }

  final start = minOf(from, snapAt ?? from);
  final started = openReplay(
    replay,
    open: open,
    boot: (g) => bootStart(g, replay.start!),
    time: start,
    dirs: snapDir == null ? null : [snapDir],
    log: (m) => stderr.writeln(m),
  );
  final g = started.game;
  // The render step's view test, as the player and placement_sweep run it
  // (whose skeletons mix).
  g.drawnAgents;
  var snapNext = 0;
  while (g.runtime.time < until) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
    final t = g.runtime.time;
    if (snapNext < snapTimes.length &&
        t >= snapTimes[snapNext] &&
        snapOut != null) {
      Directory(snapOut).createSync(recursive: true);
      ReplaySnapshots(
        snapOut,
        replay,
        prune: false,
        log: stderr.writeln,
      ).take(g);
      stderr.writeln('snapshot at ${t.toStringAsFixed(4)}');
      snapNext++;
    }
    if (t < from) continue;
    stdout.writeln('frame ${t.toStringAsFixed(4)} f${g.frame}');
    final e = g.runtime.engine;
    if (posOnly) {
      for (final name in agents) {
        final a = g.scenes.findAgent(name);
        if (a == null) {
          stdout.writeln('  $name none');
          continue;
        }
        final w = a.world;
        stdout.writeln(
          '  $name world ${_v(w.$1)} ${_q(w.$2)} '
          'vis ${g.runtime.properties(a.name)['Runtime: Visible']} '
          'drawn ${g.drawnAgents?.drawnLast(a.name)}',
        );
      }
      continue;
    }
    for (final name in agents) {
      final low = name.toLowerCase();
      void walk(ChoreInst c, String path) {
        for (final ai in c.agents) {
          final hit = ai.sceneAgent.toLowerCase() == low;
          for (final b in ai.bindings) {
            if (hit) {
              final r = b.resource;
              stdout.writeln(
                '  $name res ${b.index} ${r.name} pri ${b.controller.priority} '
                't ${_f(b.time)} c ${_f(b.contribution)} '
                'am ${_f(b.additiveMix)} choreT ${_f(b.choreTime)} | $path',
              );
            }
            final n = b.nested;
            if (n != null) walk(n, '$path>${n.data.name}');
          }
        }
      }

      for (final c in quiet ? const <ChoreInst>[] : e.playing) {
        walk(c, '${c.data.name}@${_f(c.controller.time)}');
      }
      final s = g.runtime.states[name] ?? g.runtime.states[low];
      final m = s?.mover;
      stdout.writeln(
        '  $name mover ${m == null ? 'none' : '${_q(m.rotation)} ${_v(m.translation)}'} '
        'w ${s == null ? '-' : _f(s.moverWeight)} '
        'tr ${s?.moverTransient == null ? 'none' : '${_q(s!.moverTransient!.rotation)} ${_v(s.moverTransient!.translation)}'} '
        'trw ${s == null ? '-' : _f(s.moverTransientWeight)} '
        'add ${s?.moverAdditive != null} trAdd ${s?.moverTransientAdditive != null} '
        'anchor ${g.runtime.world.anchor(name) == null ? '-' : _q(g.runtime.world.anchor(name)!.rotation)}',
      );
      // As AgentGetControllers lists them (chores, blend graphs, walk and
      // idle controllers).
      final a = g.scenes.findAgent(name);
      if (a != null) {
        for (final c in g.agentControllers(a.name, a)) {
          stdout.writeln(
            '  $name ctl pri ${c.priority} len ${_f(c.length)} '
            't ${_f(c.time)} c ${_f(c.contribution)} '
            '${g.choreOf[c] ?? ''}',
          );
        }
      }
      if (a != null) {
        for (final k in props) {
          stdout.writeln(
            '  $name prop $k = ${g.runtime.properties(a.name)[k]}',
          );
        }
      }
      if (a != null && args.contains('--style')) {
        final pv = g.runtime.properties(a.name);
        stdout.writeln(
          '  $name style idle ${pv['Style Idle']} on ${pv['Style Idles On']} '
          'guide ${pv['Style Guide']} idle2 ${pv['Style Idle2']}',
        );
      }
      if (a != null && mouth != null) {
        final pv = g.runtime.properties(a.name);
        final vis = [
          for (final sh in _shapes)
            if (pv['Mesh ${mouth}_mouth$sh - Visible'] == true) sh,
        ];
        stdout.writeln(
          '  $name mouth shape ${pv['Speaker - Mouth Shape']} vis $vis',
        );
      }
      if (a != null) {
        final pv = g.runtime.properties(a.name);
        stdout.writeln(
          '  $name meshkeys list ${pv['D3D Mesh List']} one ${pv['D3D Mesh']} '
          'drawn ${g.drawnAgents?.drawnLast(a.name)}',
        );
      }
      // --joints=<name>,...: each joint's world place and its local value.
      for (final j in joints) {
        final w = g.runtime.world.worldOf(name, joint: j);
        final t = w.getTranslation();
        final lv = g.runtime.world.pose(name)?[j];
        stdout.writeln(
          '  $name joint $j world ${_v(t)} ${_mq(w.storage)} '
          'scale ${_f(_len(w.storage, 0))},${_f(_len(w.storage, 4))},${_f(_len(w.storage, 8))} '
          'local ${lv == null ? '-' : '${_q(lv.rotation)} ${_v(lv.translation)}'}',
        );
      }
      for (final l in e.clipLayers) {
        if (l.agent.toLowerCase() != low) continue;
        final c = l.controller;
        stdout.writeln(
          '  $name clip ${l.anm} pri ${c.priority} t ${_f(c.time)} '
          'c ${_f(c.contribution)} own ${_f(c.ownContribution)} mover ${l.mover} '
          '${l.blend == null ? '' : 'blend ${[for (final (n, bc) in l.blend!) '$n@${_f(bc.time)}x${_f(bc.ownContribution)}'].join(' ')}'}',
        );
      }
      if (a != null) {
        final w = a.world;
        stdout.writeln(
          '  $name scene parent ${a.parent?.name}/${a.parentNode.toRadixString(16)} '
          'world ${_v(w.$1)} ${_q(w.$2)} '
          'local ${_v(a.localPos)} ${_q(a.localQuat)}',
        );
      }
      final li = g.runtime.world.parentOf(name);
      final l = g.runtime.world.local(name);
      stdout.writeln(
        '  $name li ${li?.agent}/${li?.node} att ${li?.attached} '
        'local ${_q(l.rotation)} ${_v(l.translation)}',
      );
    }
  }
  exit(0);
}

double minOf(double a, double b) => a < b ? a : b;

String _q(dynamic q) => 'q(${_f(q.x)},${_f(q.y)},${_f(q.z)},${_f(q.w)})';
String _v(dynamic v) => '(${_f(v.x)},${_f(v.y)},${_f(v.z)})';

// A column-major matrix's rotation as a quaternion (unit scale assumed).
String _mq(List<double> m) {
  final m00 = m[0], m10 = m[1], m20 = m[2];
  final m01 = m[4], m11 = m[5], m21 = m[6];
  final m02 = m[8], m12 = m[9], m22 = m[10];
  final tr = m00 + m11 + m22;
  double x, y, z, w;
  if (tr > 0) {
    final s = 2 * _sqrt(tr + 1);
    w = s / 4;
    x = (m21 - m12) / s;
    y = (m02 - m20) / s;
    z = (m10 - m01) / s;
  } else if (m00 > m11 && m00 > m22) {
    final s = 2 * _sqrt(1 + m00 - m11 - m22);
    w = (m21 - m12) / s;
    x = s / 4;
    y = (m01 + m10) / s;
    z = (m02 + m20) / s;
  } else if (m11 > m22) {
    final s = 2 * _sqrt(1 + m11 - m00 - m22);
    w = (m02 - m20) / s;
    x = (m01 + m10) / s;
    y = s / 4;
    z = (m12 + m21) / s;
  } else {
    final s = 2 * _sqrt(1 + m22 - m00 - m11);
    w = (m10 - m01) / s;
    x = (m02 + m20) / s;
    y = (m12 + m21) / s;
    z = s / 4;
  }
  return 'q(${_f(x)},${_f(y)},${_f(z)},${_f(w)})';
}

double _len(List<double> m, int c) =>
    _sqrt(m[c] * m[c] + m[c + 1] * m[c + 1] + m[c + 2] * m[c + 2]);

double _sqrt(double v) {
  var g = v < 1 ? 1.0 : v;
  for (var i = 0; i < 60; i++) {
    g = (g + v / g) / 2;
  }
  return g;
}

const _shapes = [
  'AA',
  'AH',
  'Default',
  'EE',
  'FV',
  'Happy',
  'HappyB',
  'HappyC',
  'I',
  'LL',
  'MM',
  'NN',
  'None',
  'O',
  'SH',
  'SS',
  'Scared',
  'TH',
  'U',
];
