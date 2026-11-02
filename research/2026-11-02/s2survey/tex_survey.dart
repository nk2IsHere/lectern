// S2 survey probe: reads the T3Texture (mVersion 9) header of every winning
// S2 .d3dtx by hand (docs/formats/visual.md "T3Texture" S2 layout) and counts
// surface formats, types, gamma, layouts, depth/array sizes, sizes.
// dart --packages=<worktree>/.dart_tool/package_config.json tex_survey.dart <install> [--glob=substr]
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

class R {
  R(this.b, this.p);
  final ByteData b;
  int p;
  int u32() => b.getUint32((p += 4) - 4, Endian.little);
  int i32() => b.getInt32((p += 4) - 4, Endian.little);
  double f32() => b.getFloat32((p += 4) - 4, Endian.little);
  int u8() => b.getUint8(p++);
  String str() {
    final n = u32();
    final s = String.fromCharCodes(b.buffer.asUint8List(b.offsetInBytes + p, n));
    p += n;
    return s;
  }
}

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final glob = args
      .firstWhere((a) => a.startsWith('--glob='), orElse: () => '--glob=')
      .substring(7);
  final vfs = GameVfs.mount(inst, tolerant: true);
  final count = <String, int>{};
  void inc(String k) => count[k] = (count[k] ?? 0) + 1;
  var n = 0, fail = 0;
  var bytes = 0;
  final fmtBytes = <String, int>{};
  for (final copies in vfs.allCopies()) {
    final c = copies.first;
    if (!c.name.toLowerCase().endsWith('.d3dtx')) continue;
    if (glob.isNotEmpty && !c.name.toLowerCase().contains(glob)) continue;
    final src = c.open();
    try {
      final all = src.read(0, src.length);
      final bd = ByteData.sublistView(all);
      final r = R(bd, 0);
      final magic = r.u32();
      r.u32();
      r.u32();
      r.u32();
      final nc = r.u32();
      final vcrcs = <String>[];
      for (var i = 0; i < nc; i++) {
        r.p += 8;
        vcrcs.add(r.u32().toRadixString(16));
      }
      inc('magic ${magic.toRadixString(16)}');
      final ver = r.i32();
      inc('mVersion $ver');
      if (ver != 9) {
        fail++;
        continue;
      }
      r.u32();
      final sampler = r.u32();
      r.u32();
      final platform = r.i32();
      r.u32();
      r.str();
      r.u32();
      r.str();
      r.f32();
      r.u8();
      final mips = r.u32(), w = r.u32(), h = r.u32(), d = r.u32(), arr = r.u32();
      final fmt = r.i32(), layout = r.i32(), gamma = r.i32(), ms = r.i32();
      final usage = r.i32(), type = r.i32();
      final fk = 'fmt 0x${fmt.toRadixString(16).padLeft(2, '0')}';
      inc(fk);
      inc('layout $layout');
      inc('gamma $gamma');
      inc('type $type');
      inc('platform $platform');
      if (ms != 0) inc('multisample $ms');
      if (usage != 0) inc('usage $usage');
      if (d > 1) inc('depth>1');
      if (arr > 1) inc('array $arr');
      inc('wrap ${sampler & 0xff}');
      if (w > 2048 || h > 2048) inc('>2048');
      if (w * h >= 1024 * 1024) inc('>=1Mpx');
      inc('mips ${mips > 1 ? ">1" : "1"}');
      if (![0x0a, 0x40, 0x42].contains(fmt) || [35, 36, 23, 8, 3].contains(type) || layout == 1 || layout == 2 || d > 1 || arr == 2 || w > 2048 || h > 2048) {
        print('  odd ${c.name} fmt 0x${fmt.toRadixString(16)} type $type layout $layout ${w}x${h}x$d arr $arr mips $mips');
      }
      bytes += src.length;
      fmtBytes[fk] = (fmtBytes[fk] ?? 0) + src.length;
      n++;
    } catch (e) {
      fail++;
      inc('error ${e.runtimeType}');
    } finally {
      src.close();
    }
  }
  print('textures $n failed $fail total ${(bytes / 1e6).toStringAsFixed(0)} MB');
  final keys = count.keys.toList()..sort();
  for (final k in keys) {
    print('  $k: ${count[k]}');
  }
  for (final e in fmtBytes.entries) {
    print('  bytes ${e.key}: ${(e.value / 1e6).toStringAsFixed(0)} MB');
  }
  vfs.close();
}
