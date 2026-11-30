// Logs the presentation UI scenes and chores a run opens (usage: --help).
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import '../../../../../packages/mcsm_game/tool/corpus/fingerprint.dart';

const _usage = r'''
Runs a slice headless at 1/30 s and prints a JSON line for each change of
a ui_* scene (added, shown, hidden, removed) and each chore that starts
with a ui_ name or plays on an agent with one, with the game time. A log
line of the session that mentions a ui_ name is printed too.

  dart run tool/ui_scenes.dart <slice> --route=<route.jsonl> [options]
  dart run tool/ui_scenes.dart <slice> --script=<Script> [--command=<Lua>]
      [options]
  dart run tool/ui_scenes.dart <slice> --episode[=<choices>] [options]

--route replays a recorded route (its start), then goes on with no input.
--script enters a scene as the shipped debug menu does. --episode starts a
new game of the slice's episode.

Options:
  --until=<s>        stops at that game time (default 600)
  --match=<a,b>      prints only scenes and chores whose names hold one of
                     those parts (lower case)
  --all              prints every ui_ scene
  --log              prints every log line of the session
  --trace=<screen>   prints the UI model's screen after each tick that
                     changed it, in ui_trace's form (a slice with the UI mod)
  --snap-at=<s>      writes a snapshot at that time, reads it into a new
                     session and goes on with that one
  --fp=<file>        writes the corpus fingerprint's lines of every tick
  --window=<w>x<h>   the device size (the route's, else the session's)
  --lua=<t>:<chunk>  runs a Lua chunk on a new thread at that game time,
                     as a press of a hidden button would (repeatable)
''';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a == '--$name') return '';
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

/// The parts of the presentation screens' scene and chore names.
const _presentation = [
  'titlecard',
  'locationcard',
  'previouslyon',
  'nexttimeon',
  'credits',
  'endofepisode',
  'letterbox',
  'vignette',
  'videoplayer',
  'keyart',
  'openingcredits',
  'closingcredits',
  'stats',
  'cubestat',
];

void main(List<String> args) {
  registerUiMod();
  final pos = args.where((a) => !a.startsWith('--')).toList();
  if (args.contains('--help') || pos.isEmpty) {
    stdout.write(_usage);
    exit(pos.isEmpty ? 2 : 0);
  }
  final slice = pos.first;
  final until = double.parse(_opt(args, 'until') ?? '600');
  var snapAt = double.tryParse(_opt(args, 'snap-at') ?? '');
  final all = args.contains('--all');
  final logAll = args.contains('--log');
  final traced = _opt(args, 'trace');
  final match = _opt(args, 'match')?.split(',') ?? _presentation;
  bool wanted(String lower) =>
      lower.contains('ui_') && (all || match.any(lower.contains));
  void out(Map<String, Object?> m) => stdout.writeln(jsonEncode(m));

  final routePath = _opt(args, 'route');
  final replay = routePath == null ? null : InputReplay.file(routePath);
  late GameSession g;
  GameSession session() => GameSession(
    slice,
    dt: 1 / 30,
    log: (line) {
      final l = line.toLowerCase();
      if (logAll || l.contains('ui_') && (all || match.any(l.contains))) {
        out({'t': _t(g), 'log': line});
      }
    },
    time: replay == null ? null : () => replay.seed + g.clock.floor(),
    timeSeed: replay == null ? fixedTimeSeed : null,
    store: switch (replay?.start?['store']) {
      final String store => UserStore(store, writable: false),
      _ => null,
    },
  );
  g = session();
  final set = g.bootEpisodeSet;
  final win = _opt(args, 'window')?.split('x');
  if (win != null) g.setDevice(int.parse(win[0]), int.parse(win[1]));
  final luaAt = [
    for (final a in args)
      if (a.startsWith('--lua=')) a.substring(6),
  ];
  if (replay != null) {
    replay.bootWindow(g);
    _bootRoute(g, set, replay.start!);
  } else if (_opt(args, 'script') case final script?) {
    g.bootDebugEntry(set, script, _opt(args, 'command'));
  } else if (_opt(args, 'episode') case final choices?) {
    g.bootEpisode(set, choices: choices.isEmpty ? 'random' : choices);
  } else {
    g.boot();
  }
  final fpPath = _opt(args, 'fp');
  final fpOut = fpPath == null ? null : File(fpPath).openWrite();
  var fp = fpOut == null ? null : Fingerprinter(g);

  final view = UiReplica();
  var restored = false;
  void trace() {
    final ui = g.prismUi;
    if (traced == null || ui == null) return;
    ui.update(g);
    final delta = ui.model.takeDelta();
    if (delta == null) return;
    view.apply(delta);
    if (!view.changed.contains(traced)) return;
    final s = view.screens[traced]!;
    out({
      't': _t(g),
      if (restored) 'restored': true,
      'screen': traced,
      'open': s.open,
      'items': {
        for (final MapEntry(:key, :value) in s.items.entries) key: value.values,
      },
    });
  }

  final sceneState = <String, String>{};
  var seen = <Object>{};
  var routeOn = replay != null;
  while (g.sliceEnded == null && g.runtime.time < until) {
    var dt = 1 / 30;
    if (routeOn) {
      final d = replay!.beforeTick(g);
      if (d == null) {
        routeOn = false;
        out({'t': _t(g), 'route': 'ended'});
      } else {
        dt = d;
      }
    }
    g.tick(dt);
    while (luaAt.isNotEmpty &&
        g.runtime.time >= double.parse(luaAt.first.split(':').first)) {
      final chunk = luaAt.removeAt(0);
      g.lua.sm.doString(chunk.substring(chunk.indexOf(':') + 1)).toList();
      out({'t': _t(g), 'lua': chunk});
    }
    if (fp != null) {
      for (final l in fp.frame()) {
        fpOut!.writeln(l);
      }
    }
    trace();
    restored = false;
    if (snapAt != null && g.runtime.time >= snapAt) {
      final reg = gameSnapRegistry();
      final bytes = g.writeSnapshot(reg);
      g = session()..readSnapshot(reg, bytes);
      if (fpOut != null) fp = Fingerprinter(g);
      out({'t': _t(g), 'snapshot': bytes.length});
      view.screens.clear();
      restored = true;
      g.prismUi?.model.sendAll();
      trace();
      snapAt = null;
    }
    _scenes(g, wanted, sceneState, out);
    seen = _chores(g, wanted, seen, out);
  }
  out({'t': _t(g), 'end': g.sliceEnded ?? 'until'});
  fpOut?.close();
}

void _scenes(
  GameSession g,
  bool Function(String) wanted,
  Map<String, String> sceneState,
  void Function(Map<String, Object?>) out,
) {
  final names = <String>{};
  for (final s in g.scenes.scenes) {
    if (!wanted(s.nameLower)) continue;
    names.add(s.nameLower);
    final state = !s.active
        ? 'inactive'
        : s.hidden
        ? 'hidden'
        : 'shown';
    if (sceneState[s.nameLower] != state) {
      sceneState[s.nameLower] = state;
      out({'t': _t(g), 'scene': s.name, 'state': state});
    }
  }
  for (final k in sceneState.keys.toList()) {
    if (!names.contains(k)) {
      sceneState.remove(k);
      out({'t': _t(g), 'scene': k, 'state': 'gone'});
    }
  }
}

Set<Object> _chores(
  GameSession g,
  bool Function(String) wanted,
  Set<Object> seen,
  void Function(Map<String, Object?>) out,
) {
  final now = <Object>{};
  for (final inst in g.runtime.engine.playing) {
    now.add(inst);
    if (seen.contains(inst)) continue;
    final d = inst.data;
    final agents = [
      for (final a in d.agents)
        if (wanted(a.name.toLowerCase())) a.name,
    ];
    if (!wanted(d.name.toLowerCase()) && agents.isEmpty) continue;
    out({
      't': _t(g),
      'chore': d.name,
      'length': double.parse(inst.controller.length.toStringAsFixed(3)),
      if (agents.isNotEmpty) 'agents': agents.take(8).toList(),
    });
  }
  return now;
}

double _t(GameSession g) => double.parse(g.runtime.time.toStringAsFixed(3));

void _bootRoute(GameSession g, String set, Map<String, Object?> start) {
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
