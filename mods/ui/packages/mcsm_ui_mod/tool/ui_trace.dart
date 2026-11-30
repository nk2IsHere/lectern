// Replays a route headless and prints the UI model's changes (usage: --help).
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

const _usage = r'''
Replays a recorded route headless and prints each change of the UI model
that a UI mod's PrismUI calls and bindings make: a JSON line per changed
screen with the game time, the screen, whether it is open and its items.

  dart run tool/ui_trace.dart <route.jsonl> --slice=<episode> [--until=<s>]
      [--snap-at=<s>] [--screen=<name>]

--slice is the episode folder of a game folder whose stack holds the mod.
--snap-at writes a snapshot at that game time, reads it into a new
session and goes on with that one; the first line after it shows the
model as the restored session sends it (`"restored": true`).
--screen prints that screen's changes only.
''';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

GameSession _session(String slice, InputReplay replay) {
  late final GameSession g;
  return g = GameSession(
    slice,
    dt: 1 / 30,
    time: () => replay.seed + g.clock.floor(),
    store: switch (replay.start?['store']) {
      final String store => UserStore(store, writable: false),
      _ => null,
    },
  );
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

void main(List<String> args) {
  registerUiMod();
  if (args.contains('--help') || args.isEmpty) {
    stdout.write(_usage);
    exit(args.isEmpty ? 2 : 0);
  }
  final route = args.firstWhere((a) => !a.startsWith('--'));
  final slice = _opt(args, 'slice');
  if (slice == null) {
    stderr.writeln('ui_trace: give the episode with --slice=<folder>');
    exit(2);
  }
  final until = double.parse(_opt(args, 'until') ?? '1e9');
  var snapAt = double.tryParse(_opt(args, 'snap-at') ?? '');
  final only = _opt(args, 'screen');
  final replay = InputReplay.file(route);
  var g = _session(slice, replay);
  if (g.prismUi == null) {
    stderr.writeln('ui_trace: $slice has no UI mod in its stack');
    exit(1);
  }
  replay.bootWindow(g);
  _boot(g, replay.start!);
  final view = UiReplica();
  var restored = false;
  void show() {
    final ui = g.prismUi!;
    ui.update(g);
    final delta = ui.model.takeDelta();
    if (delta == null) return;
    view.apply(delta);
    for (final name in view.changed) {
      if (only != null && name != only) continue;
      final s = view.screens[name]!;
      stdout.writeln(
        jsonEncode({
          't': double.parse(g.runtime.time.toStringAsFixed(4)),
          if (restored) 'restored': true,
          'screen': name,
          'open': s.open,
          'items': {
            for (final MapEntry(:key, :value) in s.items.entries)
              key: {
                // JSON has no NaN. A value the game left unset prints as null.
                for (final MapEntry(key: k, value: v) in value.values.entries)
                  k: v is double && v.isNaN ? null : v,
              },
          },
        }),
      );
    }
    restored = false;
  }

  while (g.sliceEnded == null && g.runtime.time < until) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
    show();
    if (snapAt != null && g.runtime.time >= snapAt) {
      final reg = gameSnapRegistry();
      final bytes = g.writeSnapshot(reg);
      g = _session(slice, replay)..readSnapshot(reg, bytes);
      stderr.writeln(
        'ui_trace: restored a snapshot of t=${g.runtime.time} '
        '(${bytes.length} bytes)',
      );
      view.screens.clear();
      restored = true;
      show();
      // The rest of the route plays on the restored session.
      snapAt = null;
    }
  }
}
