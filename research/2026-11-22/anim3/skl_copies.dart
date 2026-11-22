// Every copy of the named S2 skeletons across the archives: archive, joint count, wrist_R present:
//   cd tools/mcsm && dart run ../../research/2026-11-22/anim3/skl_copies.dart <s2 install> <skeleton.skl>…
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]), tolerant: true);
  final wr = crc64OfName('wrist_R');
  for (final n in args.skip(1)) {
    for (final c in vfs.copies(n)) {
      final f = MetaFile.parse(c.open(), MetaTypeRegistry.s2);
      final syms = [
        for (final e
            in ((f.root as MetaObject)['mEntries'] as List).cast<MetaObject>())
          (e['mJointName'] as MetaSymbol).crc,
      ];
      print(
        '$n ${c.mount.fileName} joints ${syms.length} wrist_R ${syms.contains(wr)}',
      );
    }
  }
  vfs.close();
}
