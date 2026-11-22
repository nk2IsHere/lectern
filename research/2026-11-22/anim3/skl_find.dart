// Lists the S2 skeletons whose joint symbols start with the given hex symbols, with their joint counts and
// whether they hold the wrists:
//   cd tools/mcsm && dart run ../../research/2026-11-22/anim3/skl_find.dart <s2 install> <hex>…
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]), tolerant: true);
  final want = [
    for (final h in args.skip(1))
      BigInt.parse(h, radix: 16).toSigned(64).toInt(),
  ];
  final wr = crc64OfName('wrist_R');
  for (final c in vfs.allCopies()) {
    final n = c.first.name;
    if (!n.toLowerCase().endsWith('.skl')) continue;
    final f = MetaFile.parse(c.first.open(), MetaTypeRegistry.s2);
    final syms = [
      for (final e
          in ((f.root as MetaObject)['mEntries'] as List).cast<MetaObject>())
        (e['mJointName'] as MetaSymbol).crc,
    ];
    var ok = syms.length >= want.length;
    for (var i = 0; ok && i < want.length; i++) {
      ok = syms[i] == want[i];
    }
    if (ok)
      print(
        '$n joints ${syms.length} wrist_R ${syms.contains(wr)} copies ${c.length}',
      );
  }
  vfs.close();
}
