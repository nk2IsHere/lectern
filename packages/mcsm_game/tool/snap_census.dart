// Snapshot census (JIT only, dart:mirrors): replays a route to --until, then
// walks every object reachable from the GameSession and prints, per class,
// how many instances and which fields hold what. A development aid for the
// state snapshots (spec 2026-10-29-state-snapshots).
//
//   dart run tool/snap_census.dart <route.jsonl> --slice=<dir> --until=<t>
import 'dart:io';
import 'dart:mirrors';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void main(List<String> args) {
  final routePath = args.firstWhere((a) => !a.startsWith('--'));
  final until = double.parse(_opt(args, 'until') ?? '30');
  final slice = _opt(args, 'slice')!;
  final replay = InputReplay.file(routePath);
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: UserStore(replay.start!['store']! as String, writable: false),
    dt: 1 / 60,
    log: (_) {},
  );
  replay.bootWindow(g);
  final start = replay.start!;
  final set = g.slice.episodeSet ?? 'Minecraft101';
  if (start['kind'] == 'episode') {
    g.bootEpisode(set, choices: start['choices'] as String? ?? 'random');
  } else {
    g.boot();
  }
  final sw = Stopwatch()..start();
  while (g.runtime.time < until) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
  }
  stderr.writeln('replayed to ${g.runtime.time} in ${sw.elapsed}');
  final seen = Set<Object>.identity();
  final counts = <String, int>{};
  final fields = <String, Map<String, Set<String>>>{};
  final queue = <Object>[g];
  final libFilter = (_opt(args, 'libs') ?? '').split(',');
  var typed = 0;
  String typeName(Object o) => o.runtimeType.toString();
  while (queue.isNotEmpty) {
    final o = queue.removeLast();
    if (o is num || o is bool || o is String || o is Type || o is Symbol) {
      continue;
    }
    if (!seen.add(o)) continue;
    final tn = typeName(o);
    counts[tn] = (counts[tn] ?? 0) + 1;
    if (o is TypedData) {
      typed += o.lengthInBytes;
      continue;
    }
    if (o is Iterable && o is! Map) {
      if (o is List || o is Set) {
        for (final e in o) {
          if (e != null) queue.add(e);
        }
      }
      continue;
    }
    if (o is Map) {
      o.forEach((k, v) {
        if (k != null) queue.add(k);
        if (v != null) queue.add(v);
      });
      continue;
    }
    if (o is Function) continue;
    final im = reflect(o);
    ClassMirror? cm = im.type;
    final f = fields.putIfAbsent(tn, () => {});
    while (cm != null && cm.reflectedType != Object) {
      for (final d in cm.declarations.values) {
        if (d is! VariableMirror || d.isStatic) continue;
        final name = MirrorSystem.getName(d.simpleName);
        Object? v;
        try {
          v = im.getField(d.simpleName).reflectee;
        } catch (e) {
          f.putIfAbsent(name, () => {}).add('<late>');
          continue;
        }
        final s = f.putIfAbsent(
          '${d.isFinal ? 'final ' : ''}${MirrorSystem.getName(cm.simpleName)}.$name',
          () => {},
        );
        if (s.length < 6) s.add(v == null ? 'null' : typeName(v));
        if (v != null) queue.add(v);
      }
      cm = cm.superclass;
    }
  }
  final out = StringBuffer();
  final sorted = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  out.writeln('typed bytes $typed; objects ${seen.length}');
  for (final e in sorted) {
    if (libFilter.isNotEmpty &&
        libFilter.first.isNotEmpty &&
        !libFilter.any(e.key.contains)) {
      continue;
    }
    out.writeln('${e.value.toString().padLeft(8)} ${e.key}');
    for (final fe in (fields[e.key] ?? const {}).entries) {
      out.writeln('           ${fe.key}: ${fe.value.join(' | ')}');
    }
  }
  File(_opt(args, 'out') ?? 'census.txt').writeAsStringSync(out.toString());
}
