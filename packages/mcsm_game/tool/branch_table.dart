// Writes an episode slice's branch table: its choices, the logic keys they
// set, the conditionals that read those keys and the variants each case
// plays, and which recorded runs cover which key combination
// (docs/formats/port/branches.md; usage: --help).

import 'dart:convert';
import 'dart:io';

import 'package:telltale/telltale.dart' show crc64OfName, hex64;

const _usage = '''
Branch table: an episode slice's choices, the logic keys they set, the
conditionals that read those keys and the cutscene variants each case plays,
with the runs (port and exe event logs) that cover each key combination.

dart run tool/branch_table.dart <slice> [--out=<file>] [--runs=<runs.json>]

--out: the table (default <slice>/../../branches/<slice name>.json).
--runs: a JSON list of runs: {"name", "keys": {<key>: <value>}, "port":
    <events.jsonl>, "exe": <events.jsonl>?}; each run is listed under the
    combination of its keys, with the variants its port log played and,
    with an exe log, whether both played the same variants and lines.
''';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

/// Key names by their symbol: every quoted string of the slice's Lua views
/// and every named key of its props (the flows store keys by symbol).
Map<String, String> _names(String slice) {
  final out = <String, String>{};
  void add(String n) => out[hex64(crc64OfName(n))] = n;
  final quoted = RegExp(r'"([^"\n]{3,80})"');
  final logicCall = RegExp(r'Logic(?:Get|Set)\(\s*"([^"]+)"');
  final views = Directory('$slice/scripts/view');
  if (views.existsSync()) {
    for (final f in views.listSync().whereType<File>()) {
      final t = f.readAsStringSync().replaceAll(r'\"', '"');
      for (final m in quoted.allMatches(t)) {
        add(m.group(1)!);
      }
      // A key inside a quoted command (a debug button's `LogicSet( "..." )`).
      for (final m in logicCall.allMatches(t)) {
        add(m.group(1)!);
      }
    }
  }
  final named = RegExp(r'"name": "([^"]+)"');
  final props = Directory('$slice/json/prop');
  if (props.existsSync()) {
    for (final f in props.listSync().whereType<File>()) {
      for (final m in named.allMatches(f.readAsStringSync())) {
        add(m.group(1)!);
      }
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

/// A run's line ids (with text) and named chore starts with their times,
/// from a port (`id`, `t`) or exe (`langres`, `frame` at 1/30 s) event
/// log; [unnamed] counts the exe's chore starts it could not name (a
/// master cut's).
({
  List<int> lines,
  List<double> lineAt,
  List<(double, String)> chores,
  int unnamed,
})
_events(String path) {
  final lines = <int>[], lineAt = <double>[];
  final chores = <(double, String)>[];
  var unnamed = 0;
  for (final l in File(path).readAsLinesSync()) {
    if (l.isEmpty) continue;
    final e = jsonDecode(l) as Map;
    final t = (e['t'] is num && e['frame'] == null)
        ? (e['t'] as num).toDouble()
        : ((e['frame'] as num?) ?? 0) / 30;
    if (e['type'] == 'line_start' &&
        ((e['text'] as String?)?.trim().isNotEmpty ?? false)) {
      final id = e['langres'] ?? e['id'];
      final n = id is int ? id : int.tryParse('$id');
      if (n != null) {
        lines.add(n);
        lineAt.add(t);
      }
    } else if (e['type'] == 'chore_start') {
      if (e['file'] is String) {
        chores.add((t, (e['file'] as String).toLowerCase()));
      } else {
        unnamed++;
      }
    }
  }
  return (lines: lines, lineAt: lineAt, chores: chores, unnamed: unnamed);
}

/// The variants a run played up to [until] (null: all).
List<String> _played(
  List<(double, String)> chores,
  Set<String> variants,
  double? until,
) => {
  for (final (t, f) in chores)
    if (variants.contains(f) && (until == null || t <= until)) f,
}.toList()..sort();

List<Map<String, Object?>> _coverage(
  List<Map<String, Object?>> runs,
  Set<String> variants,
) {
  final byCombination = <String, Map<String, Object?>>{};
  for (final r in runs) {
    final keys = (r['keys'] as Map? ?? const {}).cast<String, Object?>();
    final sorted = Map.fromEntries(
      keys.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
    final entry = byCombination.putIfAbsent(
      jsonEncode(sorted),
      () => {'keys': sorted, 'runs': <Map<String, Object?>>[]},
    );
    final port = _events(r['port'] as String);
    final out = <String, Object?>{
      'name': r['name'],
      'port': r['port'],
      'variants': _played(port.chores, variants, null),
    };
    if (r['exe'] case final String exe) {
      final x = _events(exe);
      final n = x.lines.length < port.lines.length
          ? x.lines.length
          : port.lines.length;
      var same = 0;
      while (same < n && x.lines[same] == port.lines[same]) {
        same++;
      }
      // Both runs as far as their last shared line: a run that went on
      // longer played variants the other never reached.
      final pv = _played(
        port.chores,
        variants,
        n == 0 ? 0 : port.lineAt[n - 1],
      );
      final xv = _played(x.chores, variants, n == 0 ? 0 : x.lineAt[n - 1]);
      final variantsSame = pv.length == xv.length && pv.toSet().containsAll(xv);
      out
        ..['exe'] = exe
        ..['comparedVariants'] = pv
        ..['exeVariants'] = xv
        ..['linesInOrder'] = same
        ..['linesCompared'] = n
        // A master cut's start is unnamed in the exe's log: a variant only
        // the port names may be one of them (null: not settled).
        ..['matched'] = same != n
            ? false
            : variantsSame
            ? true
            : (x.unnamed > 0 ? null : false);
      if (x.unnamed > 0) out['exeUnnamedStarts'] = x.unnamed;
    }
    (entry['runs'] as List).add(out);
  }
  return byCombination.values.toList();
}

void main(List<String> args) {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  if (args.contains('--help') || pos.isEmpty) {
    stdout.write(_usage);
    exit(pos.isEmpty && !args.contains('--help') ? 2 : 0);
  }
  final slice = Directory(pos.first).absolute.path;
  final names = _names(slice);
  final choices = <Map<String, Object?>>[];
  final conditionals = <Map<String, Object?>>[];
  final logic = <Map<String, Object?>>[];
  final flows = Directory('$slice/flows').listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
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
  // Chore names compare lower-cased: logs and flows spell some differently
  // (`wonderLand` and `wonderland`), as the game's resource lookup ignores
  // case.
  final variants = <String>{
    for (final c in branching)
      for (final k in (c['cases'] as List).cast<Map>())
        for (final f in (k['chores'] as List).cast<String>()) f.toLowerCase(),
  };
  final runsPath = _opt(args, 'runs');
  final runs = runsPath == null
      ? const <Map<String, Object?>>[]
      : (jsonDecode(File(runsPath).readAsStringSync()) as List)
            .cast<Map>()
            .map((m) => m.cast<String, Object?>())
            .toList();
  final table = {
    'format': 1,
    'slice': slice,
    'keys': {
      for (final MapEntry(:key, :value) in keys.entries)
        key: {
          'readBy': (value['readBy'] as Set).toList()..sort(),
          'setBy': (value['setBy'] as Set).toList()..sort(),
        },
    },
    'choices': choices,
    'conditionals': branching,
    'coverage': _coverage(runs, variants),
  };
  final name = slice.split('/').where((s) => s.isNotEmpty).last;
  final out = File(
    _opt(args, 'out') ??
        '${Directory(slice).parent.parent.path}/branches/$name.json',
  );
  out
    ..createSync(recursive: true)
    ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(table));
  stdout.writeln(
    'branch table: ${choices.length} choices, ${branching.length} '
    'conditionals on ${keys.length} keys, ${runs.length} runs -> ${out.path}',
  );
}
