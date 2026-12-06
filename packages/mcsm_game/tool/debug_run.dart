// A debug-menu start run headless to its first choice and a little past it,
// for comparison with the exe's event log (usage: --help).
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show LuaNative, LuaTable, getStackInfo;

import 'oracle_events/bridge_log.dart';
import 'oracle_events/choice_clicker.dart';
import 'oracle_events/event_log_dump.dart';

const _usage = '''
A scene entered as the shipped debug menu enters it (GameSession.
bootDebugEntry), run headless at 1/30 s with the audio bridge until its
first choice with an input choice, then (--choose) the choices' buttons
clicked as the exe harness clicks them (MouseL then Confirm, down then up, on
the button agent) and --after seconds more, or to the slice's end.

dart run tool/debug_run.dart <slice> --script=<Script> --out=<dir>
    [--command=<Lua>] [--choose=<n>[,<n>...]] [--after=<s>] [--end]
    [--max=<s>] [--seed=<n>] [--values]
dart run tool/debug_run.dart <slice> --episode[=<choices>] --out=<dir>
    [--stop=<script> [--stop-frames=<n>]] [--fixed-idles] [--pin-seed] [--pin-idles=<file>
    [--idles-check=<n>]] [--choose=...] ...

Writes <out>/events.jsonl (the runtime log, then the bridge's event starts
and stops as `sound` lines with `bridge: true`), <out>/route.jsonl (the run
as a route: route_check, route_bench and route_audio replay it),
<out>/log.txt (the session log), <out>/eventlog.json (the event logs'
stored events at the end) and <out>/held.txt (the frames RenderDelay held
undrawn, by frame number and time: the exe shows the frame before).
--choose: each choice's button index in turn (1-based, ui_dialog_mouse<n>;
0 lets its timer run out), taken as tool/oracle_events/choice_clicker.dart
says; one index stops --after seconds after its click (default 15), a list
or --end runs to the slice's end; --max: give up after this many seconds
(default 120, 600 to the end); --seed: the time() seed (default
fixedTimeSeed); --values: the bridge's volumes, parameters and 3D values too
(`sound_value` lines).
--episode: a new game as the menu starts it (GameSession.bootEpisode;
<choices> as its `choices`, S2: the previous season's save number) in
place of a debug start; --stop: end <stop-frames> frames (default 60)
after the session's script becomes <script> (e.g. BeaconTown.lua), as the
exe reference's run ends; --fixed-idles: every idle starts at 0 at speed 1
(module_walk_animator.prop's "Idle Force Start" 0), as the reference has
them; --pin-idles=<file>: the oracle's idle times and speeds
(private/oracle/harness/idle_pins.lua's output) set into the run after the
frame its chore starts, and kept in the route's start (`idlePins`);
--window=<w>x<h>, --cursor=<x>,<y>: the window and the host pointer (0–1),
as the oracle's are (1280x720, 0.5,0.5), recorded in the route;
--pin-seed: every RandomSeed(0) at a boot takes --seed, as the S2 harness
pins it (kept in the route's start, `pinnedSeed`);
--log-random: each draw of the Lua generator (math.random, RandomInt,
RandomFloat) in <out>/random.jsonl with its call site, arguments and result,
as the reference's RAND_LUA emits the exe's;
--drive=<file>: a drive script (input/drive_script.dart: `[{"at": <Lua
expr>, "do": <Lua>}, …]`) taken after the frames its conditions hold, kept
in the route's start (`drive`);
--idles-check=<n>: the pinned idles' times <n> frames after the pins, in
<out>/idle_check.json (the harness script's idle_check.json to compare).
''';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void main(List<String> args) {
  final pos = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  final script = _opt(args, 'script');
  final out = _opt(args, 'out');
  final episode = args.contains('--episode') || _opt(args, 'episode') != null;
  if (args.contains('--help') ||
      pos.isEmpty ||
      (script == null && !episode) ||
      out == null) {
    stdout.write(_usage);
    return;
  }
  final slice = pos.first;
  final command = _opt(args, 'command');
  final picks = [
    for (final p in (_opt(args, 'choose') ?? '').split(',')) ?int.tryParse(p),
  ];
  final stop = _opt(args, 'stop')?.toLowerCase();
  final stopFrames = int.tryParse(_opt(args, 'stop-frames') ?? '') ?? 60;
  final toEnd = args.contains('--end') || picks.length > 1 || stop != null;
  final after = double.tryParse(_opt(args, 'after') ?? '') ?? 15;
  final max =
      double.tryParse(_opt(args, 'max') ?? '') ?? (toEnd ? 600.0 : 120.0);
  final seed = int.tryParse(_opt(args, 'seed') ?? '') ?? fixedTimeSeed;
  Directory(out).createSync(recursive: true);
  final logOut = File('$out/log.txt').openWrite();
  // The session logs and reads the clock while it is made.
  GameSession? made;
  final randomOut = args.contains('--log-random')
      ? File('$out/random.jsonl').openWrite()
      : null;
  final g = made = GameSession(
    slice,
    log: (m) => logOut.writeln(
      '${(made?.runtime.time ?? 0).toStringAsFixed(3)} $m',
    ),
    time: () => seed + (made?.clock ?? 0).floor(),
    onNewLua: randomOut == null
        ? null
        : (ctx) => _logRandom(ctx, randomOut, () => made!),
  );
  // The oracle's window and pointer (1280×720, the pointer at the
  // centre: its free walk's rollovers come from what lies under it).
  if (_opt(args, 'window') case final w?) {
    final p = w.split('x').map(int.parse).toList();
    g.setDevice(p[0], p[1]);
  }
  final Map<String, Object?> start;
  if (episode) {
    final asked = _opt(args, 'episode') ?? 'random';
    final used = g.bootEpisode(g.bootEpisodeSet, choices: asked);
    start = {'kind': 'episode', 'choices': used ?? asked};
  } else {
    g.bootDebugEntry(g.bootEpisodeSet, script!, command);
    start = {'kind': 'debug', 'script': script, 'command': command};
  }
  // Idles' random start times and speeds come from the exe's unseeded
  // global generator, whose state the whole session moves: the reference
  // fixes them and so does the run (areas/s2.md "Playback").
  // The oracle's idle phases (private/oracle/harness/idle_pins.lua), set
  // into the run when their chore starts.
  if (_opt(args, 'pin-idles') case final file?) {
    start['idlePins'] = jsonDecode(File(file).readAsStringSync());
    g.idlePins = IdlePins.fromJson(start['idlePins'])..attach(g);
  }
  // Every RandomSeed(0) at a boot takes the run's seed, as the S2 harness
  // pins it (its `seed` command), not the clock since the run began.
  if (args.contains('--pin-seed')) {
    start['pinnedSeed'] = g.pinnedSeed = seed;
  }
  if (_opt(args, 'drive') case final file?) {
    start['drive'] = jsonDecode(File(file).readAsStringSync());
    g.drive = DriveScript.fromJson(start['drive']);
  }
  if (args.contains('--fixed-idles')) {
    const fixed =
        'PropertySet("module_walk_animator.prop", "Idle Force Start", 0)';
    start['lua'] = fixed;
    g.runMain(fixed);
  }
  g.controls.focused = true;
  if (_opt(args, 'cursor') case final c?) {
    final p = c.split(',').map(double.parse).toList();
    g.controls.hostCursor = (x: p[0], y: p[1]);
  }
  // The route starts after the boot, as episode_probe's does: the boot's
  // own frames are the start's to replay.
  final route = File('$out/route.jsonl').openWrite();
  final recorder = InputRecorder(
    g,
    seed: seed,
    slice: slice,
    start: start,
    sink: route,
  );
  final audio = SliceAudio.load(slice);
  final bridge = AudioBridge(
    g.runtime,
    audio.banks,
    BridgeLog(g.runtime.log, values: args.contains('--values')),
    symbols: audio.symbols,
    log: (m) => logOut.writeln('${g.runtime.time.toStringAsFixed(3)} $m'),
    agentLive: (a) => g.scenes.findAgent(a)?.alive ?? false,
    entryLive: g.scenes.isLive,
    entrySerial: g.scenes.serialOf,
    scenes: GameAudioScenes(g),
  );
  double? choiceAt, end;
  g.runtime.log.listen((line) {
    if (line['type'] == 'choices' && choiceAt == null) {
      choiceAt = g.runtime.time;
      end = picks.isEmpty ? g.runtime.time : null;
    }
  });
  final idlesCheck = int.tryParse(_opt(args, 'idles-check') ?? '');
  final clicker = ChoiceClicker(g, picks);
  final held = StringBuffer();
  var stopIn = -1;
  while (g.runtime.time < max && g.sliceEnded == null) {
    final e = end;
    if (e != null && g.runtime.time >= e) break;
    if (stopIn < 0 && stop != null && g.currentScript.toLowerCase() == stop) {
      stopIn = stopFrames;
    }
    if (stopIn == 0) break;
    if (stopIn > 0) stopIn--;
    final clicked = clicker.clicks.length;
    clicker.beforeTick();
    if (!toEnd && clicker.clicks.length > clicked) {
      end = g.runtime.time + after;
    }
    g.tick();
    bridge.update();
    if (!g.render.drawn) {
      held.writeln('${g.frame} ${g.runtime.time.toStringAsFixed(4)}');
    }
    final pins = g.idlePins;
    if (idlesCheck != null &&
        pins?.appliedFrame != null &&
        g.frame == pins!.appliedFrame! + idlesCheck) {
      File('$out/idle_check.json').writeAsStringSync(
        jsonEncode({
          'frame': g.frame,
          'rows': [
            for (final a in pins.pinned)
              {
                'agent': a.name,
                'scene': a.scene.name,
                'time': a.baseLayers['Walk Animation - Idle']?.controller.time,
              },
          ],
        }),
      );
    }
  }
  final clicked = clicker.clicks.isNotEmpty;
  recorder.detach();
  File('$out/events.jsonl').writeAsStringSync(g.runtime.log.toJsonLines());
  File('$out/eventlog.json').writeAsStringSync(eventLogDump(g.events));
  File('$out/held.txt').writeAsStringSync(held.toString());
  route.close();
  randomOut?.close();
  logOut
    ..writeln(
      'choices at ${choiceAt?.toStringAsFixed(3)}, end '
      '${g.runtime.time.toStringAsFixed(3)}, clicked $clicked, choices '
      'shown ${clicker.shown}, slice end ${g.sliceEnded}',
    )
    ..close();
  stdout.writeln(
    'choices at ${choiceAt?.toStringAsFixed(3)}, end '
    '${g.runtime.time.toStringAsFixed(3)}, clicked $clicked, choices shown '
    '${clicker.shown}, slice end ${g.sliceEnded}',
  );
}

/// Wraps [ctx]'s Lua generator draws so each is written to [out] (frame,
/// time, function, the calling chunk and line, arguments, result).
void _logRandom(LuaContext ctx, IOSink out, GameSession Function() g) {
  final globals = ctx.vm.globals;
  LuaNative? wrap(String name, Object? f) {
    if (f is! LuaNative) return null;
    return LuaNative((L) {
      final args = [for (var i = 1; i <= L.getTop(); i++) L.arg(i)];
      final at = getStackInfo(L, 1);
      final n = f.fn(L);
      out.writeln(
        jsonEncode({
          'frame': g().frame,
          't': g().runtime.time,
          'fn': name,
          'site': at == null ? '?' : '${at.shortSrc}:${at.currentLine}',
          'args': args,
          'r': n > 0 ? L.arg(L.getTop()) : null,
        }),
      );
      return n;
    }, name);
  }

  if (globals.get('math') case final LuaTable math) {
    if (wrap('math.random', math.get('random')) case final w?) {
      math.set('random', w);
    }
  }
  for (final name in ['RandomInt', 'RandomFloat', 'RandomSeed']) {
    if (wrap(name, globals.get(name)) case final w?) globals.set(name, w);
  }
}
