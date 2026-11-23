import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/meta_fixtures.dart';

void main() {
  test('rig: meshes share one skin; palette-less mesh unskinned', () {
    final a = crc64OfName('a'), b = crc64OfName('b');
    final skl = SkeletonInfo.fromMeta(
      skeletonFile([('root', -1), ('a', 0), ('b', 0)]),
    );
    D3dMesh skinned(int bone) => D3dMesh.fromMeta(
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
    final hat = D3dMesh.fromMeta(
      meshFile(
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
        indices: [0, 1, 2],
        sets: [(0, 1, -1)],
      ),
    );
    final p = readGlb(
      convertD3dMeshRig(skl, [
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
    expect(nodes.map((n) => n['name']), containsAll(['body', 'arm', 'hat']));
    expect(nodes.where((n) => n['skin'] != null), hasLength(2));
    expect(node('hat')['skin'], isNull);
    expect(node('hat')['extras'], {'visible': false});
    expect(node('body')['extras'], {'visible': true});
    // glTF: skinned mesh nodes must be scene roots. Roots = joint root + every mesh
    // node; the rig's name is the scene's.
    final sceneJson = (p.json['scenes'] as List).single as Map;
    expect(sceneJson['name'], 'hero');
    expect(sceneJson['nodes'], [
      0,
      for (final n in ['body', 'arm', 'hat']) nodes.indexOf(node(n)),
    ]);
    final children = {
      for (final n in nodes) ...((n['children'] as List?) ?? const []),
    };
    for (final n in ['body', 'arm', 'hat']) {
      expect(children, isNot(contains(nodes.indexOf(node(n)))));
    }
    expect(jointsOf(p), [
      1,
      1,
      1,
    ]); // body's vertices on joint a of the shared skin
  });
}
