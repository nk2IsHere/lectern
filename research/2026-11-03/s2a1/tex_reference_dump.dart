// S2a probe: for the named S2 textures, writes every layer and mip as the
// stored bytes (`<stem>.l<k>.m<j>.f<format>.<w>x<h>.raw`) and as our decode
// (`<stem>.l<k>.m<j>.ours.rgba`, RGBA8), so tex_reference_check.py can
// decode the stored bytes with a reference decoder and compare.
// dart --packages=<worktree>/.dart_tool/package_config.json tex_reference_dump.dart <install> <out dir> <name.d3dtx>...
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final out = Directory(args[1])..createSync(recursive: true);
  final vfs = GameVfs.mount(inst, tolerant: true);
  final reg = MetaTypeRegistry.of(inst.profile);
  for (final n in args.skip(2)) {
    final c = vfs.resolve(n) ?? (throw StateError('no $n'));
    final t = TextureInfo.fromMeta(MetaFile.parse(c.open(), reg));
    final stem = n.substring(0, n.lastIndexOf('.'));
    for (var l = 0; l < t.layers; l++) {
      for (var k = 0; k < t.mipCount && t.hasMip(k); k++) {
        final (w, h) = t.mipSize(k);
        final stored = t.mip(k, layer: l);
        final base = '${out.path}/$stem.l$l.m$k';
        File('$base.f${t.format}.${w}x$h.raw').writeAsBytesSync(stored);
        File(
          '$base.ours.rgba',
        ).writeAsBytesSync(decodeTextureLevel(t, stored, w, h));
      }
    }
    print(
      '$n ${t.layout.name} ${t.layers} layers ${t.mipCount} mips fmt 0x${t.format.toRadixString(16)}',
    );
  }
  vfs.close();
}
