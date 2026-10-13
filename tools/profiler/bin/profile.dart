// The player's VM-service profiler (docs/superpowers/plans/2026-10-13-perf-
// c1-gc.md): attaches to a profile build and, per window of game time (read
// from the run's --profile frames.jsonl), records CPU samples (top self and
// inclusive functions), GC pauses (the timeline's GC stream) and allocation
// by class (the allocation profile, reset at the window's start).
//
// dart run tools/profiler/bin/profile.dart <wsUri> <frames.jsonl> <outDir>
//     <name>:<t0>:<t1>...
import 'dart:convert';
import 'dart:io';

import 'package:profiler/summary.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

/// The game time of the last frame written to [path].
double? lastT(String path) {
  try {
    final raf = File(path).openSync();
    final len = raf.lengthSync();
    final start = len > 20000 ? len - 20000 : 0;
    raf.setPositionSync(start);
    final s = utf8.decode(raf.readSync(len - start), allowMalformed: true);
    raf.closeSync();
    for (final l in s.split('\n').reversed) {
      if (!l.startsWith('{') || !l.endsWith('}')) continue;
      final m = jsonDecode(l) as Map;
      if (m['t'] is num) return (m['t'] as num).toDouble();
    }
  } on Object {
    // Not written yet.
  }
  return null;
}

Future<void> main(List<String> args) async {
  final vm = await vmServiceConnectUri(args[0]);
  final frames = args[1];
  final out = Directory(args[2])..createSync(recursive: true);
  await vm.setFlag('profiler', 'true');
  await vm.setFlag('profile_period', '1000');
  await vm.setVMTimelineFlags(['GC']);
  for (final w in [for (final a in args.skip(3)) a.split(':')]) {
    final name = w[0];
    final t0 = double.parse(w[1]), t1 = double.parse(w[2]);
    while ((lastT(frames) ?? -1) < t0) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final isolates = (await vm.getVM()).isolates ?? const <IsolateRef>[];
    for (final iso in isolates) {
      try {
        await vm.getAllocationProfile(iso.id!, reset: true);
      } on Object {
        // A worker isolate that has exited.
      }
    }
    await vm.clearVMTimeline();
    final origin = (await vm.getVMTimelineMicros()).timestamp!;
    stderr.writeln('$name: from t=${lastT(frames)}');
    while ((lastT(frames) ?? -1) < t1) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final end = (await vm.getVMTimelineMicros()).timestamp!;
    final seconds = (end - origin) / 1e6;
    stderr.writeln('$name: to t=${lastT(frames)} ($seconds s)');
    final result = <String, Object?>{'window': w, 'seconds': seconds};
    for (final iso in (await vm.getVM()).isolates ?? const <IsolateRef>[]) {
      try {
        result[iso.name!] = await _isolate(vm, iso, origin, end - origin);
      } on Object catch (e) {
        result[iso.name!] = {'error': '$e'};
      }
    }
    final tl = await vm.getVMTimeline(
      timeOriginMicros: origin,
      timeExtentMicros: end - origin,
    );
    final events = [
      for (final e in tl.traceEvents ?? <TimelineEvent>[])
        if (e.json case final Map<String, Object?> j) j,
    ];
    result['gc'] = gcSummary(events, seconds);
    // A few collections' own numbers (heap sizes, reasons) for diagnosis.
    result['gcSample'] = [
      for (final e in events)
        if ((e['name'] as String? ?? '').startsWith('Collect') &&
            (e['args'] as Map?)?.isNotEmpty == true)
          {'name': e['name'], 'args': e['args']},
    ].take(6).toList();
    File(
      '${out.path}/$name.json',
    ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(result));
  }
  await vm.dispose();
}

Future<Map<String, Object?>> _isolate(
  VmService vm,
  IsolateRef iso,
  int origin,
  int extent,
) async {
  final cpu = await vm.getCpuSamples(iso.id!, origin, extent);
  final fns = cpu.functions ?? const <ProfileFunction>[];
  final samples = cpu.samples ?? const <CpuSample>[];
  final self = <int, int>{}, incl = <int, int>{};
  for (final s in samples) {
    final st = s.stack ?? const <int>[];
    if (st.isEmpty) continue;
    self[st.first] = (self[st.first] ?? 0) + 1;
    for (final i in st.toSet()) {
      incl[i] = (incl[i] ?? 0) + 1;
    }
  }
  Map<String, Object?> describe(int i, int n) {
    final f = fns[i].function;
    final name = switch (f) {
      FuncRef(:final name, :final owner) => switch (owner) {
        ClassRef(name: final o?) => '$o.$name',
        FuncRef(name: final o?) => '$o.$name',
        _ => name ?? '?',
      },
      NativeFunction(:final name) => 'native $name',
      _ => '$f',
    };
    return {
      'n': n,
      'pct': samples.isEmpty ? 0 : n * 100 / samples.length,
      'fn': name,
      'url': fns[i].resolvedUrl ?? '',
    };
  }

  List<Map<String, Object?>> top(Map<int, int> m, int k) => [
    for (final e
        in (m.entries.toList()..sort((a, b) => b.value - a.value)).take(k))
      describe(e.key, e.value),
  ];
  final alloc = await vm.getAllocationProfile(iso.id!);
  return {
    'samples': samples.length,
    'self': top(self, 40),
    'inclusive': top(incl, 60),
    'alloc': allocTop([
      for (final m in alloc.members ?? const <ClassHeapStats>[])
        if ((m.accumulatedSize ?? 0) > 0)
          (m.classRef?.name ?? '?', m.accumulatedSize!),
    ], extent / 1e6),
  };
}
