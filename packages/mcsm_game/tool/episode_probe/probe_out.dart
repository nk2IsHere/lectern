part of 'probe_run.dart';

extension _ProbeOut on ProbeRun {
  void _write() {
    final recorder = this.recorder;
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
    if (watchdogOn) _writeWatchdog();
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
    if (allEvents) {
      File('$out/log_timed.txt').writeAsStringSync(timedLog.join('\n'));
      File('$out/events.jsonl').writeAsStringSync(
        [for (final l in s.runtime.log.lines) jsonEncode(l)].join('\n'),
      );
    }
    if (watch != null) {
      File('$out/watch.txt').writeAsStringSync(watched.join('\n'));
    }
    // The event stores the run wrote to (the save slot's log), as UserStore
    // keeps them.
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
    if (recorder != null) {
      recorder.detach();
      final lines = const LineSplitter().convert(recorder.toJsonLines());
      final header = jsonDecode(lines.first) as Map<String, Object?>;
      header['probeChunks'] = [
        for (final e
            in chunkIds.entries.toList()
              ..sort((a, b) => a.value.compareTo(b.value)))
          e.key,
      ];
      final byFrame = <int, List<Object>>{};
      for (final (f, a) in probeActions) {
        (byFrame[f] ??= []).add(a);
      }
      final b = StringBuffer()..writeln(jsonEncode(header));
      for (var i = 1; i < lines.length; i++) {
        final acts = byFrame[i - 1];
        if (acts == null) {
          b.writeln(lines[i]);
        } else {
          final f = jsonDecode(lines[i]) as Map<String, Object?>;
          f['probe'] = acts;
          b.writeln(jsonEncode(f));
        }
      }
      final bytes = utf8.encode(b.toString());
      final path = record!;
      File(
        path,
      ).writeAsBytesSync(path.endsWith('.gz') ? gzip.encode(bytes) : bytes);
    }
    print(marks.join('\n'));
    print('unbound: ${unbound.length}');
    exit(0);
  }
}
