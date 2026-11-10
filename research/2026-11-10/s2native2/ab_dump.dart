// Writes each engine shader of the named effects twice, as a slice would
// carry it translated (a) and native (b, through the slicer's own splice),
// for the A/B sweeps: <out>/<effect>/<stage>_<index>.{a,b}.<ext>, the
// first line of each the program's features; `.refused` where the slicer
// keeps the translation.
//   dart --packages=<tree>/.dart_tool/package_config.json ab_dump.dart \
//       <s2 install> <out dir> [effect…]
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_look/mcsm_look.dart' show s2EffectFolder;
import 'package:mcsm_tool/src/slice/shader_native_s2.dart';
import 'package:mcsm_tool/src/slice/slice_shaders.dart' show s2ShaderPacks;
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final want = args.skip(2).toSet();
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  final f = vfs.resolve(s2ShaderPacks.first)!;
  final packs = [FxPack.open(f.open(), s2ComputeEffects)];
  final pack = packs.first;
  final native = NativeMesh.load(packs);
  final seen = <int>{};
  var written = 0, refused = 0;
  for (final p in pack.programs) {
    final k = p.key;
    if (k.quality != 0 || k.crcHex != '0000000000000000') continue;
    final name = s2Effects[k.effect].name ?? 'e${k.effect}';
    if (want.isNotEmpty && !want.contains(name)) continue;
    final features = s2FeatureNames(k.staticFeatures, k.dynamicFeatures);
    for (final (pi, pass) in p.passes.indexed) {
      for (final i in [pass.vertex, pass.pixel, pass.compute]) {
        if (i < 0 || !seen.add(i)) continue;
        final stage = pack.shaders[i].stage;
        final blob = pack.shaderBlob(i);
        final String a;
        try {
          a = translateDxbc(blob.dxbc, blob.bindings, exact: false).source;
        } on DxbcError {
          continue;
        }
        final b = stage == FxStage.vertex
            ? native.vertex(a, k.effect, name, k.crcHex, features)
            : native.effectFragment(
                a,
                name,
                k.crcHex,
                features,
                pass: pi,
                folder: s2EffectFolder(k.effect),
              );
        final ext = switch (stage) {
          FxStage.vertex => 'vert',
          FxStage.compute => 'comp',
          _ => 'frag',
        };
        final base = '${args[1]}/$name/${stage.name}_$i';
        final head = '// $features\n';
        File('$base.a.$ext')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('$head$a');
        if (b == null) {
          File('$base.refused').writeAsStringSync(head);
          refused++;
        } else {
          File('$base.b.$ext').writeAsStringSync('$head$b');
          written++;
        }
      }
    }
  }
  print('$written native, $refused refused');
  vfs.close();
}
