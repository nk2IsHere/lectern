// S2a sweep: every copy of every .d3dtx and .d3dmesh in all mounted S2
// archives is read and converted in memory, nothing written. Textures: the
// T3Texture reader, then every layer and mip decoded to RGBA8 (the PNG
// encoder is S1's and not repeated over 14 GB); with --png also encoded.
// Meshes: T3Mesh and the full GLB conversion, checked by our glTF
// validator. Prints counts per kind and every failure.
// dart --packages=<worktree>/.dart_tool/package_config.json s2_sweep.dart <install> [--jobs=N] [--png] [--only=tex|mesh]
import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

Future<void> main(List<String> args) async {
  String? opt(String k) => args
      .where((a) => a.startsWith('--$k='))
      .map((a) => a.substring(k.length + 3))
      .firstOrNull;
  final jobs = int.parse(opt('jobs') ?? '4');
  final png = args.contains('--png');
  final only = opt('only');
  final inst = GameInstall.open(args[0]);
  final vfs = GameVfs.mount(inst, tolerant: true);
  final byArchive = <String, List<String>>{};
  final names = <String>[];
  for (final copies in vfs.allCopies()) {
    names.add(copies.first.name);
    for (final c in copies) {
      final low = c.name.toLowerCase();
      final tex = low.endsWith('.d3dtx'), mesh = low.endsWith('.d3dmesh');
      if ((tex && only != 'mesh') || (mesh && only != 'tex')) {
        byArchive.putIfAbsent(c.mount.path, () => []).add(c.name);
      }
    }
  }
  vfs.close();
  final archives = byArchive.keys.toList()..sort();
  final results = <List<Object>>[];
  var next = 0;
  Future<void> worker() async {
    while (next < archives.length) {
      final p = archives[next++];
      final list = byArchive[p]!;
      results.add(
        await Isolate.run(() => _sweep(args[0], p, list, names, png)),
      );
    }
  }

  await Future.wait([for (var i = 0; i < jobs; i++) worker()]);
  final total = <String, int>{};
  final failures = <String>[];
  for (final r in results) {
    (r[0] as Map<String, int>).forEach(
      (k, v) => total[k] = (total[k] ?? 0) + v,
    );
    failures.addAll((r[1] as List).cast<String>());
  }
  print('archives ${archives.length}');
  for (final k in total.keys.toList()..sort()) {
    print('  $k: ${total[k]}');
  }
  print('failures ${failures.length}');
  failures.take(100).forEach(print);
  exit(failures.isEmpty ? 0 : 1);
}

List<Object> _sweep(
  String install,
  String archivePath,
  List<String> list,
  List<String> allNames,
  bool png,
) {
  final inst = GameInstall.open(install);
  final reg = MetaTypeRegistry.of(inst.profile);
  final syms = MapSymbolNames(allNames);
  final count = <String, int>{};
  void inc(String k, [int n = 1]) => count[k] = (count[k] ?? 0) + n;
  final failures = <String>[];
  final a = inst.openArchive(archivePath);
  try {
    for (final n in list) {
      try {
        final f = MetaFile.parse(a.open(a.lookup(n)!), reg);
        if (n.toLowerCase().endsWith('.d3dtx')) {
          final t = TextureInfo.fromMeta(f);
          if (png) {
            convertTexture(t, mips: true);
          } else {
            for (var l = 0; l < t.layers; l++) {
              for (var k = 0; k < t.mipCount && t.hasMip(k); k++) {
                final (w, h) = t.mipSize(k);
                decodeTextureLevel(t, t.mip(k, layer: l), w, h);
                inc('texture levels decoded');
                inc('texels decoded', w * h);
              }
            }
          }
          inc('textures');
        } else {
          final m = T3Mesh.fromMeta(f);
          final glb = convertT3Mesh(m, names: fileSymbolNames(f, syms));
          final g = readGlb(glb);
          final problems = validateGltf(g.json, g.bin);
          if (problems.isNotEmpty) throw StateError(problems.first);
          inc('meshes');
          if (m.skinned) inc('skinned meshes');
          inc('mesh batches', m.batches.length);
        }
      } catch (e) {
        failures.add('$n (${archivePath.split('/').last}): $e');
      }
    }
  } finally {
    a.close();
  }
  return [count, failures];
}
