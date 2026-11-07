// Every distinct shader but Mesh's pixel shaders as GLSL, for reading:
// <out dir>/<effect>/<stage>_<pack>_<index>.txt, first line the feature keys.
//   dart --packages=… dump_effects.dart <s2> <out dir>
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
  final seen = <String>{};
  var written = 0, failed = 0;
  try {
    for (var n = 0; n < packs.length; n++) {
      final f = vfs.resolve(packs[n]);
      if (f == null) continue;
      final pack = FxPack.open(f.open(), s2ComputeEffects);
      for (final p in pack.programs) {
        final k = p.key;
        if (k.quality != 0) continue;
        final name = s2Effects[k.effect].name;
        for (final pass in p.passes) {
          for (final i in pass.shaders) {
            if (i < 0 || i >= pack.shaders.length) continue;
            final stage = pack.shaders[i].stage.name;
            // Mesh's pixel shaders are the material sweep's, not this dump's.
            if (k.effect == 0 && stage != 'vertex') continue;
            final id = '$name/${stage}_${n}_$i';
            if (!seen.add(id)) continue;
            final blob = pack.shaderBlob(i);
            try {
              final g = translateDxbc(blob.dxbc, blob.bindings, exact: false);
              final features = s2FeatureNames(
                k.staticFeatures,
                k.dynamicFeatures,
              );
              File('${args[1]}/$id.txt')
                ..parent.createSync(recursive: true)
                ..writeAsStringSync('// $features\n${g.source}\n');
              written++;
            } on DxbcError {
              failed++;
            }
          }
        }
      }
    }
    print('$written shaders, $failed untranslated');
  } finally {
    vfs.close();
  }
}
