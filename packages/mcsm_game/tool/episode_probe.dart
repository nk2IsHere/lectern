// The whole-episode probe (episode M0+): a new game on the episode slice
// with the episode route and the autopilot, until the episode ends or the
// game stalls; reports scene opens, stalls (no line, choice, chore or scene
// event for a while), unbound / unimplemented calls and engine problems.
//
// dart run tool/episode_probe.dart <slice> <route.json> <outDir> [maxSeconds]
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final slice = args[0], out = args[2];
  final limit = args.length > 3 ? double.parse(args[3]) : 7200.0;
  final log = <String>[];
  final s = GameSession(slice, log: log.add, time: () => 0)
    ..bootEpisode('Minecraft101')
    ..focused = true;
  final script = InputScriptRunner(
    s,
    InputScript.parse(File(args[1]).readAsStringSync()),
  );
  final pilot = Autopilot(s);
  final marks = <String>[];
  var progress = 0.0;
  var seen = 0;
  var stalled = false;
  final sw = Stopwatch()..start();
  while (s.runtime.time < limit && s.sliceEnded == null) {
    script.beforeTick();
    pilot.beforeTick();
    s.tick(1 / 30);
    final t = s.runtime.time;
    final lines = s.runtime.log.lines;
    for (var i = seen; i < lines.length; i++) {
      final l = lines[i];
      final type = l['type'];
      if (type == 'scene_open' && '${l['scene']}'.startsWith('adv_')) {
        marks.add('${t.toStringAsFixed(1)} OPEN ${l['scene']} '
            '(wall ${sw.elapsed.inSeconds} s)');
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
      marks.add('${t.toStringAsFixed(1)} STALL since ${progress.toStringAsFixed(1)}: '
          'playmode|dialog|script = ${r.isEmpty ? '?' : r.first}');
    }
    if (stalled && t - progress > 300) break;
  }
  marks.add('end t=${s.runtime.time.toStringAsFixed(1)} '
      'sliceEnded=${s.sliceEnded} wall=${sw.elapsed.inSeconds} s');
  final unbound = [
    for (final e in s.lua.api.coverage().entries)
      if (!e.value.$2 && e.value.$1 > 0) '${e.key} ${e.value.$1}',
  ]..sort();
  Directory(out).createSync(recursive: true);
  File('$out/marks.txt').writeAsStringSync(marks.join('\n'));
  File('$out/unbound.txt').writeAsStringSync(unbound.join('\n'));
  File('$out/problems.txt')
      .writeAsStringSync(s.runtime.engine.problems.join('\n'));
  File('$out/log.txt').writeAsStringSync(log.toSet().join('\n'));
  File('$out/events.txt').writeAsStringSync([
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
  ].join('\n'));
  print(marks.join('\n'));
  print('unbound: ${unbound.length}');
  exit(0);
}
