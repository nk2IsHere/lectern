// Route Lua: replays a recorded route headless (as route_check does, from
// its start) and at each given game time runs a Lua chunk on the main state,
// printing what it returns (the harness's `lua` at a route's moment).
//
//   dart run tool/route_lua.dart <route.jsonl> --at=<t>[,<t>...]
//       --lua=<chunk | @file> --slice=<dir> [--pre=<chunk | @file>]
//       [--window=<w>x<h>]
//
// --pre runs once after the boot, before the first frame (e.g. a pref).
// After the route's last frame the game goes on at 1/60 s with focus and no
// input (ROUTE_LUA_FPS=30: at 1/30 s, as a capture does). --window sets the
// device size (the route's otherwise). ROUTE_LUA_TEXTLINES=1 also prints
// each text agent's linked subtitle line (time, length, playback fraction).
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_game/src/text2.dart' show textLineProgress;

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void main(List<String> args) {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final replay = InputReplay.file(pos.first);
  String code(String v) =>
      v.startsWith('@') ? File(v.substring(1)).readAsStringSync() : v;
  final lua = code(_opt(args, 'lua')!);
  final pre = _opt(args, 'pre');
  final ats = [for (final t in _opt(args, 'at')!.split(',')) double.parse(t)]
    ..sort();
  final slice = _opt(args, 'slice')!;
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: replay.start!['store'] is String
        ? UserStore(replay.start!['store']! as String, writable: false)
        : null,
    dt: 1 / 60,
    log: (m) {
      if (Platform.environment['ROUTE_LUA_LOG'] == '1') stderr.writeln(m);
    },
  );
  final win = _opt(args, 'window')?.split('x');
  if (win != null) {
    g.setDevice(int.parse(win[0]), int.parse(win[1]));
  } else {
    replay.bootWindow(g);
  }
  final start = replay.start!;
  final set = g.slice.episodeSet ?? 'Minecraft101';
  switch (start['kind']) {
    case 'debug':
      g.bootDebugEntry(
        set,
        start['script']! as String,
        start['command'] as String?,
      );
    case 'episode':
      g.bootEpisode(set, choices: start['choices'] as String? ?? 'random');
    case 'continue':
      g.bootContinue(set, save: start['save'] as String?);
    case 'load':
      g.bootLoadGame(set, start['bundle']! as String);
    default:
      g.boot();
  }
  if (pre != null) {
    for (final x in g.lua.sm.doString(code(pre))) {
      print('pre: $x');
    }
  }
  for (final at in ats) {
    while (g.clock < at) {
      final dt = replay.beforeTick(g);
      if (dt == null) g.focused = true;
      g.tick(
        dt ??
            1 /
                (int.tryParse(Platform.environment['ROUTE_LUA_FPS'] ?? '') ??
                    60),
      );
    }
    print('> t=${g.clock.toStringAsFixed(4)} frame=${g.frame}');
    for (final x in g.lua.sm.doString(lua)) {
      print(x);
    }
    if (Platform.environment['ROUTE_LUA_TEXTLINES'] == '1') {
      for (final sc in g.scenes.active) {
        for (final a in sc.agents) {
          final rc = a.textLine?.controller;
          if (rc == null) continue;
          print(
            'textLine ${a.name}: time=${rc.time} length=${rc.length} '
            'p=${textLineProgress(a)}',
          );
        }
      }
    }
  }
}
