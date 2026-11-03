import 'dart:io';
import 'dart:math' as math;

import 'compare.dart';
import 'io.dart';

/// `diff`: two fingerprint files.
int diffMain(List<String> args) {
  final files = args.where((a) => !a.startsWith('--')).toList();
  final tail = double.parse(opt(args, 'tail') ?? '1e9');
  final until = double.parse(opt(args, 'until') ?? '1e9');
  final a = LineReader(files[0]), b = LineReader(files[1]);
  final cmp = Compare(Tol(args))..listAll = args.contains('--all');
  // --at=<frame>,…: the two states at these frames (scene, camera, shown
  // agents), whatever diverged before (a dump's moment).
  final at = [
    for (final x in (opt(args, 'at') ?? '').split(','))
      if (x.isNotEmpty) int.parse(x),
  ]..sort();
  // --from=<frame>: compare after that frame (a chunk's fingerprint, which
  // starts at its snapshot): both states are built up to it first.
  if (opt(args, 'from') case final String v) {
    final from = int.parse(v);
    for (final (r, side) in [(a, cmp.base), (b, cmp.now)]) {
      while (r.peek() != null && frameOf(r.peek()!) <= from) {
        side.apply(r.next()!);
      }
      side.events = [];
    }
  }
  void report(int frame) {
    final d = cmp.stateDiff();
    stdout.writeln(
      'AT frame $frame t ${cmp.now.t.toStringAsFixed(3)} ${cmp.now.scene}: '
      '${d.isEmpty ? 'same' : d.join('\n    ')}',
    );
  }

  while (true) {
    final la = a.peek(), lb = b.peek();
    if (la == null && lb == null) break;
    final f = math.min(
      la == null ? 1 << 62 : frameOf(la),
      lb == null ? 1 << 62 : frameOf(lb),
    );
    while (at.isNotEmpty && at.first < f) {
      report(at.removeAt(0));
    }
    if (at.isEmpty && args.any((x) => x.startsWith('--at='))) break;
    while (a.peek() != null && frameOf(a.peek()!) == f) {
      cmp.base.apply(a.next()!);
    }
    while (b.peek() != null && frameOf(b.peek()!) == f) {
      cmp.now.apply(b.next()!);
    }
    cmp.endFrame(f);
    if (cmp.earliest case final e? when cmp.now.t > e.t + tail && at.isEmpty) {
      break;
    }
    // --until=<s>: compare only so far (a run replayed shorter on one side).
    if (math.max(cmp.now.t, cmp.base.t) > until) break;
  }
  for (final x in at) {
    report(x);
  }
  printFirst(stdout, files[1], cmp.first.values.toList());
  if (cmp.listAll) {
    cmp.closeEpisodes();
    for (final (ch, from, to, scene, d) in cmp.episodes) {
      stdout.writeln(
        'EPISODE $ch t ${from.toStringAsFixed(3)}-${to.toStringAsFixed(3)} '
        '$scene: ${d.split('\n').first}',
      );
    }
  }
  return cmp.first.isEmpty ? 0 : 1;
}

void printFirst(IOSink o, String id, List<Object?> first) {
  final ds = [
    for (final d in first)
      d is Divergence ? d.toJson() : (d! as Map).cast<String, Object?>(),
  ]..sort((x, y) => (x['frame'] as int).compareTo(y['frame'] as int));
  if (ds.isEmpty) {
    o.writeln('$id: same');
    return;
  }
  final e = ds.first;
  o.writeln(
    '$id: DIVERGES at t ${(e['t'] as num).toStringAsFixed(3)} '
    '(frame ${e['frame']}) in ${e['scene']}',
  );
  for (final d in ds) {
    o.writeln(
      '  ${'${d['channel']}'.padRight(7)} t ${(d['t'] as num).toStringAsFixed(3)}'
      ' ${d['scene']}: ${d['detail']}',
    );
  }
}
