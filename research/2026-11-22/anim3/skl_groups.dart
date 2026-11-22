// For every S2 skeleton, the joints in a group whose name matches the filter, and whether each is a wrist:
//   cd tools/mcsm && dart run ../../research/2026-11-22/anim3/skl_groups.dart <s2 install> <group substring>
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]), tolerant: true);
  final wrists = {
    crc64OfName('wrist_R'): 'wrist_R',
    crc64OfName('wrist_L'): 'wrist_L',
  };
  final names = [
    for (final c in vfs.allCopies())
      if (c.first.name.toLowerCase().endsWith('.skl')) c.first.name,
  ]..sort();
  for (final n in names) {
    final f = MetaFile.parse(vfs.resolve(n)!.open(), MetaTypeRegistry.s2);
    final hits = <String>[];
    var wristCount = 0;
    for (final e
        in ((f.root as MetaObject)['mEntries'] as List).cast<MetaObject>()) {
      final crc = (e['mJointName'] as MetaSymbol).crc;
      if (wrists.containsKey(crc)) wristCount++;
      final g = [
        for (final (k, v) in (e['mResourceGroupMembership'] as MetaMap).entries)
          if ((k as String).contains(args[1])) '$k:$v',
      ];
      if (g.isNotEmpty)
        hits.add('${wrists[crc] ?? crc.toRadixString(16)}(${g.join(',')})');
    }
    print('$n wrists $wristCount ${hits.join(' ')}');
  }
  vfs.close();
}
