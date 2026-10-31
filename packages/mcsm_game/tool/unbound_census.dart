// Engine functions the episode's Lua calls that we don't bind: every
// registered name (engine_api) unbound in a session, with its call sites in
// the slice's script views (scripts/view/*.lua) and dialog flows
// (flows/*.flow.json: Script nodes, visibility scripts).
//
// dart run tool/unbound_census.dart <slice>
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final s = GameSession(args[0], log: (_) {}, timeSeed: fixedTimeSeed)
    ..initEngine();
  final unbound = {
    for (final e in s.lua.api.coverage().entries)
      if (!e.value.$2) e.key,
  };
  final call = RegExp(r'\b([A-Za-z_][A-Za-z0-9_]*)\s*\(');
  final sites = <String, Map<String, int>>{};
  // The Lua views, and the dialogs' script and visibility texts (a
  // dialog's Script node calls engine functions too).
  for (final f in [
    ...Directory('${args[0]}/scripts/view').listSync(),
    if (Directory('${args[0]}/flows').existsSync())
      ...Directory('${args[0]}/flows').listSync(),
  ]) {
    if (!f.path.endsWith('.lua') && !f.path.endsWith('.flow.json')) {
      continue;
    }
    final name = f.uri.pathSegments.last;
    for (final m in call.allMatches(File(f.path).readAsStringSync())) {
      final fn = m[1]!;
      if (!unbound.contains(fn)) continue;
      final per = sites[fn] ??= {};
      per[name] = (per[name] ?? 0) + 1;
    }
  }
  final names = sites.keys.toList()..sort();
  for (final n in names) {
    final per = sites[n]!;
    final total = per.values.fold(0, (a, b) => a + b);
    print('$n\t$total\t${(per.keys.toList()..sort()).join(',')}');
  }
  print('unbound referenced: ${names.length} of ${unbound.length} unbound');
  exit(0);
}
