// Prints a skeleton's per-joint constraints (mConstraints: bone type, hinge
// axis, axis ranges), flags and resource groups:
//   cd tools/mcsm && dart run ../../research/2026-11-22/anim3/skl_constraints.dart \
//       <s2 install> <skeleton.skl>
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]), tolerant: true);
  final f = MetaFile.parse(vfs.resolve(args[1])!.open(), MetaTypeRegistry.s2);
  vfs.close();
  final names = <int, String>{};
  for (final n in args.skip(2)) {
    names[crc64OfName(n)] = n;
  }
  var i = 0;
  for (final e
      in ((f.root as MetaObject)['mEntries'] as List).cast<MetaObject>()) {
    final c = e['mConstraints'] as MetaObject;
    final crc = (e['mJointName'] as MetaSymbol).crc;
    print(
      '$i ${names[crc] ?? crc.toRadixString(16)} parent ${e['mParentIndex']} '
      'type ${c['mBoneType']} hinge ${c['mHingeAxis']} range '
      '${[
        for (final r in (c['mAxisRange'] as List).cast<MetaObject>()) [r['min'] ?? r['mMin'], r['max'] ?? r['mMax']],
      ]} '
      'flags ${e['mFlags']} groups '
      '${{for (final (k, v) in (e['mResourceGroupMembership'] as MetaMap).entries) k: v}} '
      'q ${e['mLocalQuat']}',
    );
    i++;
  }
}
