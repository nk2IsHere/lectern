// Prints an S2 clip's CSPK2 key headers for one bone (time, channel, delta
// or absolute, the component order) and the decoded keys:
//   cd tools/mcsm && dart run ../../research/2026-11-22/anim2/cspk2_headers.dart \
//       <s2 install> <clip.anm> <bone symbol hex>
import 'dart:io';
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]), tolerant: true);
  final clip = AnimationData.fromMeta(
    MetaFile.parse(vfs.resolve(args[1])!.open(), MetaTypeRegistry.s2),
  );
  vfs.close();
  for (final v in clip.values) {
    final t = v.tracks;
    if (t == null) continue;
    final blob = v.raw as Uint8List;
    final d = ByteData.sublistView(blob);
    final nb = d.getUint16(0x4c, Endian.little);
    final sds = d.getUint32(0x50, Endian.little);
    final bones0 = 0x60 + sds, keys0 = bones0 + 8 * nb;
    final want = int.parse(args[2], radix: 16);
    final b = t.bones.indexOf(want);
    stdout.writeln(
      'bones $nb, wanted at $b, flags 0x${v.flags.toRadixString(16)}, time scale ${d.getFloat32(0x48, Endian.little)}',
    );
    var i = 0;
    for (var o = keys0; o < blob.length; o += 4, i++) {
      final w = d.getUint32(o, Endian.little);
      if ((w >> 16 & 0xfff) != b) continue;
      stdout.writeln(
        '  header $i: time ${(w & 0xffff)} ${w & 0x40000000 != 0 ? 'rot' : 'trans'} ${w & 0x80000000 != 0 ? 'delta' : 'abs'} sel ${w >> 28 & 3}',
      );
    }
    final r = t.rotations[b];
    if (r != null) stdout.writeln('  rotation keys ${r.times} ${r.values}');
  }
}
