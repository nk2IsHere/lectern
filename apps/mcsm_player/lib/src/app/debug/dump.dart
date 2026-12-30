// The debug dump: the game's state as JSON, written with a screenshot and the route
// that reproduces it.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

List<double> _r(Iterable<double> xs) => [
  for (final x in xs) double.parse(x.toStringAsFixed(4)),
];

/// The state of [g] as plain JSON values.
Map<String, Object?> stateDump(GameSession g, {int logTail = 300}) {
  final rt = g.runtime;
  final lines = rt.log.lines;
  return {
    'time': rt.time,
    'frame': g.frame,
    'clock': g.clock,
    'focused': g.controls.focused,
    'cursor': [g.controls.cursor.x, g.controls.cursor.y],
    if (g.controls.hostCursor case final c?) 'hostCursor': [c.x, c.y],
    'cursorHidden': g.controls.cursorHidden,
    'keysDown': g.controls.keysDown.toList()..sort(),
    'rollover': g.controls.rollover?.name,
    'camera': rt.camera.current?.agent,
    'scenes': [
      for (final s in g.scenes.scenes)
        {
          'name': s.name,
          'active': s.active,
          if (s.active) ...{
            'hidden': s.hidden,
            'renderPriority': s.renderPriority,
            'timeScale': s.timeScale,
            'time': s.time,
            'agents': s.agents.length,
            'camera': s.camera?.name,
          },
        },
    ],
    'bottomScene': g.scenes.bottomScene?.name,
    'chores': [
      for (final c in rt.engine.playing)
        {
          'name': c.data.name,
          'time': c.controller.time,
          'length': c.controller.length,
          'priority': c.controller.priority,
          'contribution': c.controller.contribution,
          'looping': c.controller.looping,
          'paused': c.controller.paused,
          'sceneScale': c.controller.sceneScale,
          'agents': {for (final a in c.agents) a.sceneAgent}.toList(),
        },
    ],
    'agents': [
      for (final s in g.scenes.active)
        for (final a in s.agents)
          if (a.alive)
            {
              'name': a.name,
              'scene': s.name,
              'hidden': a.hidden,
              'position': _r([a.world.$1.x, a.world.$1.y, a.world.$1.z]),
              'rotation': _r([
                a.world.$2.x,
                a.world.$2.y,
                a.world.$2.z,
                a.world.$2.w,
              ]),
              if (rt.world.parentOf(a.name) case final li? when li.attached)
                'attachedTo': li.agent,
            },
    ],
    // The extensions' states, such as the UI mod's model.
    for (final (i, st) in g.extensions.states.indexed)
      g.extensions.extensions[i].id: ?st.dump(),
    'log': [
      for (final l in lines.skip(
        lines.length > logTail ? lines.length - logTail : 0,
      ))
        l,
    ],
  };
}

/// The player's mods of [g] for a dump's README, a line for each.
String modLines(GameSession g) => [
  if (g.extensions.routeHeader['mods'] case final List mods)
    for (final m in mods)
      if (m is Map)
        'Mod: ${m['id']} ${m['version']}, files ${m['hash']}, '
            '${m['program'] == null ? '' : 'program ${m['program']}, '}'
            'options ${jsonEncode(m['options'])}\n',
  if (g.extensions.routeHeader['programs'] case final List programs)
    for (final p in programs)
      if (p is Map)
        'Program of Lectern: ${p['id']} ${p['version']} ${p['program']}\n',
].join();

/// Writes `dumps/<n>/` under [runDir]: `state.json`, [screenshot] (PNG),
/// `route.jsonl` and a `README` with the command that reproduces it.
/// Returns the directory.
Directory writeDump(
  Directory runDir,
  GameSession g, {
  List<int>? screenshot,
  String? route,
  String? slice,
  List<String> notes = const [],
}) {
  final root = Directory('${runDir.path}/dumps')..createSync(recursive: true);
  var n = 1;
  while (Directory('${root.path}/$n').existsSync()) {
    n++;
  }
  final dir = Directory('${root.path}/$n')..createSync();
  File('${dir.path}/state.json').writeAsStringSync(
    const JsonEncoder.withIndent(
      ' ',
    ).convert({...stateDump(g), if (notes.isNotEmpty) 'notes': notes}),
  );
  if (screenshot != null) {
    File('${dir.path}/screenshot.png').writeAsBytesSync(screenshot);
  }
  if (route != null) File('${dir.path}/route.jsonl').writeAsStringSync(route);
  File('${dir.path}/README').writeAsStringSync(
    'Reproduce: prismarine run --app=apps/mcsm_player -- '
    '--route=${dir.path}/route.jsonl --start-at=t:${g.runtime.time.toStringAsFixed(3)}'
    '${slice == null ? '' : ' (slice $slice)'}\n'
    '${modLines(g)}',
  );
  return dir;
}
