// A material's Mesh pixel shader at its shortest feature key as GLSL, and the
// same key's shader for a second material, to see what is the material's own.
//   dart --packages=… dump_material.dart <s2> <crc hex> <out dir>
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final crc = BigInt.parse(args[1], radix: 16).toSigned(64).toInt();
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  try {
    final pack = FxPack.open(
      vfs.resolve('MC2_pc_Shaders_mem.t3fxpack')!.open(),
      s2ComputeEffects,
    );
    final mine = <String, int>{};
    final byKey = <String, Map<int, int>>{};
    for (final p in pack.programs) {
      final k = p.key;
      if (k.effect != 0 || k.quality != 0) continue;
      final i = p.passes.first.pixel;
      if (i < 0) continue;
      final key = '${k.staticFeatures}|${k.dynamicFeatures}';
      (byKey[key] ??= {})[k.materialCrc] = i;
      if (k.materialCrc == crc) mine[key] = i;
    }
    int size(int i) => pack.shaders[i].size;
    final keys = mine.keys.toList()
      ..sort((a, b) => size(mine[a]!).compareTo(size(mine[b]!)));
    Directory(args[2]).createSync(recursive: true);
    void dump(String key, int shader, String name) {
      final f = key.split('|');
      final blob = pack.shaderBlob(shader);
      final g = translateDxbc(blob.dxbc, blob.bindings, exact: false);
      final names = [
        for (final b in blob.bindings)
          '${s2Parameters[b.parameter].name}@${b.slot}',
      ];
      File('${args[2]}/$name.txt').writeAsStringSync(
        '// ${s2FeatureNames(int.parse(f[0]), int.parse(f[1]))}\n'
        '// shader $shader, bindings $names\n${g.source}\n',
      );
    }

    if (args.length > 3 && args[3] == 'all') {
      for (final key in keys) {
        dump(key, mine[key]!, 'k_${key.replaceAll('|', '_')}');
      }
      print('dumped ${keys.length}');
      return;
    }
    print('keys ${keys.length}');
    for (final key in keys.take(3)) {
      final f = key.split('|');
      print(
        '${size(mine[key]!)} ${s2FeatureNames(int.parse(f[0]), int.parse(f[1]))}',
      );
    }
    final key = keys.first;
    dump(key, mine[key]!, 'a_simple');
    final rich = keys[keys.length ~/ 2];
    dump(rich, mine[rich]!, 'a_rich');
    final others = byKey[key]!.entries.where((e) => e.key != crc).toList()
      ..sort((a, b) => size(a.value).compareTo(size(b.value)));
    final other = others[others.length ~/ 2];
    print(
      'other ${other.key.toUnsigned(64).toRadixString(16)} '
      '${size(other.value)}, ${others.length} others at the key',
    );
    dump(key, other.value, 'b_simple');
  } finally {
    vfs.close();
  }
}
