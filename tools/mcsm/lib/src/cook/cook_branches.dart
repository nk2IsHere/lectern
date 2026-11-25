// An episode's branch table, cooked from its own files: its choices, the
// logic keys they set and the conditionals that read those keys, with the
// cutscene variants each case plays (docs/formats/port/branches.md). The
// runs that cover each key combination are evidence, not the game's: the
// branch table tool in mcsm_game adds them beside a run.

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart' show crc64OfName, hex64;

/// The branch table of the episode [slice] (format 1, without coverage).
Map<String, Object?> branchTable(String slice) {
  final names = _names(slice);
  final choices = <Map<String, Object?>>[];
  final conditionals = <Map<String, Object?>>[];
  final logic = <Map<String, Object?>>[];
  // By file name: an episode's flows come from its folder and its season's.
  final flows = sliceListing(slice, 'flows').whereType<File>().toList()
    ..sort(
      (a, b) => a.uri.pathSegments.last.compareTo(b.uri.pathSegments.last),
    );
  for (final f in flows) {
    if (!f.path.endsWith('.flow.json')) continue;
    final name = f.uri.pathSegments.last.replaceAll('.flow.json', '');
    final flow = _Flow(
      name,
      (jsonDecode(f.readAsStringSync()) as Map).cast(),
      names,
    );
    choices.addAll(flow.choices());
    logic.addAll(flow.logicSets());
    conditionals.addAll(flow.conditionals());
  }
  // Only conditionals that read a logic key branch the story; the others
  // test execution counts, inventories or puzzles' own state.
  final branching = [
    for (final c in conditionals)
      if ((c['cases'] as List).any(
        (k) => ((k as Map)['when'] as List).any(
          (w) => '${(w as Map)['store']}'.startsWith('logic_game'),
        ),
      ))
        c,
  ];
  final keys = <String, Map<String, Object?>>{};
  for (final c in branching) {
    for (final k in (c['cases'] as List).cast<Map>()) {
      for (final w in (k['when'] as List).cast<Map>()) {
        final e = keys.putIfAbsent(
          '${w['key']}',
          () => {'readBy': <String>{}, 'setBy': <String>{}},
        );
        (e['readBy'] as Set).add('${c['dialog']}#${c['node']}');
      }
    }
  }
  for (final ch in choices) {
    for (final o in (ch['options'] as List).cast<Map>()) {
      for (final s in (o['sets'] as List).cast<Map>()) {
        final e = keys[s['key']];
        if (e == null) continue;
        (e['setBy'] as Set).add('${ch['dialog']}#${ch['node']}/${o['index']}');
      }
    }
  }
  for (final l in logic) {
    for (final s in (l['sets'] as List).cast<Map>()) {
      (keys[s['key']]?['setBy'] as Set?)?.add('${l['at']}');
    }
  }
  return {
    'format': 1,
    'keys': {
      for (final MapEntry(:key, :value) in keys.entries)
        key: {
          'readBy': (value['readBy'] as Set).toList()..sort(),
          'setBy': (value['setBy'] as Set).toList()..sort(),
        },
    },
    'choices': choices,
    'conditionals': branching,
  };
}

/// Key names by their symbol: every quoted string of the slice's Lua views
/// and every named key of its props (the flows store keys by symbol).
Map<String, String> _names(String slice) {
  final out = <String, String>{};
  void add(String n) => out[hex64(crc64OfName(n))] = n;
  final quoted = RegExp(r'"([^"\n]{3,80})"');
  final logicCall = RegExp(r'Logic(?:Get|Set)\(\s*"([^"]+)"');
  for (final f in sliceListing(slice, 'scripts/view').whereType<File>()) {
    final t = f.readAsStringSync().replaceAll(r'\"', '"');
    for (final m in quoted.allMatches(t)) {
      add(m.group(1)!);
    }
    // A key inside a quoted command (a debug button's `LogicSet( "..." )`).
    for (final m in logicCall.allMatches(t)) {
      add(m.group(1)!);
    }
  }
  final named = RegExp(r'"name": "([^"]+)"');
  for (final f in sliceListing(slice, 'json/prop').whereType<File>()) {
    for (final m in named.allMatches(f.readAsStringSync())) {
      add(m.group(1)!);
    }
  }
  return out;
}

/// A flow's logic items: (store agent, key, value, negate, comparison).
List<Map<String, Object?>> _items(Object? group, Map<String, String> names) {
  final out = <Map<String, Object?>>[];
  if (group is! Map) return out;
  for (final it in (group['items'] as List? ?? const [])) {
    final i = it as Map;
    final props = ((i['props'] as Map?)?['props'] as List?) ?? const [];
    for (var k = 0; k < props.length; k++) {
      final p = props[k] as Map, key = p['key'] as Map;
      final sym = key[r'$sym'] as String?;
      final neg = (i['negate'] as List?)?.elementAtOrNull(k) as List?;
      final cmp = (i['comparison'] as List?)?.elementAtOrNull(k) as List?;
      out.add({
        'store': i['agent'],
        'key': key['name'] ?? names[sym] ?? sym,
        'value': p['value'],
        if (neg != null && neg[1] == true) 'negate': true,
        'comparison': cmp?[1] ?? 0,
      });
    }
  }
  return out;
}

class _Flow {
  _Flow(this.name, Map<String, Object?> json, this.names) {
    for (final n in json['nodes'] as List) {
      final m = (n as Map).cast<String, Object?>();
      nodes[m['id'] as String] = m;
    }
  }
  final String name;
  final Map<String, String> names;
  final nodes = <String, Map<String, Object?>>{};

  String? _next(Map<String, Object?> n) =>
      (n['next'] as Map?)?['to'] as String?;

  /// The chores and keys set along a chain from [id], up to the next
  /// choice or conditional (which ends it, named).
  ({List<String> chores, List<Map<String, Object?>> sets, String? ends}) chain(
    String? id,
  ) {
    final chores = <String>[], sets = <Map<String, Object?>>[];
    String? ends;
    final seen = <String>{};
    while (id != null && seen.add(id)) {
      final n = nodes[id];
      if (n == null) break;
      final kind = n['kind'];
      if (kind == 'choices' || kind == 'conditional') {
        ends = '$kind:$id';
        break;
      }
      if (kind == 'exchange') {
        final f = (n['chore'] as Map?)?['file'] as String?;
        if (f != null) chores.add(f);
      }
      if (kind == 'logic') {
        sets.addAll(_items((n['rule'] as Map?)?['actions'], names));
      }
      id = _next(n);
    }
    return (chores: chores, sets: sets, ends: ends);
  }

  List<Map<String, Object?>> choices() => [
    for (final n in nodes.values)
      if (n['kind'] == 'choices')
        {
          'dialog': name,
          'node': n['id'],
          'options': [
            for (final (i, c) in (n['choices'] as List).indexed)
              _option(i, (c as Map).cast()),
          ],
        },
  ];

  Map<String, Object?> _option(int index, Map<String, Object?> c) {
    int? line;
    final props = ((c['props'] as Map?)?['user'] as Map?)?['props'] as List?;
    for (final p in props ?? const []) {
      final v = (p as Map)['value'];
      if (v is Map && v['mID'] is int) line = v['mID'] as int;
    }
    final rule = (c['visibility'] as Map?)?['rule'] as Map?;
    final ch = chain((c['link'] as Map?)?['to'] as String?);
    return {
      'index': index,
      'lineId': line,
      if (rule != null) 'requires': _items(rule['conditions'], names),
      'sets': ch.sets,
      'chores': ch.chores,
      if (ch.ends != null) 'then': ch.ends,
    };
  }

  /// Every logic node's sets, wherever it sits (a choice's chain, a
  /// conditional's case, a node start).
  List<Map<String, Object?>> logicSets() => [
    for (final n in nodes.values)
      if (n['kind'] == 'logic')
        {
          'at': '$name#${n['id']}',
          'sets': _items((n['rule'] as Map?)?['actions'], names),
        },
  ];

  List<Map<String, Object?>> conditionals() => [
    for (final n in nodes.values)
      if (n['kind'] == 'conditional')
        {
          'dialog': name,
          'node': n['id'],
          'cases': [
            for (final c in (n['cases'] as List).cast<Map>()) _case(c.cast()),
          ],
        },
  ];

  Map<String, Object?> _case(Map<String, Object?> c) {
    final rule = (c['visibility'] as Map?)?['rule'] as Map?;
    final ch = chain((c['link'] as Map?)?['to'] as String?);
    final name = c['name'] as Map?;
    return {
      'name': name?['name'] ?? names[name?[r'$sym']] ?? name?[r'$sym'],
      'when': rule == null ? const [] : _items(rule['conditions'], names),
      'chores': ch.chores,
      if (ch.ends != null) 'then': ch.ends,
    };
  }
}
