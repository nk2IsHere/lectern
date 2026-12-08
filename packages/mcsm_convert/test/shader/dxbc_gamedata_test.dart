@Tags(['gamedata'])
library;

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  final dir = gameDir('s2');
  test(
    'every vertex, pixel and compute shader of the five packs translates',
    () {
      final vfs = GameVfs.mount(
        GameInstall.open(dir!, seasons: baseProfiles()),
      );
      var geometry = 0, fused = 0;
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
        // Each geometry stage fuses with the vertex stage its programs pair
        // it with: one point, one four-vertex strip.
        for (final prog in pack.programs) {
          for (final pass in prog.passes) {
            if (pass.geometry < 0) continue;
            final vs = pack.shaderBlob(pass.vertex);
            final gs = pack.shaderBlob(pass.geometry);
            final f = fuseVertexGeometry(
              vs.dxbc,
              vs.bindings,
              gs.dxbc,
              gs.bindings,
            );
            expect(f.vertices, 4);
            fused++;
          }
        }
      }
      expect(fused, greaterThan(0));
      // Ten geometry shaders ship (formats/s2/shaders.md "The packs").
      expect(geometry, 10);
      vfs.close();
    },
    skip: dir == null ? 'no s2 install' : false,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
