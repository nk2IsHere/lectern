/// Plays an S2 debug start headless to a chore time and writes what the S2
/// frame reads from the session at that frame: the camera (agent, field of
/// view, clip planes, world matrix) and every drawn mesh agent (meshes,
/// visibility, world matrix), as JSON. The frame-exact check of the S2 look
/// compares the constants built from it with an oracle capture of the same
/// frame (the s2r research tools).
///
/// ```
/// dart run tool/s2_frame_state.dart <slice> --script=OrderHallTreasureRoom201
///     --chore=cs_Enter_1 --time=3.5333 --out=<file.json>
/// ```
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

Future<void> main(List<String> args) async {
  final pos = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  final script = _opt(args, 'script');
  final out = _opt(args, 'out');
  if (pos.isEmpty || script == null || out == null) {
    stdout.writeln(
      'usage: s2_frame_state.dart <slice> --script=<Script> '
      '--chore=<name part> --time=<s> --out=<file>',
    );
    return;
  }
  final chore = _opt(args, 'chore') ?? 'cs_Enter_1';
  final want = double.parse(_opt(args, 'time') ?? '3.5333');
  late final GameSession g;
  g = GameSession(
    pos.first,
    log: (_) {},
    time: () => fixedTimeSeed + g.clock.floor(),
  );
  g.bootDebugEntry(g.bootEpisodeSet, script, null);
  g.controls.focused = true;
  double? at;
  for (var i = 0; i < 20000 && g.runtime.time < 300; i++) {
    g.tick();
    for (final c in g.runtime.engine.playing) {
      if (c.data.name.contains(chore) && c.controller.time >= want - 1e-4) {
        at = c.controller.time;
      }
    }
    if (at != null) break;
  }
  if (at == null) {
    stderr.writeln('$chore never reached $want s');
    exitCode = 1;
    return;
  }
  final rt = g.runtime;
  final view = rt.camera.current;
  List<double> m(String agent) => rt.world.worldOf(agent).storage.toList();
  final agents = <Map<String, Object?>>[];
  for (final a in rt.slice.allAgents) {
    final meshes = (a.json['meshes'] as List?) ?? const [];
    if (meshes.isEmpty) continue;
    final live = g.scenes.findAgent(a.name);
    agents.add({
      'name': a.name,
      'scene': a.scene,
      'live': live != null,
      'hidden': live?.hidden,
      'visible': rt.properties(a.name)['Runtime: Visible'],
      'meshes': meshes,
      'world': m(a.name),
    });
  }
  File(out).writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert({
      'time': rt.time,
      'choreTime': at,
      'camera': view == null
          ? null
          : {
              'agent': view.agent,
              'fov': view.fovDegrees,
              'near': view.near,
              'far': view.far,
              'world': m(view.agent),
            },
      'agents': agents,
    }),
  );
  stdout.writeln('frame at ${rt.time}: $chore at $at, ${agents.length} agents');
}
