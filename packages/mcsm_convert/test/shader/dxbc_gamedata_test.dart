@Tags(['gamedata'])
library;

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  final dir = gameDir('s2');
  test(
    'every vertex, pixel and compute shader of the five packs translates',
    () {
      final vfs = GameVfs.mount(GameInstall.open(dir!));
      var geometry = 0;
      for (final p in ['_mem', '02', '03', '04', '05']) {
        final pack = FxPack.open(
          vfs.resolve('MC2_pc_Shaders$p.t3fxpack')!.open(),
          s2ComputeEffects,
        );
        for (var i = 0; i < pack.shaders.length; i++) {
          if (pack.shaders[i].stage == FxStage.geometry) {
            geometry++;
            continue;
          }
          final b = pack.shaderBlob(i);
          translateDxbc(b.dxbc, b.bindings);
        }
      }
      // Ten geometry shaders ship (formats/s2/shaders.md "The packs").
      expect(geometry, 10);
      vfs.close();
    },
    skip: dir == null ? 'no s2 install' : false,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
