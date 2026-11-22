// Lists the S2 clips whose wrist_R or wrist_L keys rotate the wrist, split
// into the twist about the bone's axis (local z) and the swing off it, the
// largest of each over the channel's keys:
//   cd tools/mcsm && dart run ../../research/2026-11-22/anim3/wrist_sweep.dart \
//       <s2 install> <archive substring> [--jobs=N]
import 'dart:isolate';
import 'dart:math';

import 'package:telltale/telltale.dart';

Future<void> main(List<String> args) async {
  final dir = args[0], filter = args[1];
  final jobs = int.parse(
    args.where((a) => a.startsWith('--jobs=')).firstOrNull?.substring(7) ?? '6',
  );
  final archives = GameInstall.open(
    dir,
  ).archivePaths().where((p) => p.contains(filter)).toList();
  final rows = <String>[];
  var next = 0;
  Future<void> worker() async {
    while (next < archives.length) {
      final p = archives[next++];
      rows.addAll(await Isolate.run(() => _sweep(dir, p)));
    }
  }

  await Future.wait([for (var i = 0; i < jobs; i++) worker()]);
  rows.sort();
  rows.forEach(print);
}

final _wrists = {crc64OfName('wrist_R'): 'R', crc64OfName('wrist_L'): 'L'};

List<String> _sweep(String dir, String path) {
  final out = <String>[];
  final a = GameInstall.open(dir).openArchive(path);
  final seen = <String>{};
  for (final e in a.entries) {
    if (!e.name.toLowerCase().endsWith('.anm') || !seen.add(e.name)) continue;
    final AnimationData anim;
    try {
      anim = AnimationData.fromMeta(
        MetaFile.parse(a.open(e), MetaTypeRegistry.s2),
      );
    } on TelltaleFormatError {
      continue;
    }
    for (final v in anim.values) {
      final t = v.tracks;
      if (t == null) continue;
      for (var b = 0; b < t.bones.length; b++) {
        final side = _wrists[t.bones[b]];
        final r = t.rotations[b];
        if (side == null || r == null) continue;
        var twist = 0.0, swing = 0.0;
        for (var k = 0; k < r.length; k++) {
          final x = r.values[4 * k], y = r.values[4 * k + 1];
          final z = r.values[4 * k + 2], w = r.values[4 * k + 3];
          final tw = 2 * atan2(z.abs(), w.abs()) * 180 / pi;
          final sw = 2 * asin(min(1.0, sqrt(x * x + y * y))) * 180 / pi;
          twist = max(twist, tw);
          swing = max(swing, sw);
        }
        if (twist > 0.5 || swing > 0.5) {
          out.add(
            '${e.name} $side twist ${twist.toStringAsFixed(1)} '
            'swing ${swing.toStringAsFixed(1)} keys ${r.length}',
          );
        }
      }
    }
  }
  a.close();
  return out;
}
