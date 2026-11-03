// A debug-menu start run headless at 1/30 s with S2's Enlighten update, for
// comparison with the S2 oracle's Enlighten dumps (usage: --help).
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_game/src/enlighten/enlighten_update.dart';

const _usage = '''
dart run tool/enlighten_run.dart <slice> --script=<Script> --scene=<scene>
    [--after=<frames>] [--lua=<Lua>] [--frames=<n>] [--out=<dir>]
    [--bench=<frames>] [--threads=<n>]

Boots the debug entry, runs until <scene> is active, then --after frames
more (as the oracle sessions wait then step), runs --lua (as the harness's
lua command between frames), then --frames frames, printing each frame's
gathered Enlighten lights; with --out, writes each frame's output textures
as out_f<k>_<system>.bin (frame 1 is the first after the Lua), as the
oracle's dumps are named. --bench: after that, the given frames timed: the
Enlighten step on the session's thread (gather, hand-over, start; with the
wait for the frame before) and each frame's solve on the library's driver
thread; --threads: the workers per scene (default 2).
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
  final script = _opt(args, 'script'), scene = _opt(args, 'scene');
  if (args.contains('--help') ||
      pos.isEmpty ||
      script == null ||
      scene == null) {
    stdout.write(_usage);
    return;
  }
  final after = int.tryParse(_opt(args, 'after') ?? '') ?? 150;
  final frames = int.tryParse(_opt(args, 'frames') ?? '') ?? 8;
  final lua = _opt(args, 'lua');
  final out = _opt(args, 'out');
  final bench = int.tryParse(_opt(args, 'bench') ?? '') ?? 0;
  EnlightenUpdate.threads = int.tryParse(_opt(args, 'threads') ?? '') ?? 2;
  late final GameSession g;
  g = GameSession(pos.first, time: () => fixedTimeSeed + g.clock.floor());
  g.bootDebugEntry(g.bootEpisodeSet, script, null);
  const dt = 1 / 30;
  final e = enlightenOf(g);
  GameScene? sc;
  for (var i = 0; i < 3000 && sc == null; i++) {
    g.tick(dt);
    sc = g.scenes.scenes
        .where((s) => s.name.toLowerCase() == scene.toLowerCase() && s.active)
        .firstOrNull;
  }
  if (sc == null) {
    stdout.writeln('$scene never became active');
    return;
  }
  for (var i = 0; i < after; i++) {
    g.tick(dt);
  }
  if (lua != null) stdout.writeln('lua: ${g.lua.sm.doString(lua)}');
  if (out != null) Directory(out).createSync(recursive: true);
  for (var f = 1; f <= frames; f++) {
    g.tick(dt);
    final s = e.solverOf(sc)!;
    s.wait();
    final w = s.lightWords();
    final fl = Float32List.view(w.buffer);
    for (var l = 0; l < s.lightCount; l++) {
      final o = 17 * l;
      stdout.writeln(
        'f$f light $l kind ${w[o]} shadowed ${w[o + 1]} '
        'pos ${fl.sublist(o + 2, o + 5)} colour ${fl.sublist(o + 5, o + 9)} '
        'radius ${fl[o + 10]} falloff ${fl[o + 11]} '
        'spot ${fl.sublist(o + 12, o + 17)}',
      );
    }
    if (out != null) {
      for (var i = 0; i < s.systems.length; i++) {
        File('$out/out_f${f}_$i.bin').writeAsBytesSync(s.output(i));
      }
    }
  }
  if (bench > 0) _bench(g, e, sc, bench);
  e.dispose();
}

void _bench(GameSession g, EnlightenUpdate e, GameScene sc, int n) {
  final step = <double>[], solve = <double>[], tick = <double>[];
  final sw = Stopwatch();
  g.onRender = () {
    sw
      ..reset()
      ..start();
    e.update();
    step.add(sw.elapsedMicroseconds / 1000);
  };
  final s = e.solverOf(sc)!;
  final t = Stopwatch();
  for (var i = 0; i < n; i++) {
    t
      ..reset()
      ..start();
    g.tick(1 / 30);
    tick.add(t.elapsedMicroseconds / 1000);
    if (i > 0) solve.add(s.lastFrameMicros / 1000);
  }
  String stats(List<double> v) {
    final x = [...v]..sort();
    return 'median ${x[x.length ~/ 2].toStringAsFixed(2)} ms, '
        'p99 ${x[x.length * 99 ~/ 100].toStringAsFixed(2)} ms, '
        'max ${x.last.toStringAsFixed(2)} ms';
  }

  stdout
    ..writeln('$n frames, ${EnlightenUpdate.threads} workers')
    ..writeln('  solve (driver thread): ${stats(solve)}')
    ..writeln('  Enlighten step (session thread): ${stats(step)}')
    ..writeln('  whole tick: ${stats(tick)}');
}
