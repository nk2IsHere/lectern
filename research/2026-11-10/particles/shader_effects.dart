// Each shader index of the _mem pack with the effects whose programs use it,
// for naming an oracle capture's draws by effect (with
// data/evidence/s2r/mem_checksums.json):
//   dart --packages=.dart_tool/package_config.json \
//     research/2026-11-10/particles/shader_effects.dart <s2> > effects.txt
import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  final f = vfs.resolve('MC2_pc_Shaders_mem.t3fxpack')!;
  final pack = FxPack.open(f.open(), s2ComputeEffects);
  final by = <int, Set<String>>{};
  for (final p in pack.programs) {
    for (final s in p.passes) {
      for (final i in s.shaders) {
        (by[i] ??= {}).add(s2EffectNames[p.key.effect] ?? 'e${p.key.effect}');
      }
    }
  }
  for (final e in by.entries) {
    stdout.writeln('${e.key} ${e.value.join(',')}');
  }
}
