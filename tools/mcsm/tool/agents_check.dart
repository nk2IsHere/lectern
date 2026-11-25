// Compares each episode's cooked agents (cook_agents.dart) with the
// manifest's: agent by agent, field by field.
//
//   dart run tool/agents_check.dart <episode>…
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/cook/cook_agents.dart';

void main(List<String> args) {
  var bad = 0;
  for (final ep in args) {
    final want =
        (jsonDecode(File('$ep/manifest.json').readAsStringSync())
                as Map)['agents']
            as List;
    final got = cookAgents(ep);
    final name = ep.substring(ep.lastIndexOf('/') + 1);
    final diffs = <String>[];
    if (want.length != got.length) {
      diffs.add('count ${got.length} vs ${want.length}');
    }
    final byField = <String, int>{};
    for (var i = 0; i < want.length && i < got.length; i++) {
      final w = want[i] as Map, g = got[i];
      for (final k in {...w.keys, ...g.keys}) {
        // Telltale's names ignore case: a name the boot spells otherwise is
        // the same file.
        final named = const {
          'props', 'parents', 'meshProp', 'meshes', 'skeleton', 'outputs', //
        }.contains(k);
        // An agent's alternate meshes are a set (Lua swaps among them).
        Object? sorted(Object? v) => v is Map && v['altMeshes'] is List
            ? {
                ...v,
                'altMeshes': [
                  for (final x in v['altMeshes'] as List) '$x'.toLowerCase(),
                ]..sort(),
              }
            : v;
        String text(Object? v) =>
            named ? jsonEncode(sorted(v)).toLowerCase() : jsonEncode(v);
        if (text(w[k]) == text(g[k])) continue;
        byField.update('$k', (n) => n + 1, ifAbsent: () => 1);
        if (diffs.length < 6) {
          diffs.add(
            '#$i ${w['name']}@${w['scene']} $k: '
            '${jsonEncode(g[k]).padRight(1).substring(0, jsonEncode(g[k]).length.clamp(0, 160))} '
            'vs ${jsonEncode(w[k]).substring(0, jsonEncode(w[k]).length.clamp(0, 160))}',
          );
        }
      }
    }
    // Every cooked output names a file of the folder as it is spelled.
    final onDisk = <String>{};
    for (final d in const ['meshes', 'rigs']) {
      for (final f in sliceListing(ep, d).whereType<File>()) {
        onDisk.add('$d/${f.uri.pathSegments.last}');
      }
    }
    for (final g in got) {
      final o = g['outputs'] as Map;
      for (final p in [
        if (o['rig'] case final String r) r,
        ...?(o['meshes'] as List?)?.cast<String>(),
      ]) {
        if (!onDisk.contains(p) && diffs.length < 12) {
          diffs.add('${g['name']}: no file $p');
        }
      }
    }
    if (diffs.isNotEmpty) bad++;
    stdout.writeln(
      '$name: ${got.length} agents, ${diffs.isEmpty ? 'same' : 'differ $byField'}',
    );
    for (final d in diffs) {
      stdout.writeln('   $d');
    }
  }
  exitCode = bad == 0 ? 0 : 1;
}
