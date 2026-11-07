// N0 of the native-graphics design: every material's own instructions, by
// taint. Values read from the material's textures and buffers are material,
// from lights, Enlighten, HBAO and the camera framework; an instruction whose
// inputs are material and interpolants only is the material's own. Bodies are
// clustered by their instruction stream with registers erased.
//   dart --packages=… surfaces.dart <s2> <out.json>
import 'dart:convert';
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
const m = 1, f = 2;

String hex(int crc) =>
    BigInt.from(crc).toUnsigned(64).toRadixString(16).padLeft(16, '0');

bool isDecl(int op) => (op >= 88 && op <= 106) || (op >= 143 && op <= 162);

class Surface {
  Surface(this.ops, this.signature, this.inputs, this.samples);
  final int ops, samples, inputs;
  final String signature;
}

Surface surface(FxShaderBlob blob) {
  final cb = <int, int>{}, tex = <int, int>{};
  for (final b in blob.bindings) {
    final name = s2Parameters[b.parameter].name;
    final mat = name.startsWith('BufferMaterial') ||
        name.startsWith('Sampler_sMaterialInput');
    (b.size > 0 ? cb : tex)[b.slot] = mat ? m : f;
  }
  final temps = <int, List<int>>{};
  final order = <int, int>{};
  final out = StringBuffer();
  var ops = 0, samples = 0;

  int read(DxOperand o, List<String> sig) {
    if (o.isImm) {
      sig.add('#${o.imm.join(',')}');
      return 0;
    }
    final sw = o.swizzle.join();
    switch (o.type) {
      case DxReg.temp:
        final t = temps[o.reg] ?? const [0, 0, 0, 0];
        var r = 0;
        for (final c in o.swizzle) {
          r |= t[c & 3];
        }
        sig.add('t$sw${o.neg ? '-' : ''}');
        return r;
      case DxReg.input:
        sig.add('v${o.reg}.$sw');
        return 0;
      case DxReg.constantBuffer:
        final k = cb[o.reg] ?? f;
        final at = o.indices.length > 1 ? o.indices[1].imm : 0;
        sig.add(k == m ? 'c$at.$sw' : 'F');
        return k;
      case DxReg.resource:
        final k = tex[o.reg] ?? f;
        final n = order.putIfAbsent(o.reg, () => order.length);
        sig.add(k == m ? 'tex$n' : 'F');
        return k;
      case DxReg.sampler:
        return 0;
      default:
        sig.add('o${o.type}');
        return f;
    }
  }

  for (final ins in DxProgram.decode(blob.dxbc).instructions) {
    if (isDecl(ins.op) || ins.operands.isEmpty) continue;
    final dst = ins.operands.first;
    final sig = <String>[];
    var t = 0;
    for (final o in ins.operands.skip(1)) {
      t |= read(o, sig);
    }
    if (dst.type == DxReg.temp) {
      final cur = [...(temps[dst.reg] ?? const [0, 0, 0, 0])];
      for (var c = 0; c < 4; c++) {
        if (dst.mask >> c & 1 != 0) cur[c] = t;
      }
      temps[dst.reg] = cur;
    }
    if (t == m) {
      ops++;
      if (ins.op >= 69 && ins.op <= 74) samples++;
      out.write('${ins.op}:${dst.mask}(${sig.join(' ')});');
    }
  }
  return Surface(ops, out.toString(), order.length, samples);
}

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  // Per CRC its smallest pixel shader at quality 0.
  final best = <int, ({int size, Surface s})>{};
  try {
    for (final name in packs) {
      final file = vfs.resolve(name);
      if (file == null) continue;
      final pack = FxPack.open(file.open(), s2ComputeEffects);
      final small = <int, int>{};
      for (final p in pack.programs) {
        final k = p.key;
        if (k.effect != 0 || k.quality != 0) continue;
        final i = p.passes.first.pixel;
        if (i < 0) continue;
        final at = small[k.materialCrc];
        if (at == null || pack.shaders[i].size < pack.shaders[at].size) {
          small[k.materialCrc] = i;
        }
      }
      for (final MapEntry(key: crc, value: i) in small.entries) {
        final size = pack.shaders[i].size;
        if ((best[crc]?.size ?? 1 << 60) <= size) continue;
        best[crc] = (size: size, s: surface(pack.shaderBlob(i)));
      }
      stderr.writeln('$name: ${best.length} CRCs');
    }
  } finally {
    vfs.close();
  }
  final clusters = <String, List<int>>{};
  for (final MapEntry(:key, :value) in best.entries) {
    (clusters[value.s.signature] ??= []).add(key);
  }
  final list = clusters.entries.toList()
    ..sort((a, b) => b.value.length.compareTo(a.value.length));
  File(args[1]).writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert({
      'crcs': best.length,
      'clusters': list.length,
      'perCrc': {
        for (final MapEntry(:key, :value) in best.entries)
          hex(key): {
            'ops': value.s.ops,
            'samples': value.s.samples,
            'inputs': value.s.inputs,
          },
      },
      'bodies': [
        for (final e in list)
          {
            'crcs': [
              for (final c in e.value)
                hex(c),
            ],
            'ops': best[e.value.first]!.s.ops,
            'samples': best[e.value.first]!.s.samples,
            'signature': e.key,
          },
      ],
    }),
  );
}
