// One material's Mesh pixel shaders at every key of every pack, translated,
// as research/2026-11-07/s2native/diff/sweep.py reads them
// (<out>/k_<static>_<dynamic>.txt, the first line its features), and the
// surface the slicer generates for it (<out>/surface.glsl), for an A/B sweep
// of the native Mesh effect on that material.
//   dart --packages=<tree>/.dart_tool/package_config.json \
//       dump_material_keys.dart <s2 install> <crc hex> <out dir>
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_convert/src/shader/surface_gen.dart';
import 'package:mcsm_tool/src/slice/slice_shaders.dart';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  final out = Directory(args[2])..createSync(recursive: true);
  String? surface;
  final seen = <String>{};
  for (final pack in openShaderPacks(vfs)) {
    for (final p in pack.programs) {
      final k = p.key;
      if (k.crcHex != args[1] || k.effect != 0 || k.quality != 0) continue;
      final i = p.passes.first.pixel;
      final name = 'k_${k.staticFeatures}_${k.dynamicFeatures}';
      if (i < 0 || !seen.add(name)) continue;
      final blob = pack.shaderBlob(i);
      final t = translateDxbc(blob.dxbc, blob.bindings, exact: false).source;
      final features = s2FeatureNames(k.staticFeatures, k.dynamicFeatures);
      File('${out.path}/$name.txt').writeAsStringSync('// $features\n$t');
      if (features.length == 2 &&
          features.contains('ALLOW_HBAO') &&
          features.contains('ENL_TEXTURE')) {
        surface ??= generateSurface(t);
      }
    }
  }
  vfs.close();
  if (surface != null) File('${out.path}/surface.glsl').writeAsStringSync(surface);
  print('${seen.length} keys, surface ${surface == null ? 'none' : 'written'}');
}
