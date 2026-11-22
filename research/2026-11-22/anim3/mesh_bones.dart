// For the S2 meshes whose names contain the filter, which of a skeleton's joints their LODs' bone lists name:
//   cd tools/mcsm && dart run ../../research/2026-11-22/anim3/mesh_bones.dart <s2 install> <skeleton.skl> <filter>
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]), tolerant: true);
  final sk = SkeletonInfo.fromMeta(
    MetaFile.parse(vfs.resolve(args[1])!.open(), MetaTypeRegistry.s2),
  );
  final names = [
    for (final c in vfs.allCopies())
      if (c.first.name.toLowerCase().endsWith('.d3dmesh') &&
          c.first.name.toLowerCase().contains(args[2].toLowerCase()))
        c.first.name,
  ]..sort();
  for (final n in names) {
    final T3Mesh m;
    try {
      m = T3Mesh.fromMeta(
        MetaFile.parse(vfs.resolve(n)!.open(), MetaTypeRegistry.s2),
      );
    } on Object {
      continue;
    }
    final used = m.bones.map(sk.indexOf).toSet();
    final missing = [
      for (var j = 0; j < sk.joints.length; j++)
        if (!used.contains(j)) j,
    ];
    print('$n bones ${m.bones.length} unnamed by it: $missing');
  }
  vfs.close();
}
