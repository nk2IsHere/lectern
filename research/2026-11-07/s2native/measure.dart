// How distinct S2's shader programs really are, as the base for native
// graphics (docs/memory/goals.md, "One set of shaders for both seasons").
//
// Run from a tree with a resolved workspace:
//   dart --packages=<tree>/.dart_tool/package_config.json measure.dart <s2> <out.json>
//
// Every distinct shader is hashed at three levels: exact (the blob), norm
// (temps renamed by first use; constant buffers, textures and samplers named
// by parameter id) and shape (norm with literals left out). Then: per effect
// how many remain; per feature bit how often flipping it changes the shader;
// for Mesh, how many material bodies stand behind the CRCs at one feature key.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

const packs = [
  'MC2_pc_Shaders_mem.t3fxpack',
  'MC2_pc_Shaders02.t3fxpack',
  'MC2_pc_Shaders03.t3fxpack',
  'MC2_pc_Shaders04.t3fxpack',
  'MC2_pc_Shaders05.t3fxpack',
];

int mix(int h, int v) => (h ^ v) * 0x100000001b3;

/// Declarations carry sizes and counts that follow the code, not its meaning.
bool isDecl(int op) => (op >= 88 && op <= 106) || (op >= 143 && op <= 162);

class Canon {
  Canon(this.exact, this.norm, this.shape, this.length);
  final int exact, norm, shape, length;
}

int bytesHash(Uint8List b) {
  var h = 0xcbf29ce484222325;
  for (final x in b) {
    h = mix(h, x);
  }
  return h;
}

Canon canon(FxShaderBlob blob) {
  final cb = <int, int>{}, tex = <int, int>{}, smp = <int, int>{};
  for (final b in blob.bindings) {
    if (b.size > 0) {
      cb[b.slot] = b.parameter;
    } else {
      tex[b.slot] = b.parameter;
      if (b.samplerSlot != null) smp[b.samplerSlot!] = b.parameter;
    }
  }
  final temps = <int, int>{};
  var norm = 0xcbf29ce484222325, shape = norm, length = 0;

  void operand(DxOperand o) {
    void both(int v) {
      norm = mix(norm, v);
      shape = mix(shape, v);
    }

    both(o.type);
    both(o.components);
    both(o.mask);
    both(o.neg ? 1 : 0);
    both(o.abs ? 1 : 0);
    for (final s in o.swizzle) {
      both(s);
    }
    if (o.isImm) {
      for (final w in o.imm) {
        norm = mix(norm, w);
      }
      return;
    }
    for (var i = 0; i < o.indices.length; i++) {
      final d = o.indices[i];
      var v = d.imm;
      if (i == 0) {
        switch (o.type) {
          case DxReg.temp:
            v = temps.putIfAbsent(v, () => temps.length);
          case DxReg.constantBuffer:
            v = cb[v] ?? 1000 + v;
          case DxReg.resource:
            v = tex[v] ?? 1000 + v;
          case DxReg.sampler:
            v = smp[v] ?? 1000 + v;
        }
      }
      both(v);
      if (d.rel != null) operand(d.rel!);
    }
  }

  for (final ins in DxProgram.decode(blob.dxbc).instructions) {
    if (isDecl(ins.op)) continue;
    length++;
    norm = mix(norm, ins.op);
    shape = mix(shape, ins.op);
    for (final o in ins.operands) {
      operand(o);
    }
  }
  return Canon(bytesHash(blob.dxbc), norm, shape, length);
}

class Effect {
  int programs = 0;
  final crcs = <int>{};
  final exact = <int>{}, norm = <int>{}, shape = <int>{};
  int instructions = 0, largest = 0;
}

class Bit {
  int same = 0, differ = 0;
}

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final vfs = GameVfs.mount(inst);
  final effects = <int, Effect>{};
  // (effect, crc, quality, static, dynamic) → the program's main shader.
  final byKey = <String, Canon>{};
  final distinct = <int, Canon>{};
  try {
    for (final name in packs) {
      final f = vfs.resolve(name);
      if (f == null) continue;
      final pack = FxPack.open(f.open(), s2ComputeEffects);
      final canons = <int, Canon>{};
      Canon of(int i) => canons.putIfAbsent(i, () {
        final c = canon(pack.shaderBlob(i));
        return distinct.putIfAbsent(c.exact, () => c);
      });
      for (final p in pack.programs) {
        final k = p.key;
        final e = effects.putIfAbsent(k.effect, Effect.new);
        e.programs++;
        e.crcs.add(k.materialCrc);
        Canon? main;
        for (final pass in p.passes) {
          for (final i in pass.shaders) {
            if (i < 0 || i >= pack.shaders.length) continue;
            final c = of(i);
            e.exact.add(c.exact);
            e.norm.add(c.norm);
            e.shape.add(c.shape);
            if (pack.shaders[i].stage != FxStage.vertex) main = c;
          }
        }
        if (main != null) {
          byKey['${k.effect}|${k.materialCrc}|${k.quality}|'
              '${k.staticFeatures}|${k.dynamicFeatures}'] = main;
        }
      }
      stderr.writeln('$name: ${distinct.length} distinct so far');
    }
  } finally {
    vfs.close();
  }

  // A feature bit is live when clearing it changes the shader.
  final bits = List.generate(83, (_) => Bit());
  final liveByEffect = <int, Set<int>>{};
  for (final MapEntry(:key, :value) in byKey.entries) {
    final f = key.split('|');
    final st = int.parse(f[3]), dy = int.parse(f[4]);
    for (var b = 0; b < 83; b++) {
      final isStatic = b < 52;
      final word = isStatic ? st : dy;
      final bit = isStatic ? b : b - 52;
      if (word >> bit & 1 == 0) continue;
      final other = isStatic
          ? '${f[0]}|${f[1]}|${f[2]}|${st & ~(1 << bit)}|$dy'
          : '${f[0]}|${f[1]}|${f[2]}|$st|${dy & ~(1 << bit)}';
      final o = byKey[other];
      if (o == null) continue;
      if (o.norm == value.norm) {
        bits[b].same++;
      } else {
        bits[b].differ++;
        (liveByEffect[int.parse(f[0])] ??= {}).add(b);
      }
    }
  }

  // Material bodies: Mesh shaders by feature key, across CRCs.
  final atKey = <String, Map<int, Canon>>{};
  for (final MapEntry(:key, :value) in byKey.entries) {
    final f = key.split('|');
    if (f[0] != '0') continue;
    (atKey['${f[2]}|${f[3]}|${f[4]}'] ??= {})[int.parse(f[1])] = value;
  }
  final keys = atKey.entries.toList()
    ..sort((a, b) => b.value.length.compareTo(a.value.length));
  final bodies = [
    for (final e in keys.take(12))
      {
        'key': e.key,
        'features': () {
          final f = e.key.split('|');
          return s2FeatureNames(int.parse(f[1]), int.parse(f[2]));
        }(),
        'crcs': e.value.length,
        'norm': e.value.values.map((c) => c.norm).toSet().length,
        'shape': e.value.values.map((c) => c.shape).toSet().length,
        'instructions': e.value.values.map((c) => c.length).toSet().length,
      },
  ];

  final out = {
    'distinct': {
      'exact': distinct.length,
      'norm': distinct.values.map((c) => c.norm).toSet().length,
      'shape': distinct.values.map((c) => c.shape).toSet().length,
    },
    'programs': byKey.length,
    'sourceFiles': s2Effects.map((e) => e.file).toSet().length,
    'effects': [
      for (final id in effects.keys.toList()..sort())
        {
          'id': id,
          'name': s2Effects[id].name,
          'file': s2Effects[id].file,
          'kind': s2Effects[id].kind,
          'programs': effects[id]!.programs,
          'crcs': effects[id]!.crcs.length,
          'exact': effects[id]!.exact.length,
          'norm': effects[id]!.norm.length,
          'shape': effects[id]!.shape.length,
          'liveBits': liveByEffect[id]?.length ?? 0,
        },
    ],
    'bits': [
      for (var b = 0; b < 83; b++)
        if (bits[b].same + bits[b].differ > 0)
          {
            'bit': b,
            'name': s2Features[b].define,
            'same': bits[b].same,
            'differ': bits[b].differ,
          },
    ],
    'meshBodies': bodies,
    'meshFeatureKeys': atKey.length,
  };
  File(args[1]).writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert(out),
  );
}
