// Compares a session's event log with SP3f's D1 baseline up to the first
// pick: both aligned on cs_treeHouse_1's start, events matched per
// (type, key) in order, times compared to a frame. Ours may run scene setup
// (base layers, the blocker) a few frames before that start, where D1 did it
// at its t = 0: a baseline t = 0 event matches anything at or before it.
// `dart run tool/compare_d1.dart <ours.jsonl> <baseline.jsonl>`.
import 'dart:convert';
import 'dart:io';

const _types = {
  'chore_start',
  'chore_end',
  'line_start',
  'line_end',
  'camera',
  'visible',
  'attach',
  'choices',
  'choice',
};

String _key(Map<String, Object?> e) => switch (e['type']) {
  'chore_start' => '${e['file']} @${e['priority']}',
  'chore_end' => '${e['file']}',
  'line_start' || 'line_end' => '${e['id']}',
  'camera' => '${e['name']}',
  'visible' => '${e['agent']}=${e['value']}',
  'attach' => '${e['agent']}→${e['to']}',
  'choices' => [
    for (final c in e['choices']! as List)
      (c as Map)['default'] == true ? '(default)' : c['text'],
  ].join(' | '),
  _ => '',
};

void main(List<String> args) {
  List<Map<String, Object?>> read(String p) => [
    for (final l in File(p).readAsLinesSync())
      if (l.trim().isNotEmpty) jsonDecode(l) as Map<String, Object?>,
  ];
  final ours = read(args[0]), base = read(args[1]);
  double start(List<Map<String, Object?>> ls) =>
      ls.firstWhere(
            (l) =>
                l['type'] == 'chore_start' &&
                l['file'] == 'env_forestTreehouse_cs_treeHouse_1.chore',
          )['t']!
          as double;
  final t0 = start(ours), b0 = start(base);
  double until(List<Map<String, Object?>> ls, double z) =>
      (ls.firstWhere((l) => l['type'] == 'choice')['t']! as double) - z;
  final end = until(base, b0);
  Iterable<(String, double)> events(List<Map<String, Object?>> ls, double z) =>
      ls
          .where((l) => _types.contains(l['type']))
          .map((l) => ('${l['type']} ${_key(l)}', (l['t']! as double) - z))
          .where((e) => e.$2 < end - 1e-6);
  final mine = events(ours, t0).toList();
  final theirs = events(base, b0).toList();
  var matched = 0, late = 0;
  final used = List.filled(mine.length, false);
  final missing = <String>[];
  for (final (k, t) in theirs) {
    final i = [
      for (var j = 0; j < mine.length; j++)
        if (!used[j] && mine[j].$1 == k) j,
    ].firstOrNull;
    if (i == null) {
      missing.add('  ${t.toStringAsFixed(3)} $k');
      continue;
    }
    used[i] = true;
    final d = t.abs() < 1e-9 && mine[i].$2 < 0 ? 0.0 : mine[i].$2 - t;
    if (d.abs() <= 1 / 60 + 1e-6) {
      matched++;
    } else {
      late++;
      print(
        '  Δ${d >= 0 ? '+' : ''}${d.toStringAsFixed(3)} at ${t.toStringAsFixed(3)} $k',
      );
    }
  }
  print(
    'baseline events before the pick (${end.toStringAsFixed(3)} s): ${theirs.length}; '
    'within a frame $matched; off by more $late; missing ${missing.length}',
  );
  if (missing.isNotEmpty) print('missing in ours:\n${missing.join('\n')}');
  final extra = [
    for (var j = 0; j < mine.length; j++)
      if (!used[j]) '  ${mine[j].$2.toStringAsFixed(3)} ${mine[j].$1}',
  ];
  if (extra.isNotEmpty) {
    print('only in ours (${extra.length}):\n${extra.join('\n')}');
  }
}
