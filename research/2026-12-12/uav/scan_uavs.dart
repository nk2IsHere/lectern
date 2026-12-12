// Every typed UAV that Minecraft2.exe's shader packs declare, with its effect,
// stage, register, dimension and return type, counted over the distinct
// shader blobs of every program of every quality.
//   dart run research/2026-12-12/uav/scan_uavs.dart <s2 install>
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

const packs = [
  'MC2_pc_Shaders_mem.t3fxpack',
  'MC2_pc_Shaders02.t3fxpack',
  'MC2_pc_Shaders03.t3fxpack',
  'MC2_pc_Shaders04.t3fxpack',
  'MC2_pc_Shaders05.t3fxpack',
];

// D3D10_SB_RESOURCE_RETURN_TYPE, 4 bits a component.
const returnTypes = ['?', 'unorm', 'snorm', 'sint', 'uint', 'float'];

// D3D10_SB_RESOURCE_DIMENSION.
const dims = {
  1: 'buffer',
  2: 'tex1d',
  3: 'tex2d',
  4: 'tex2dms',
  5: 'tex3d',
  6: 'cube',
  7: 'tex1darray',
  8: 'tex2darray',
  9: 'tex2dmsarray',
  10: 'cubearray',
};

void main(List<String> args) {
  final vfs = GameVfs.mount(openGameInstall(args[0]));
  final seen = <String>{};
  final counts = <String, int>{};
  try {
    for (var n = 0; n < packs.length; n++) {
      final f = vfs.resolve(packs[n]);
      if (f == null) continue;
      final pack = FxPack.open(f.open(), s2ComputeEffects);
      for (final p in pack.programs) {
        final name = s2Effects[p.key.effect].name;
        for (final pass in p.passes) {
          for (final i in pass.shaders) {
            if (i < 0 || i >= pack.shaders.length) continue;
            if (!seen.add('${n}_$i')) continue;
            final blob = pack.shaderBlob(i);
            final prog = DxProgram.decode(blob.dxbc);
            for (final ins in prog.instructions) {
              if (ins.op != DxOp.dclUavTyped) continue;
              final ret = ins.extra[0];
              final comps = {
                for (var c = 0; c < 4; c++) returnTypes[(ret >> 4 * c) & 0xf],
              }.join('/');
              final k =
                  '$name ${pack.shaders[i].stage.name} '
                  'u${ins.operands[0].reg} '
                  '${dims[ins.control & 0x1f]} $comps';
              counts[k] = (counts[k] ?? 0) + 1;
            }
          }
        }
      }
    }
  } finally {
    vfs.close();
  }
  for (final k in counts.keys.toList()..sort()) {
    stdout.writeln('${counts[k].toString().padLeft(6)} $k');
  }
}
