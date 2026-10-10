import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/meta_fixtures.dart';

void main() {
  test('rig: meshes share one skin; palette-less mesh unskinned', () {
    final a = crc64OfName('a'), b = crc64OfName('b');
    final skl = SkeletonInfo.fromMeta(
      skeletonFile([('root', -1), ('a', 0), ('b', 0)]),
    );
    MeshS1 skinned(int bone) => MeshS1.fromMeta(
      meshFile(
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
        indices: [0, 1, 2],
        sets: [(0, 1, 0)],
        palettes: [
          [bone],
        ],
        blend: [0, 0, 0],
      ),
    );
    final hat = MeshS1.fromMeta(
      meshFile(
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
        indices: [0, 1, 2],
        sets: [(0, 1, -1)],
      ),
    );
    final p = readGlb(
      convertRigS1(skl, [
        RigMesh('body', skinned(a)),
        RigMesh('arm', skinned(b)),
        RigMesh('hat', hat, visible: false),
      ], name: 'hero'),
    );
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect((p.json['skins'] as List), hasLength(1));
    expect(((p.json['skins'] as List).single as Map)['joints'], hasLength(3));
    final nodes = (p.json['nodes'] as List).cast<Map>();
    Map node(String n) => nodes.firstWhere((x) => x['name'] == n);
    expect(
      nodes.map((n) => n['name']),
      containsAll(['hero', 'body', 'arm', 'hat']),
    );
    expect(nodes.where((n) => n['skin'] != null), hasLength(2));
    expect(node('hat')['skin'], isNull);
    expect(node('hat')['extras'], {'visible': false});
    expect(node('body')['extras'], {'visible': true});
    // The rig root holds the joint tree and every mesh node.
    final scene = ((p.json['scenes'] as List).single as Map)['nodes'] as List;
    expect(scene, [nodes.indexOf(node('hero'))]);
    expect(
      (node('hero')['children'] as List).length,
      4, // joint root + 3 mesh nodes
    );
    expect(jointsOf(p), [
      1,
      1,
      1,
    ]); // body's vertices on joint a of the shared skin
  });
}
