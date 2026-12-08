@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  final dir = gameDir('s2');
  test(
    'every pack parses and every blob splits',
    () {
      final vfs = GameVfs.mount(
        GameInstall.open(dir!, seasons: baseProfiles()),
      );
      // Counts from formats/s2/shaders.md "The packs".
      const counts = {
        'MC2_pc_Shaders_mem.t3fxpack': (86439, 35320),
        'MC2_pc_Shaders02.t3fxpack': (91031, 32669),
        'MC2_pc_Shaders03.t3fxpack': (82351, 27539),
        'MC2_pc_Shaders04.t3fxpack': (85751, 29574),
        'MC2_pc_Shaders05.t3fxpack': (115087, 46186),
      };
      for (final MapEntry(key: name, value: (progs, shaders))
          in counts.entries) {
        final p = FxPack.open(vfs.resolve(name)!.open(), s2ComputeEffects);
        expect(p.programs.length, progs, reason: name);
        expect(p.shaders.length, shaders, reason: name);
        for (var i = 0; i < p.shaders.length; i++) {
          p.shaderBlob(i);
        }
      }
      vfs.close();
    },
    skip: dir == null ? 'no s2 install' : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
