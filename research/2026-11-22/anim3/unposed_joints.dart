// For every S2 prop with a Skeleton File and a D3D Mesh List, the skeleton's joints that no mesh of the list
// names (in its LODs' bone lists), whose mirror joint no mesh names, and that have no such descendant: the joints Minecraft2.exe leaves out of the
// agent's run-time skeleton, so no clip poses them. Groups props by skeleton and dropped set:
//   cd tools/mcsm && dart run ../../research/2026-11-22/anim3/unposed_joints.dart <s2 install> <props json dir>
// (<props json dir>: `mcsm json <s2> --glob="*.prop" --out=<dir>`'s json/prop folder.)
import 'dart:convert';
import 'dart:io';

import 'package:telltale/telltale.dart';

const _names = [
  'root',
  'pelvis',
  'leg_L',
  'knee_L',
  'ankle_L',
  'heel_L',
  'leg_R',
  'knee_R',
  'ankle_R',
  'heel_R', //
  'spine1',
  'spine2',
  'spine3',
  'spine4',
  'shoulder_L',
  'arm_L',
  'elbow_L',
  'wrist_L',
  'shoulder_R',
  'arm_R',
  'elbow_R',
  'wrist_R',
  'neck',
  'neck2',
  'head',
  'jaw',
  'eye_L',
  'eye_R',
  'eyepivot_L',
  'eyepivot_R',
  'eyelidUpper_L',
  'eyelidUpper_R',
  'eyelidLower_L',
  'eyelidLower_R',
  'brow_L',
  'brow_R',
];

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]), tolerant: true);
  final names = {for (final n in _names) crc64OfName(n): n};
  final meshBones = <String, Set<int>?>{};
  Set<int>? bonesOf(String mesh) => meshBones.putIfAbsent(mesh, () {
    final c = vfs.resolve(mesh);
    if (c == null) return null;
    try {
      return T3Mesh.fromMeta(
        MetaFile.parse(c.open(), MetaTypeRegistry.s2),
      ).bones.toSet();
    } on Object {
      return null;
    }
  });
  final groups = <String, List<String>>{};
  for (final f in Directory(args[1]).listSync().whereType<File>()) {
    final root = (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;
    String? skl;
    List<String>? meshes;
    for (final p in (root['props'] as List).cast<Map>()) {
      final k = (p['key'] as Map)['name'];
      if (k == 'Skeleton File') skl = (p['value'] as Map)['file'] as String?;
      if (k == 'D3D Mesh List') {
        meshes = [
          for (final m in (p['value'] as List).cast<Map>())
            if (m['file'] case final String f) f,
        ];
      }
    }
    if (skl == null || meshes == null || vfs.resolve(skl) == null) continue;
    final sk = SkeletonInfo.fromMeta(
      MetaFile.parse(vfs.resolve(skl)!.open(), MetaTypeRegistry.s2),
    );
    final named = <int>{};
    var missingMesh = 0;
    for (final m in meshes) {
      final b = bonesOf(m);
      if (b == null) {
        missingMesh++;
        continue;
      }
      named.addAll(b);
    }
    final keep = List.filled(sk.joints.length, false);
    void up(int j) {
      for (var k = j; k >= 0 && !keep[k]; k = sk.joints[k].parentIndex) {
        keep[k] = true;
      }
    }

    for (var j = 0; j < sk.joints.length; j++) {
      if (!named.contains(sk.joints[j].name)) continue;
      up(j);
      up(sk.joints[j].mirrorBoneIndex);
    }
    final dropped = [
      for (var j = 0; j < sk.joints.length; j++)
        if (!keep[j]) names[sk.joints[j].name] ?? '$j',
    ];
    final key =
        '$skl (${sk.joints.length}) drops ${dropped.join(',')}${missingMesh > 0 ? ' [$missingMesh meshes missing]' : ''}';
    groups
        .putIfAbsent(key, () => [])
        .add(f.uri.pathSegments.last.replaceAll('.json', ''));
  }
  for (final k in groups.keys.toList()..sort()) {
    print('$k <- ${groups[k]!.length} props: ${groups[k]!.take(4).join(' ')}');
  }
  vfs.close();
}
