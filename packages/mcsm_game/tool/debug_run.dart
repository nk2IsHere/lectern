// A debug-menu start run headless to its first choice and a little past it,
// for comparison with the exe's event log (usage: --help).
import 'dart:io';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show EventLog;

const _usage = '''
A scene entered as the shipped debug menu enters it (GameSession.
bootDebugEntry), run headless at 1/30 s with the audio bridge until its
first choice with an input choice, then (--choose) that choice's button
clicked as the exe harness clicks it (MouseL then Confirm, down then up, on
the button agent) and --after seconds more.

dart run tool/debug_run.dart <slice> --script=<Script> --out=<dir>
    [--command=<Lua>] [--choose=<n>] [--after=<s>] [--max=<s>]
    [--seed=<n>]

Writes <out>/events.jsonl (the runtime log, then the bridge's event starts
and stops as `sound` lines with `bridge: true`), <out>/route.jsonl (the run
as a route: route_check, route_bench and route_audio replay it) and
<out>/log.txt (the session log).
--choose: the button index (1-based, ui_dialog_mouse<n>); --after: seconds
after the click (default 15); --max: give up after this many seconds
(default 120); --seed: the time() seed (default fixedTimeSeed).
''';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

/// The bridge's starts and stops as runtime-log lines.
class _BridgeLog implements AudioSink {
  _BridgeLog(this.log);
  final EventLog log;
  final _paths = <int, String>{};

  @override
  void command(AudioCommand c, {double? at}) {
    final t = at ?? 0;
    switch (c) {
      case StartEvent(:final id, :final path):
        _paths[id] = path;
        _add(t, path, 'start');
      case StartSnapshot(:final id, :final path):
        _paths[id] = path;
        _add(t, path, 'start');
      case StopEvent(:final id) || StopChannel(:final id):
        _add(t, _paths[id] ?? '$id', 'stop');
      case StopSnapshot(:final id):
        _add(t, _paths[id] ?? '$id', 'stop');
      default:
    }
  }

  void _add(double t, String path, String state) => log.lines.add({
    't': t,
    'type': 'sound',
    'event': path,
    'state': state,
    'bridge': true,
  });
}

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

void main(List<String> args) {
  final pos = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  final script = _opt(args, 'script');
  final out = _opt(args, 'out');
  if (args.contains('--help') || pos.isEmpty || script == null || out == null) {
    stdout.write(_usage);
    return;
  }
  final slice = pos.first;
  final command = _opt(args, 'command');
  final choose = int.tryParse(_opt(args, 'choose') ?? '');
  final after = double.tryParse(_opt(args, 'after') ?? '') ?? 15;
  final max = double.tryParse(_opt(args, 'max') ?? '') ?? 120;
  final seed = int.tryParse(_opt(args, 'seed') ?? '') ?? fixedTimeSeed;
  Directory(out).createSync(recursive: true);
  final logOut = File('$out/log.txt').openWrite();
  late final GameSession g;
  g = GameSession(
    slice,
    log: (m) => logOut.writeln('${g.runtime.time.toStringAsFixed(3)} $m'),
    time: () => seed + g.clock.floor(),
  );
  final route = File('$out/route.jsonl').openWrite();
  final recorder = InputRecorder(
    g,
    seed: seed,
    slice: slice,
    start: {'kind': 'debug', 'script': script, 'command': command},
    sink: route,
  );
  g.bootDebugEntry(g.bootEpisodeSet, script, command);
  g.controls.focused = true;
  final audio = SliceAudio.load(slice);
  final bridge = AudioBridge(
    g.runtime,
    audio.banks,
    _BridgeLog(g.runtime.log),
    symbols: audio.symbols,
    log: (m) => logOut.writeln('${g.runtime.time.toStringAsFixed(3)} $m'),
    agentLive: (a) => g.scenes.findAgent(a)?.alive ?? false,
    entryLive: g.scenes.isLive,
    scenes: _Scenes(g),
  );
  double? choiceAt, end;
  g.runtime.log.listen((line) {
    if (line['type'] == 'choices' && choiceAt == null) {
      choiceAt = g.runtime.time;
      end = choose == null ? g.runtime.time : null;
    }
  });
  var clicked = false;
  while (g.runtime.time < max && g.sliceEnded == null) {
    final e = end;
    if (e != null && g.runtime.time >= e) break;
    // The click once the dialog's input map takes it (DialogChoices.lua's
    // EnableInput activates Dialog.imap some frames after the choices).
    if (choose != null && choiceAt != null && !clicked) {
      final button = g.scenes.findAgent('ui_dialog_mouse$choose');
      if (button != null && g.input.isActive('dialog.imap')) {
        for (final type in const [0, 1]) {
          for (final code in const [0x330, 0x300]) {
            g.post(InputEvent(code, type, controller: 4, agent: button));
          }
        }
        clicked = true;
        end = g.runtime.time + after;
      }
    }
    g.tick();
    bridge.update();
  }
  recorder.detach();
  File('$out/events.jsonl').writeAsStringSync(g.runtime.log.toJsonLines());
  route.close();
  logOut
    ..writeln(
      'choices at ${choiceAt?.toStringAsFixed(3)}, end '
      '${g.runtime.time.toStringAsFixed(3)}, clicked $clicked',
    )
    ..close();
  stdout.writeln(
    'choices at ${choiceAt?.toStringAsFixed(3)}, end '
    '${g.runtime.time.toStringAsFixed(3)}, clicked $clicked',
  );
}
