// Writes an episode's branch table with its coverage: the cooked table
// (mcsm cook --branches: choices, logic keys, the conditionals that read
// them and the variants each case plays) and which recorded runs cover
// which key combination (docs/formats/port/branches.md; usage: --help).

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

const _usage =
    '''
Branch table with coverage: an episode's cooked table (mcsm cook --branches)
with the runs (port and exe event logs) that cover each key combination.

dart run tool/branch_table.dart <slice> [--out=<file>] [--runs=<runs.json>]

--out: the table (default \$MCSM_DATA/evidence/branches/<episode>.json).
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
  final cooked = File(sliceFile(slice, 'cooked/branches.json'));
  if (!cooked.existsSync()) {
    stderr.writeln(
      'branch table: ${cooked.path} missing; cook it first '
      '(mcsm cook <episode> --branches)',
    );
    exit(1);
  }
  final table = (jsonDecode(cooked.readAsStringSync()) as Map)
      .cast<String, Object?>();
  final branching = (table['conditionals'] as List).cast<Map>();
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
  final name = slice.split('/').where((s) => s.isNotEmpty).last;
  final out = File(
    _opt(args, 'out') ?? mcsmPath('evidence/branches/$name.json'),
  );
  out
    ..createSync(recursive: true)
    ..writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({
        ...table,
        'slice': slice,
        'coverage': _coverage(runs, variants),
      }),
    );
  stdout.writeln(
    'branch table: ${(table['choices'] as List).length} choices, '
    '${branching.length} conditionals on ${(table['keys'] as Map).length} '
    'keys, ${runs.length} runs -> ${out.path}',
  );
}
