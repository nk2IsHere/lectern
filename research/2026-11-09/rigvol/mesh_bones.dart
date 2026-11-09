// mesh_bones.dart <s2 install> <name.d3dmesh>…: each mesh's T3MeshData box and
// sphere and its T3MeshBoneEntry list (bone, box, sphere) as JSON.
import 'dart:convert';
import 'dart:io';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  final reg = MetaTypeRegistry.s2;
  final out = <String, Object?>{};
  for (final n in args.skip(1)) {
    final r = vfs.resolve(n);
    if (r == null) {
      out[n] = null;
      continue;
    }
    final f = MetaFile.parse(r.open(), reg);
    final m = MeshS2.fromMeta(f);
    final md = m.data;
    Object? j(Object? v) => switch (v) {
      MetaObject o => {for (final e in o.fields.entries) e.key: j(e.value)},
      List l => [for (final x in l) j(x)],
      MetaSymbol s => BigInt.from(
        s.crc,
      ).toUnsigned(64).toRadixString(16).padLeft(16, '0'),
      _ => v is num || v is String || v is bool || v == null ? v : v.toString(),
    };
    out[n] = {
      'box': j(md['mBoundingBox']),
      'sphere': j(md['mBoundingSphere']),
      'bones': j(md['mBones']),
      'local': j(md['mLocalTransforms']),
      'lods': [
        for (final l in (md['mLODs'] as List).cast<MetaObject>())
          {
            'bones': j(l['mBones']),
            'box': j(l['mBoundingBox']),
            'sphere': j(l['mBoundingSphere']),
          },
      ],
    };
  }
  vfs.close();
  print(const JsonEncoder.withIndent(' ').convert(out));
}
