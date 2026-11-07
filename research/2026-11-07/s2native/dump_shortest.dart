// Every Mesh material's pixel shader at its reference key, the input of
// diff/gen_surface.py: ALLOW_HBAO with Enlighten when it has that key, else its
// shortest.
//   dart --packages=… dump_shortest.dart <s2> <out dir>
// With a count, every material's keys instead, evenly over its sorted keys, as
// sweep.py reads them: <out dir>/<crc>/k_<static>_<dynamic>.txt.
//   dart --packages=… dump_shortest.dart <s2> <out dir> <keys per material>
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

const packs = [
  'MC2_pc_Shaders_mem.t3fxpack',
  'MC2_pc_Shaders02.t3fxpack',
  'MC2_pc_Shaders03.t3fxpack',
  'MC2_pc_Shaders04.t3fxpack',
  'MC2_pc_Shaders05.t3fxpack',
];

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  Directory(args[1]).createSync(recursive: true);
  final done = <String>{};
  final sample = args.length > 2 ? int.parse(args[2]) : 0;
  try {
    for (final name in packs) {
      final f = vfs.resolve(name);
      if (f == null) continue;
      final pack = FxPack.open(f.open(), s2ComputeEffects);
      final best = <String, (FxProgramKey, int)>{};
      bool reference(FxProgramKey k) {
        final n = s2FeatureNames(k.staticFeatures, k.dynamicFeatures);
        return n.length == 2 &&
            n.contains('ALLOW_HBAO') &&
            n.contains('ENL_TEXTURE');
      }

      for (final p in pack.programs) {
        final k = p.key;
        if (k.effect != 0 || k.quality != 0 || done.contains(k.crcHex)) {
          continue;
        }
        final i = p.passes.first.pixel;
        if (i < 0) continue;
        final b = best[k.crcHex];
        if (b == null ||
            (!reference(b.$1) &&
                (reference(k) ||
                    pack.shaders[i].size < pack.shaders[b.$2].size))) {
          best[k.crcHex] = (k, i);
        }
      }
      if (sample > 0) {
        _sample(pack, args[1], sample);
        continue;
      }
      for (final MapEntry(key: crc, value: (k, i)) in best.entries) {
        final blob = pack.shaderBlob(i);
        final g = translateDxbc(blob.dxbc, blob.bindings, exact: false);
        File('${args[1]}/$crc.txt').writeAsStringSync(
          '// ${s2FeatureNames(k.staticFeatures, k.dynamicFeatures)}\n'
          '${g.source}\n',
        );
        done.add(crc);
      }
    }
    print('${done.length} materials');
  } finally {
    vfs.close();
  }
}

String _hex(int crc) =>
    BigInt.from(crc).toUnsigned(64).toRadixString(16).padLeft(16, '0');

void _sample(FxPack pack, String out, int count) {
  final byCrc = <int, List<(FxProgramKey, int)>>{};
  for (final p in pack.programs) {
    final k = p.key;
    if (k.effect != 0 || k.quality != 0) continue;
    final i = p.passes.first.pixel;
    if (i >= 0) (byCrc[k.materialCrc] ??= []).add((k, i));
  }
  for (final MapEntry(key: crc, value: keys) in byCrc.entries) {
    keys.sort(
      (a, b) => a.$1.staticFeatures != b.$1.staticFeatures
          ? a.$1.staticFeatures.compareTo(b.$1.staticFeatures)
          : a.$1.dynamicFeatures.compareTo(b.$1.dynamicFeatures),
    );
    final dir = Directory('$out/${_hex(crc)}')..createSync(recursive: true);
    final step = keys.length <= count ? 1 : keys.length / count;
    for (var n = 0.0; n < keys.length; n += step) {
      final (k, i) = keys[n.floor()];
      final blob = pack.shaderBlob(i);
      final g = translateDxbc(blob.dxbc, blob.bindings, exact: false);
      File(
        '${dir.path}/k_${k.staticFeatures}_${k.dynamicFeatures}.txt',
      ).writeAsStringSync(
        '// ${s2FeatureNames(k.staticFeatures, k.dynamicFeatures)}\n'
        '// shader $i\n${g.source}\n',
      );
    }
  }
}
