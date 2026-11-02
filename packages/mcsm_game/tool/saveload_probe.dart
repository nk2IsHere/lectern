// The save/load probe: a new Ep101 game with the episode route and the
// autopilot until the treehouse's chapter checkpoint is saved, then the
// death retry Death_OnButtonPress makes (SaveLoad_AutoLoad → LoadGame);
// reports the saves, the reload (script, loaded, checkpoint dialog) and the
// unbound calls on the way.
//
// dart run tool/saveload_probe.dart <slice> <route.json> [maxSeconds]
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final limit = args.length > 2 ? double.parse(args[2]) : 900.0;
  final log = <String>[];
  final s = GameSession(args[0], log: log.add, timeSeed: fixedTimeSeed)
    ..bootEpisode('Minecraft101')
    ..controls.focused = true;
  final script = InputScriptRunner(
    s,
    InputScript.parse(File(args[1]).readAsStringSync()),
  );
  final pilot = Autopilot(s);
  void step() {
    script.beforeTick();
    pilot.beforeTick();
    s.tick(1 / 30);
  }

  String q(String expr) {
    final r = s.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first.toString();
  }

  bool checkpointSaved() =>
      s.resources.saveGames.keys.any((k) => k.contains('checkpoint'));
  while (s.runtime.time < limit && !checkpointSaved()) {
    step();
  }
  print('t=${s.runtime.time.toStringAsFixed(1)} script=${s.currentScript}');
  print(
    'unbound so far: ${[for (final e in s.lua.api.coverage().entries)
      if (!e.value.$2 && e.value.$1 > 0) e.key]..sort()}',
  );
  for (final MapEntry(:key, :value) in s.resources.saveGames.entries) {
    print(
      'save $key: script ${value.script}, sets ${value.resourceSets}, '
      '${value.runtimeSets.length} runtime sets, '
      '${value.locations.length} locations '
      '${[for (final l in value.locations) l.name]}',
    );
  }
  print('bundles: ${s.resources.bundles.keys.toList()..sort()}');
  print('slot latest: ${q('SaveLoad_GetSlotValue("Latest Save")')}');
  print(
    'checkpoint: ${q('AgentGetProperty("logic_saveload", '
    '"SaveLoad - Checkpoint Dialog Node")')}',
  );
  // Play on a little, then die and retry.
  final until = s.runtime.time + 20;
  while (s.runtime.time < until) {
    step();
  }
  final before = {
    for (final e in s.lua.api.coverage().entries) e.key: e.value.$1,
  };
  final mark = s.runtime.log.lines.length;
  s.lua.sm.doString('SaveLoad_AutoLoad()');
  for (var i = 0; i < 300; i++) {
    step();
  }
  print(
    'after load: script=${s.currentScript} '
    'loaded=${s.lua.vm.globals.get('loaded')} '
    'Game_GetLoaded=${q('Game_GetLoaded()')} '
    'Script-Current=${q('AgentGetProperty("logic_script", "Script - Current")')}',
  );
  for (final l in s.runtime.log.lines.skip(mark)) {
    final type = l['type'];
    if (const {'scene_open', 'dialog_start', 'line_start'}.contains(type) ||
        (type == 'chore_start' && '${l['file']}'.contains('cs_'))) {
      print(
        '  ${(l['t'] as num).toStringAsFixed(2)} $type '
        '${l['scene'] ?? l['file'] ?? l['node'] ?? l['what'] ?? ''}',
      );
    }
  }
  final unbound = [
    for (final e in s.lua.api.coverage().entries)
      if (!e.value.$2 && e.value.$1 > (before[e.key] ?? 0)) e.key,
  ]..sort();
  print('unbound during the reload: $unbound');
  print(
    'save/load log: ${[for (final l in log.toSet())
      if (l.contains('LoadGame') || l.contains('Save') || l.contains('Bundle') || l.contains('Resource')) l]}',
  );
  exit(0);
}
