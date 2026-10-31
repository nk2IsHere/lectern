// Boots a slice headless (engine init, then the slice entry) and reports the
// engine functions the Lua called (bound or stubbed), the dev log, live
// threads, dialogs and the event log:
// `dart run tool/census.dart <slice> [frames] [--trace=Name,…] [--script=X.lua]
// [--dt=1/60] [--out=<dir>]`. Traced engine functions log their arguments and
// the caller's traceback. With --out it writes the run report there:
// events.jsonl, coverage.txt, devlog.txt and logic.txt (the logic_* property
// sets' local keys when the first player choice registers).
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';

void main(List<String> argv) {
  final args = [
    for (final a in argv)
      if (!a.startsWith('--')) a,
  ];
  String? opt(String name) => [
    for (final a in argv)
      if (a.startsWith('--$name=')) a.substring(name.length + 3),
  ].firstOrNull;
  final traced = (opt('trace') ?? '').split(',').where((n) => n.isNotEmpty);
  final log = <String>[];
  final dtText = opt('dt');
  final dt = dtText == null
      ? 1 / 30
      : dtText.contains('/')
      ? double.parse(dtText.split('/')[0]) / double.parse(dtText.split('/')[1])
      : double.parse(dtText);
  late GameSession s;
  s = GameSession(
    args[0],
    log: log.add,
    timeSeed: fixedTimeSeed,
    dt: dt,
    onNewLua: (ctx) {
      for (final name in traced) {
        final f = ctx.vm.globals.get(name);
        if (f is! LuaFunction) continue;
        ctx.vm.globals.set(
          name,
          LuaNative((L) {
            final n = L.getTop();
            final a = [for (var i = 1; i <= n; i++) L.arg(i)];
            log.add(
              'TRACE f${s.frame} ${s.phase} $name(${a.join(', ')})\n'
              '${traceback(L, null, 1)}',
            );
            final r = ctx.vm.call(f, a);
            for (final v in r) {
              L.push(v);
            }
            return r.length;
          }, name),
        );
      }
    },
  );
  final frames = args.length > 1 ? int.parse(args[1]) : 300;
  final out = opt('out');
  String? logic;
  s.runtime.log.listen((e) {
    if (e['type'] == 'choices' && logic == null) logic = _logic(s, args[0]);
  });
  s.boot(script: opt('script') ?? 'ForestTreehouse.lua');
  for (var i = 0; i < frames; i++) {
    s.tick();
  }
  final report = StringBuffer();
  void print(Object? line) {
    report.writeln(line);
    stdout.writeln(line);
  }

  final cov = s.apiCalls.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  print(
    'called ${cov.length} (bound ${cov.where((e) => s.apiBound.contains(e.key)).length})',
  );
  for (final e in cov) {
    print(
      '${s.apiBound.contains(e.key) ? 'B' : '-'} ${e.value.toString().padLeft(6)} ${e.key}',
    );
  }
  print('--- log (${log.length}; distinct lines, first-seen order)');
  final counts = <String, int>{};
  for (final l in log) {
    if (!l.endsWith('not implemented')) counts[l] = (counts[l] ?? 0) + 1;
  }
  counts.forEach((l, n) => print('${n.toString().padLeft(5)} $l'));
  print('--- threads (${s.lua.sm.threads.length})');
  for (final t in s.lua.sm.threads) {
    print('flags 0x${t.flags.toRadixString(16)}');
    print(traceback(t.co, null, 0));
  }
  print('active: ${s.scenes.active.map((x) => x.name).join(', ')}');
  print('dialogs: ${s.dlg.instanceIds.toList()}');
  for (final id in s.dlg.instanceIds) {
    print(
      '  $id at ${s.dlg.currentNode(id)?.id.toRadixString(16)} '
      '(${s.dlg.currentNode(id)?.kind.json}) in ${s.dlg.currentDialog(id)?.dlog}',
    );
  }
  print('--- event log');
  for (final l in s.runtime.log.lines) {
    if (const {'warning', 'sound'}.contains(l['type'])) continue;
    print(l);
  }
  if (out != null) {
    Directory(out).createSync(recursive: true);
    File('$out/events.jsonl').writeAsStringSync(s.runtime.log.toJsonLines());
    File('$out/coverage.txt').writeAsStringSync(report.toString());
    File('$out/devlog.txt').writeAsStringSync('${log.join('\n')}\n');
    File('$out/logic.txt').writeAsStringSync(logic ?? '(no player choice)\n');
  }
}

/// The logic_* property sets' local keys, by name where the slice knows it.
String _logic(GameSession s, String slice) {
  final f = File('$slice/symbols.json');
  final names = f.existsSync()
      ? (jsonDecode(f.readAsStringSync()) as Map).cast<String, String>()
      : const <String, String>{};
  final b = StringBuffer('at t ${s.runtime.time.toStringAsFixed(3)}\n');
  final sets =
      s.runtime.props.sets
          .where((p) => p.name.toLowerCase().startsWith('logic_'))
          .toList()
        ..sort((a, c) => a.name.compareTo(c.name));
  for (final p in sets) {
    b.writeln(p.name);
    final rows = [
      for (final k in p.keys(parents: false))
        '  ${names[hex64(k)] ?? hex64(k)} = ${jsonEncode(p.get(k)?.value)}',
    ]..sort();
    rows.forEach(b.writeln);
  }
  return b.toString();
}
