// How much of a Mesh pixel shader is the material and how much the shared
// lighting: at one feature key, each material's opcode stream against the
// key's most common body (longest common subsequence). Run as measure.dart.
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

bool isDecl(int op) => (op >= 88 && op <= 106) || (op >= 143 && op <= 162);

class Body {
  Body(this.ops, this.samples, this.params);
  final Uint16List ops;
  final int samples, params;
}

Body body(FxShaderBlob b) {
  final ops = <int>[];
  var samples = 0;
  for (final i in DxProgram.decode(b.dxbc).instructions) {
    if (isDecl(i.op)) continue;
    ops.add(i.op);
    if (i.op >= 69 && i.op <= 74) samples++;
  }
  return Body(Uint16List.fromList(ops), samples, b.bindings.length);
}

int lcs(Uint16List a, Uint16List b) {
  var prev = Uint16List(b.length + 1), cur = Uint16List(b.length + 1);
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      cur[j] = a[i - 1] == b[j - 1]
          ? prev[j - 1] + 1
          : (prev[j] > cur[j - 1] ? prev[j] : cur[j - 1]);
    }
    final t = prev;
    prev = cur;
    cur = t;
  }
  return prev[b.length];
}

int pct(List<int> s, double q) => s[((s.length - 1) * q).round()];

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  final atKey = <String, Map<int, Body>>{};
  try {
    for (final name in packs) {
      final f = vfs.resolve(name);
      if (f == null) continue;
      final pack = FxPack.open(f.open(), s2ComputeEffects);
      final bodies = <int, Body>{};
      for (final p in pack.programs) {
        final k = p.key;
        if (k.effect != 0 || k.quality != 0) continue;
        for (final pass in p.passes) {
          final i = pass.pixel;
          if (i < 0 || i >= pack.shaders.length) continue;
          (atKey['${k.staticFeatures}|${k.dynamicFeatures}'] ??= {})[k
              .materialCrc] = bodies.putIfAbsent(
            i,
            () => body(pack.shaderBlob(i)),
          );
        }
      }
      stderr.writeln('$name done');
    }
  } finally {
    vfs.close();
  }
  final wide = atKey.entries.where((e) => e.value.length >= 250).toList();
  int median(Map<int, Body> m) =>
      (m.values.map((b) => b.ops.length).toList()..sort())[m.length ~/ 2];
  wide.sort((a, b) => median(a.value).compareTo(median(b.value)));
  final picks = [wide.first, wide[wide.length ~/ 2], wide.last];
  final out = <Object>[];
  for (final e in picks) {
    final f = e.key.split('|');
    final names = s2FeatureNames(int.parse(f[0]), int.parse(f[1]));
    final all = e.value.values.toList()
      ..sort((a, b) => a.ops.length.compareTo(b.ops.length));
    final lengths = [for (final b in all) b.ops.length];
    final ref = all[all.length ~/ 2];
    final own = <int>[], share = <int>[];
    for (final b in all) {
      final c = lcs(b.ops, ref.ops);
      own.add(b.ops.length - c);
      share.add(100 * c ~/ (b.ops.isEmpty ? 1 : b.ops.length));
    }
    own.sort();
    share.sort();
    final samples = [for (final b in all) b.samples]..sort();
    out.add({
      'features': names,
      'crcs': all.length,
      'length': {
        'min': lengths.first,
        'p50': pct(lengths, .5),
        'p90': pct(lengths, .9),
        'max': lengths.last,
      },
      'ownInstructions': {
        'p10': pct(own, .1),
        'p50': pct(own, .5),
        'p90': pct(own, .9),
        'max': own.last,
      },
      'sharedPercent': {
        'p10': pct(share, .1),
        'p50': pct(share, .5),
        'p90': pct(share, .9),
      },
      'samples': {
        'p50': pct(samples, .5),
        'p90': pct(samples, .9),
        'max': samples.last,
      },
    });
  }
  File(args[1]).writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert({
      'keysWith250': wide.length,
      'picks': out,
    }),
  );
}
