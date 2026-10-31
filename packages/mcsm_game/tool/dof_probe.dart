// DOF probe: replays a route headless (as route_bench does) and prints the
// scene camera's depth-of-field keys (the ones CameraLens.lua / AutoFocuser.lua
// set and the render view reads) every --every seconds in [--from, --until].
//
//   dart run tool/dof_probe.dart <route.jsonl> --from=<s> --until=<s>
//       [--every=<s>] [--slice=<dir>] [--lua=<chunk.lua>]
//   dart run tool/dof_probe.dart seed --slice=<treehouse slice> ...
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

const _lua = r'''
local cam = nil
local sc = Game_GetScene and Game_GetScene()
if sc then cam = SceneGetCamera(sc) end
if not cam then rec('nocam') return end
local function g(k) if AgentHasProperty(cam, k) then return tostring(AgentGetProperty(cam, k)) end return '-' end
rec(AgentGetName(cam), 'en=' .. g('Depth Of Field Enabled'), 'near=' .. g('Depth Of Field - Near'),
  'far=' .. g('Depth Of Field - Far'), 'fon=' .. g('Depth Of Field Fall Off - Near'),
  'fof=' .. g('Depth Of Field Fall Off - Far'), 'maxn=' .. g('Depth Of Field Max - Near'),
  'maxf=' .. g('Depth Of Field Max - Far'), 'cov=' .. g('Depth Of Field Coverage Boost'),
  'focus=' .. g('Lens - Focus Distance'), 'lens=' .. g('Lens - Current Lens'),
  'fl=' .. g('Lens - Focal Length'), 'ap=' .. g('Lens - Aperture'),
  'af=' .. g('Lens - Auto Focus Enabled'), 'fov=' .. g('Field of View'))
''';

void main(List<String> args) {
  final routePath = args.firstWhere((a) => !a.startsWith('--'));
  final from = double.parse(_opt(args, 'from') ?? '0');
  final until = double.parse(_opt(args, 'until') ?? '1e9');
  final every = double.parse(_opt(args, 'every') ?? '0.1');
  // `seed` boots the slice's own entry (the treehouse D1) at 1/60 s.
  final replay = routePath == 'seed' ? null : InputReplay.file(routePath);
  final slice =
      _opt(args, 'slice') ??
      (replay?.start?['slice'] as String?) ??
      mcsmPath('converted/s1/slices/ep101');
  var now = 0.0;
  late final GameSession g;
  g = GameSession(
    slice,
    time: replay == null ? null : () => replay.seed + g.clock.floor(),
    // `seed`: a capture's default time() seed.
    timeSeed: replay == null ? fixedTimeSeed : null,
    // A new game or debug-menu start records no store.
    store: switch (replay?.start?['store']) {
      final String store => UserStore(store, writable: false),
      _ => null,
    },
    dt: replay == null ? 1 / 60 : 1 / 30,
    onNewLua: (ctx) => ctx.vm.globals.set(
      'rec',
      LuaNative((L) {
        final n = L.getTop();
        print(
          [
            now.toStringAsFixed(3),
            for (var i = 1; i <= n; i++) L.toLString(i) ?? 'nil',
          ].join('\t'),
        );
        return 0;
      }, 'rec'),
    ),
  );
  if (replay == null) {
    g
      ..boot()
      ..focused = true;
  } else {
    replay.bootWindow(g);
    // The route's own start (route_check's _boot): a debug-menu entry,
    // a continue or a load, else a new game.
    final start = replay.start!;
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
      default:
        g.bootEpisode(set, choices: start['choices'] as String? ?? 'random');
    }
  }
  // --lua=<file>: another chunk to run instead (it reports with rec(...)).
  final luaFile = _opt(args, 'lua');
  final lua = luaFile == null ? _lua : File(luaFile).readAsStringSync();
  var next = from;
  while (g.sliceEnded == null && g.runtime.time < until) {
    final dt = replay == null ? 1 / 60 : replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
    now = g.runtime.time;
    if (now >= next) {
      next = now + every;
      g.runMain(lua);
    }
  }
  stderr.writeln(
    'dof_probe: stopped at t ${g.runtime.time.toStringAsFixed(3)}',
  );
}
