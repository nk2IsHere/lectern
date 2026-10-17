// The episode probe (episode M0+): a new game on the episode slice — or a
// scene entered as the shipped debug menu enters it — with a route and the
// autopilot, until the episode ends or the game stalls; reports scene opens,
// stalls (no line, choice, chore or scene event for a while), unbound /
// unimplemented calls and engine problems.
//
// dart run tool/episode_probe.dart <slice> <route.json> <outDir> [maxSeconds]
//     [--scene=<Script> [--logic=<key>=<value>,...]] [--lines]
//     [--watch=<Lua returning a value> [--watch-from=s] [--watch-every=s]]
//     [--choices=random|A|B|save]
//
// --scene: Episode.lua's debug-menu entry (DebugMenu_OnPressButton: the
// button's LogicSet command, OnDebugMenuLoadScript's `Script - Previous` =
// "DebugMenu", then LoadScript(<Script>.lua)); --logic values are the
// button's LogicSet pairs (numbers, true/false, else strings), e.g.
// --scene=TownFair --logic=Act=2.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final positional = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  String? opt(String k) => [
    for (final a in args)
      if (a.startsWith('--$k=')) a.substring(k.length + 3),
  ].firstOrNull;
  final slice = positional[0], out = positional[2];
  final limit = positional.length > 3 ? double.parse(positional[3]) : 7200.0;
  final log = <String>[];
  final s = GameSession(slice, log: log.add, time: () => 0);
  final scene = opt('scene');
  final set = s.slice.episodeSet ?? 'Minecraft101';
  if (scene == null) {
    // --choices: the earlier episodes' choices a later episode reads
    // (GameSession.bootEpisode).
    s.bootEpisode(set, choices: opt('choices') ?? 'random');
  } else {
    final logic = <String, Object>{
      for (final kv
          in (opt('logic') ?? '').split(',').where((x) => x.contains('=')))
        kv.substring(0, kv.indexOf('=')): switch (kv.substring(
          kv.indexOf('=') + 1,
        )) {
          'true' => true,
          'false' => false,
          final v => double.tryParse(v) ?? v,
        },
    };
    s.bootDebugScene(set, scene, logic: logic);
  }
  s.focused = true;
  final script = InputScriptRunner(
    s,
    InputScript.parse(File(positional[1]).readAsStringSync()),
  );
  final pilot = Autopilot(s);
  final marks = <String>[];
  var progress = 0.0;
  var seen = 0;
  var stalled = false;
  final sw = Stopwatch()..start();
  // --watch=<Lua chunk returning a value>: sampled every --watch-every
  // seconds (default 0.5) from --watch-from (default 0) into watch.txt.
  final watch = opt('watch');
  final watchFrom = double.parse(opt('watch-from') ?? '0');
  final watchEvery = double.parse(opt('watch-every') ?? '0.5');
  final watched = <String>[];
  var nextWatch = watchFrom;
  while (s.runtime.time < limit && s.sliceEnded == null) {
    script.beforeTick();
    pilot.beforeTick();
    s.tick(1 / 30);
    final t = s.runtime.time;
    if (watch != null && t >= nextWatch) {
      nextWatch = t + watchEvery;
      final r = s.lua.sm.doString(watch);
      watched.add('${t.toStringAsFixed(2)} ${r.isEmpty ? '' : r.first}');
    }
    final lines = s.runtime.log.lines;
    for (var i = seen; i < lines.length; i++) {
      final l = lines[i];
      final type = l['type'];
      if (type == 'scene_open' && '${l['scene']}'.startsWith('adv_')) {
        marks.add(
          '${t.toStringAsFixed(1)} OPEN ${l['scene']} '
          '(wall ${sw.elapsed.inSeconds} s)',
        );
      }
      if (type == 'line_start' ||
          type == 'choices' ||
          type == 'scene_open' ||
          (type == 'chore_start' && '${l['file']}'.contains('cs_'))) {
        progress = t;
        if (stalled) {
          marks.add('${t.toStringAsFixed(1)} resumed');
          stalled = false;
        }
      }
    }
    seen = lines.length;
    if (!stalled && t - progress > 60) {
      stalled = true;
      final r = s.lua.sm.doString(
        'return tostring(Game_IsPlayMode()) .. "|" .. '
        'tostring(Dialog_GetCurrentID()) .. "|" .. '
        'tostring(AgentGetProperty("logic_script", "Script - Current"))',
      );
      marks.add(
        '${t.toStringAsFixed(1)} STALL since ${progress.toStringAsFixed(1)}: '
        'playmode|dialog|script = ${r.isEmpty ? '?' : r.first}',
      );
    }
    if (stalled && t - progress > 300) break;
  }
  marks.add(
    'end t=${s.runtime.time.toStringAsFixed(1)} '
    'sliceEnded=${s.sliceEnded} wall=${sw.elapsed.inSeconds} s',
  );
  final unbound = [
    for (final e in s.lua.api.coverage().entries)
      if (!e.value.$2 && e.value.$1 > 0) '${e.key} ${e.value.$1}',
  ]..sort();
  Directory(out).createSync(recursive: true);
  File('$out/marks.txt').writeAsStringSync(marks.join('\n'));
  File('$out/unbound.txt').writeAsStringSync(unbound.join('\n'));
  File(
    '$out/problems.txt',
  ).writeAsStringSync(s.runtime.engine.problems.join('\n'));
  File('$out/log.txt').writeAsStringSync(log.toSet().join('\n'));
  File('$out/events.txt').writeAsStringSync(
    [
      for (final l in s.runtime.log.lines)
        if (const {
              'scene_open',
              'choices',
              'choice',
              'dialog_start',
              'dialog_end',
              'warning',
              'slice_end',
            }.contains(l['type']) ||
            (l['type'] == 'chore_start' && '${l['file']}'.contains('cs_')))
          '${(l['t'] as num).toStringAsFixed(2)} ${l['type']} '
              '${l['scene'] ?? l['file'] ?? l['what'] ?? l['node'] ?? ''}',
    ].join('\n'),
  );
  if (watch != null) {
    File('$out/watch.txt').writeAsStringSync(watched.join('\n'));
  }
  // The event stores the run wrote to (the save slot's log), as the user
  // store keeps them.
  for (final st in s.events.stores) {
    if (st.name.toLowerCase().startsWith('generatedlog')) continue;
    File('$out/estores/${st.name}.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(st.toJson()));
  }
  if (args.contains('--lines')) {
    // Every runtime log line as JSON (debugging a route).
    File('$out/lines.jsonl').writeAsStringSync(
      [for (final l in s.runtime.log.lines) jsonEncode(l)].join('\n'),
    );
  }
  print(marks.join('\n'));
  print('unbound: ${unbound.length}');
  exit(0);
}
