// Decodes every CompressedSkeletonPoseKeys2 value in every .anm of every copy
// of every S2 archive with telltale's decoder, and counts what playback
// depends on (docs/formats/telltale/visual/animation.md
// "CompressedSkeletonPoseKeys2 (S2)").
//
//   cd tools/mcsm && dart run ../../research/2026-11-03/s2a2/cspk2_sweep.dart \
//       <s2 install> [--jobs=N] [--out=<stats.json>] [--dump=<anm name>]
//
// --dump prints one clip's channels (bone, part, times, values) as JSON lines
// for comparison with another decoder.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:telltale/telltale.dart';

Future<void> main(List<String> args) async {
  final dir = args.first;
  String? opt(String name) => args
      .where((a) => a.startsWith('--$name='))
      .map((a) => a.substring(name.length + 3))
      .firstOrNull;
  final jobs = int.parse(opt('jobs') ?? '4');
  final dump = opt('dump');
  if (dump != null) return _dump(dir, dump);
  final archives = GameInstall.open(dir).archivePaths();
  final results = <Map<String, Object?>>[];
  var next = 0;
  Future<void> worker() async {
    while (next < archives.length) {
      final p = archives[next++];
      results.add(await Isolate.run(() => _sweep(dir, p)));
    }
  }

  await Future.wait([for (var i = 0; i < jobs; i++) worker()]);
  final counts = <String, num>{};
  final failures = <String>[];
  final examples = <String, String>{};
  for (final r in results) {
    for (final e in (r['counts'] as Map).entries) {
      final k = e.key as String, v = e.value as num;
      counts[k] = k.startsWith('max')
          ? max(counts[k] ?? 0, v)
          : (counts[k] ?? 0) + v;
    }
    failures.addAll((r['failures'] as List).cast<String>());
    for (final e in (r['examples'] as Map).entries) {
      examples.putIfAbsent(e.key as String, () => e.value as String);
    }
  }
  final keys = counts.keys.toList()..sort();
  for (final k in keys) {
    print('$k: ${counts[k]}');
  }
  print('examples: $examples');
  print('failures: ${failures.length}');
  failures.take(50).forEach((f) => print('  $f'));
  if (opt('out') case final out?) {
    File(out).writeAsStringSync(
      const JsonEncoder.withIndent(
        ' ',
      ).convert({'counts': counts, 'examples': examples, 'failures': failures}),
    );
  }
}

Map<String, Object?> _sweep(String dir, String path) {
  final reg = MetaTypeRegistry.s2;
  final counts = <String, num>{};
  final failures = <String>[];
  final examples = <String, String>{};
  void count(String k, [num n = 1]) => counts[k] = (counts[k] ?? 0) + n;
  void most(String k, num v) => counts[k] = max(counts[k] ?? 0, v);
  void example(String k, String where) => examples.putIfAbsent(k, () => where);

  final a = GameInstall.open(dir).openArchive(path);
  try {
    for (final e in a.entries) {
      if (!e.name.toLowerCase().endsWith('.anm')) continue;
      count('anmFiles');
      final where = '${a.name.split('/').last}:${e.name}';
      final AnimationData anim;
      try {
        anim = AnimationData.fromMeta(MetaFile.parse(a.open(e), reg));
      } on TelltaleFormatError catch (err) {
        failures.add('$where: ${err.message}');
        continue;
      }
      for (final v in anim.values) {
        if (v.type != 'CompressedSkeletonPoseKeys2') continue;
        count('values');
        final t = v.tracks!;
        if (!t.streamOrdered) {
          count('streamOutOfOrder');
          example('streamOutOfOrder', where);
        }
        count('bones', t.bones.length);
        for (var b = 0; b < t.bones.length; b++) {
          final tr = t.translations[b], rot = t.rotations[b];
          if (tr == null && rot == null) count('bonesWithoutKeys');
          if ((tr == null) != (rot == null)) {
            count('bonesWithOneChannel');
            example('bonesWithOneChannel', where);
          }
          for (final (part, c, w) in [('T', tr, 3), ('R', rot, 4)]) {
            if (c == null) continue;
            count('channels');
            count('keys', c.length);
            if (c.times.first > 0) {
              count('firstKeyAfter0');
              most('maxFirstKeyTime', c.times.first);
            }
            for (var k = 1; k < c.length; k++) {
              if (c.times[k] < c.times[k - 1]) {
                count('timesDecrease');
                example('timesDecrease', '$where $part$b');
              }
              if (c.times[k] == c.times[k - 1]) count('equalTimes');
            }
            final last = c.times.last;
            final gap = anim.length - last;
            if (gap > 1e-4) {
              count('lastKeyBeforeEnd');
              most('maxGapToEnd', gap);
              final n = c.length;
              var moving = false;
              if (n >= 2) {
                for (var j = 0; j < w; j++) {
                  if (c.values[(n - 1) * w + j] != c.values[(n - 2) * w + j]) {
                    moving = true;
                  }
                }
              }
              if (moving) {
                count('extrapolatesPastLastKey');
                example('extrapolatesPastLastKey', '$where $part$b');
              }
            }
            if (w == 4) {
              for (var k = 0; k < c.length; k++) {
                var s = 0.0;
                for (var j = 0; j < 4; j++) {
                  s += c.values[k * 4 + j] * c.values[k * 4 + j];
                }
                most('maxQuatNormError', (sqrt(s) - 1).abs());
              }
            }
          }
        }
      }
    }
  } finally {
    a.close();
  }
  return {'counts': counts, 'failures': failures, 'examples': examples};
}

void _dump(String dir, String name) {
  final inst = GameInstall.open(dir);
  final vfs = GameVfs.mount(inst, tolerant: true);
  final f = MetaFile.parse(vfs.resolve(name)!.open(), MetaTypeRegistry.s2);
  final anim = AnimationData.fromMeta(f);
  for (final v in anim.values) {
    final t = v.tracks;
    if (t == null) continue;
    for (var b = 0; b < t.bones.length; b++) {
      for (final (part, c) in [
        ('T', t.translations[b]),
        ('R', t.rotations[b]),
      ]) {
        if (c == null) continue;
        print(
          jsonEncode({
            'bone': b,
            'part': part,
            'times': c.times,
            'values': c.values,
          }),
        );
      }
    }
  }
  vfs.close();
}
