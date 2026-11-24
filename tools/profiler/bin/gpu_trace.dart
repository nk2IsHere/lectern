// GPU time per render pass of the player, from a Metal System Trace named by
// the player's pass log.
//
//   dart run tools/profiler/bin/gpu_trace.dart <player> <out dir> <delay s> [player args…]
//   dart run tools/profiler/bin/gpu_trace.dart --passes <out dir>
//
// The first form plays unattended and silent at the owner's window with
// MCSM_GPU_PASS_LOG, records a 3 s Metal System Trace after <delay>
// seconds, exports its GPU intervals and prints the GPU time per render
// pass. A scene bench entry gives the player arguments, such as --slice=…
// --routes=… --route=<bench out>/<entry>/route.jsonl --until=40. The second
// form prints the passes of an earlier out dir again. macOS only.
import 'dart:io';

import 'package:xml/xml.dart';

Future<void> main(List<String> args) async {
  if (args.length == 2 && args.first == '--passes') {
    _passes(args[1]);
    return;
  }
  if (args.length < 3) {
    stderr.writeln(
      'usage: gpu_trace.dart <player> <out dir> <delay s> [player args…] | '
      '--passes <out dir>',
    );
    exit(2);
  }
  final [player, out, delayArg, ...rest] = args;
  final delay = int.parse(delayArg);
  final dir = Directory(out);
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  final load = File('$out/load.txt')
    ..writeAsStringSync('${Process.runSync('uptime', []).stdout}');
  // Detached, the player leads a process group of its own, which ends with
  // this tool.
  final p = await Process.start(
    player,
    [
      '--background=on',
      '--saves=off',
      '--audio=mute',
      '--window=1800x1039',
      '--profile=$out/profile',
      ...rest,
    ],
    environment: {'MCSM_GPU_PASS_LOG': '$out/passes.txt'},
    mode: ProcessStartMode.detachedWithStdio,
  );
  final log = File('$out/stdout.txt').openWrite();
  p.stdout.listen(log.add);
  p.stderr.listen(log.add);
  void stopGroup() => Process.runSync('kill', ['-TERM', '-${p.pid}']);
  ProcessSignal.sigint.watch().listen((_) {
    stopGroup();
    exit(130);
  });
  await Future<void>.delayed(Duration(seconds: delay));
  final trace = Process.runSync('xcrun', [
    'xctrace', 'record', '--template', 'Metal System Trace', //
    '--attach', '${p.pid}', '--time-limit', '3s', '--output', '$out/x.trace',
  ]);
  File('$out/xctrace.txt').writeAsStringSync('${trace.stdout}${trace.stderr}');
  // A detached process has no exit code, so its end is polled, for at most
  // ten minutes.
  for (var i = 0; i < 600; i++) {
    if (Process.runSync('kill', ['-0', '${p.pid}']).exitCode != 0) break;
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  stopGroup();
  await log.close();
  load.writeAsStringSync(
    '${Process.runSync('uptime', []).stdout}',
    mode: FileMode.append,
  );
  final export = Process.runSync('xcrun', [
    'xctrace', 'export', '--input', '$out/x.trace', '--xpath', //
    '/trace-toc/run[@number="1"]/data/table[@schema="metal-gpu-intervals"]',
  ]);
  File('$out/gpu-intervals.xml').writeAsStringSync('${export.stdout}');
  _passes(out);
}

/// Prints the GPU time per pass of the trace in [out], and writes it to
/// `passes-gpu.txt` there. The pass log has an `S <id> <µs> <pass>` line per
/// command buffer of the renderer and an `F <µs>` line per display frame, and
/// one command buffer per logged pass is taken. The trace numbers command
/// buffers in creation order, so between two of Flutter's raster command
/// buffers (three numbers apart) lie a log frame's buffers plus one or two of
/// Flutter's own. Each traced frame is named by the log's most common frame
/// one or two buffers shorter, as the trace's 3 s cannot be placed in the log
/// by time. Compute-only buffers are counted apart. A pass's time is its
/// vertex plus fragment channel time; passes overlap on the GPU, so the sum
/// is an upper bound of a frame's GPU time.
void _passes(String out) {
  final root = XmlDocument.parse(
    File('$out/gpu-intervals.xml').readAsStringSync(),
  ).rootElement;
  final ids = <String, XmlElement>{};
  XmlElement deref(XmlElement e) => ids[e.getAttribute('ref')] ?? e;
  String raw(XmlElement e) {
    e = deref(e);
    final t = e.innerText.trim();
    return e.children.whereType<XmlText>().any((c) => c.value.trim().isNotEmpty)
        ? t
        : (e.getAttribute('fmt') ?? t);
  }

  String fmt(XmlElement e) {
    e = deref(e);
    return e.getAttribute('fmt') ?? e.innerText;
  }

  final cols = [
    for (final c in root.findAllElements('col'))
      c.getElement('mnemonic')!.innerText,
  ];
  // Vertex, fragment and compute channel time by command buffer.
  final cb = <int, Map<String, int>>{};
  for (final row in root.findAllElements('row')) {
    for (final c in row.descendantElements) {
      final id = c.getAttribute('id');
      if (id != null) ids[id] = c;
    }
    final cells = row.childElements.toList();
    final r = {
      for (var i = 0; i < cols.length && i < cells.length; i++)
        cols[i]: cells[i],
    };
    if (!fmt(r['process']!).contains('mcsm')) continue;
    final id = int.parse(raw(r['cmdbuffer-id']!));
    final duration = int.parse(raw(r['duration']!));
    final e = cb.putIfAbsent(id, () => {'V': 0, 'F': 0, 'C': 0});
    final channel = fmt(r['channel-name']!)[0];
    e[channel] = (e[channel] ?? 0) + duration;
  }
  final keys = cb.keys.toList()..sort();
  final raster = {
    for (var i = 0; i + 1 < keys.length; i++)
      if (keys[i + 1] - keys[i] == 3) keys[i],
  };
  final seq = <List<int>>[];
  var cur = <int>[];
  final extra = <String, int>{};
  for (final k in keys) {
    final e = cb[k]!;
    if (raster.contains(k)) {
      seq.add(cur);
      cur = [];
      extra['Flutter raster'] =
          (extra['Flutter raster'] ?? 0) + e['V']! + e['F']!;
    } else if (e['V']! + e['F']! == 0) {
      extra['compute-only'] = (extra['compute-only'] ?? 0) + e['C']!;
    } else {
      cur.add(k);
    }
  }
  final traced = [
    for (final s
        in seq.length > 2 ? seq.sublist(1, seq.length - 1) : <List<int>>[])
      if (s.isNotEmpty) s,
  ];
  final frames = <List<String>>[];
  var frame = <String>[];
  for (final line in File('$out/passes.txt').readAsLinesSync()) {
    final p = line.split(RegExp(r'\s+'))..removeWhere((s) => s.isEmpty);
    if (p.isEmpty) continue;
    if (p[0] == 'F') {
      if (frame.isNotEmpty) frames.add(frame);
      frame = [];
    } else if (p[0] == 'S' && p.length > 3) {
      frame.add(p.sublist(3).join(' '));
    }
  }
  final shapes = <String, (List<String>, int)>{};
  for (final f in frames) {
    final key = f.join('\u0000');
    final (_, n) = shapes[key] ?? (f, 0);
    shapes[key] = (f, n + 1);
  }
  final byLength = <int, List<String>>{};
  for (final (shape, _)
      in shapes.values.toList()..sort((a, b) => b.$2.compareTo(a.$2))) {
    byLength.putIfAbsent(shape.length, () => shape);
  }
  final names = <(int, String), List<int>>{};
  var n = 0;
  for (final s in traced) {
    final shape = byLength[s.length - 1] ?? byLength[s.length - 2];
    if (shape == null) continue;
    n++;
    for (var j = 0; j < s.length; j++) {
      final name = j < shape.length ? shape[j] : '(after the log: Flutter)';
      final a = names.putIfAbsent((j, name), () => [0, 0, 0]);
      a[0]++;
      a[1] += cb[s[j]]!['V']!;
      a[2] += cb[s[j]]!['F']!;
    }
  }
  final lines = <String>['$n of ${traced.length} traced frames named'];
  if (n == 0) {
    lines.add('no traced frame matches a frame of the pass log');
    File('$out/passes-gpu.txt').writeAsStringSync('${lines.join('\n')}\n');
    lines.forEach(stdout.writeln);
    return;
  }
  String ms(num v) => (v / n / 1e6).toStringAsFixed(3);
  var total = 0;
  final sorted = names.entries.toList()
    ..sort((a, b) {
      final c = a.key.$1.compareTo(b.key.$1);
      return c != 0 ? c : a.key.$2.compareTo(b.key.$2);
    });
  for (final MapEntry(key: (j, name), value: [_, v, f]) in sorted) {
    total += v + f;
    lines.add(
      '${'$j'.padLeft(3)} ${ms(v + f).padLeft(7)} ms  V ${ms(v).padLeft(6)} '
      'F ${ms(f).padLeft(6)}  $name',
    );
  }
  lines.add('passes total ${ms(total)} ms/frame');
  for (final MapEntry(:key, :value) in extra.entries) {
    final per = traced.isEmpty ? 0 : value / traced.length / 1e6;
    lines.add('$key: ${per.toStringAsFixed(3)} ms/frame');
  }
  File('$out/passes-gpu.txt').writeAsStringSync('${lines.join('\n')}\n');
  lines.forEach(stdout.writeln);
}
