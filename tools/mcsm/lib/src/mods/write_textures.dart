import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart' show ktx2Rgba8;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart';

import '../work_pool.dart';
import 'original_texture.dart';

/// Writes the textures of [slice] as PNG files into the folder [to], each
/// with the name that a texture pack gives its picture. The textures that a
/// picture cannot replace are left out. Returns the count written and the
/// names left out.
Future<({int written, List<String> left})> writeTextures(
  String slice,
  String to, {
  int? workers,
  void Function(int done, int all)? progress,
}) async {
  final stems = {
    for (final e in sliceEntries(slice, 'textures'))
      if (baseNameOf(e.rel) case final n when n.endsWith('.ktx2'))
        n.substring(0, n.length - 5),
  }.toList()..sort();
  Directory(to).createSync(recursive: true);
  final width = workers ?? defaultThreads();
  final pool = await WorkPool.start(slice, _work, workers: width);
  final left = <String>[];
  try {
    await pool.run(
      stems.length,
      (i) => PoolJob('png', const [], (stem: stems[i], to: to)),
      (i, out, error, stack) {
        if (error != null) Error.throwWithStackTrace(error, stack!);
        if (out!.value == false) left.add(stems[i]);
        progress?.call(i + 1, stems.length);
      },
    );
  } finally {
    await pool.close();
  }
  return (written: stems.length - left.length, left: left);
}

const Map<String, PoolWork> _work = {'png': _png};

/// Writes one texture. The output's value is false for one that is no flat
/// picture.
PoolOutput _png(PoolContext c, PoolJob job) {
  final (:stem, :to) = job.args! as ({String stem, String to});
  final f = sliceGameFile(c.setup! as String, texturePath(stem))!;
  if (OriginalTexture.read(stem, f).refusal != null) {
    return PoolOutput(const [], false);
  }
  final t = ktx2Rgba8(f.bytes());
  File(
    '$to/$stem.png',
  ).writeAsBytesSync(encodePng(t.width, t.height, t.rgba, level: 6));
  return PoolOutput(const [], true);
}
