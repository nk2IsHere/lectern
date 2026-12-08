@Tags(['gamedata'])
library;

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

void main() {
  final dir = gameDir('s2');
  final skip = dir == null ? 'no s2 install' : false;
  final reg = MetaTypeRegistry.s2;
  late GameVfs vfs;
  late SymbolNames names;
  setUpAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs = GameVfs.mount(GameInstall.open(dir, seasons: baseProfiles()));
    names = MapSymbolNames(vfs.allCopies().map((c) => c.first.name));
  });
  tearDownAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs.close();
  });
  MetaFile load(String n) => MetaFile.parse(vfs.resolve(n)!.open(), reg);

  test('a Jesse 201 rig converts with one skin over the skeleton', () {
    final skl = SkeletonInfo.fromMeta(load('skM1_jesse201.skl'));
    final glb = convertT3MeshRig(
      skl,
      [
        for (final part in ['head', 'body', 'legs', 'armLeftDefault'])
          T3RigMesh(part, T3Mesh.fromMeta(load('skM1_jesse201_$part.d3dmesh'))),
      ],
      name: 'jesse201',
      names: names,
    );
    final p = readGlb(glb);
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect((p.json['skins'] as List).length, 1);
    final meshes = (p.json['meshes'] as List).cast<Map<String, Object?>>();
    for (final m in meshes) {
      final prim = (m['primitives'] as List).first as Map;
      final attrs = prim['attributes'] as Map;
      expect(attrs.keys, containsAll(['POSITION', 'NORMAL', 'TANGENT']));
      expect(attrs.keys, containsAll(['TEXCOORD_0', 'JOINTS_0', 'WEIGHTS_0']));
    }
    final mat = (p.json['materials'] as List).first as Map;
    final textures = (mat['extras'] as Map)['textures'] as Map;
    expect(textures.keys, contains('Material - Diffuse Texture'));
  }, skip: skip);

  test(
    'a lightmapped scene mesh carries its lightmap UVs and shadow batches',
    () {
      final m = T3Mesh.fromMeta(
        load('adv_orderHallTreasureRoom201_meshesAInterior.d3dmesh'),
      );
      final p = readGlb(convertT3Mesh(m, names: names));
      expect(validateGltf(p.json, p.bin), isEmpty);
      final mesh = (p.json['meshes'] as List).first as Map;
      final extras = mesh['extras'] as Map;
      expect(extras['uvSets'], {'uv0': 0, 'uv5': 1});
      expect(extras['shadowBatches'], isNotEmpty);
      expect((extras['lightmap'] as Map)['mLightmapTexCoordVersion'], 31);
      expect(
        (mesh['primitives'] as List).length,
        m.batches.where((b) => !b.shadow).length,
      );
    },
    skip: skip,
  );

  test('a skinned mesh\'s streams carry each bone entry\'s bind-pose '
      'bounds (the rig self-shadow volume)', () {
    final glb = readGlb(
      withMeshStreams(
        null,
        T3Mesh.fromMeta(load('skM5_reuben201_dragonCostume.d3dmesh')),
      ),
    );
    final streams = (glb.json['meshes'] as List).cast<Map>().firstWhere(
      (m) => (m['name'] as String).endsWith(' streams'),
    );
    final bones = ((streams['extras'] as Map)['boneBounds'] as List)
        .cast<Map>();
    // The costume's body bone holds the 1.92 sphere that sets Reuben's
    // volume in the exe. [ORACLE2 ep201 recap, tag shpig, pass 4]
    expect(bones.map((b) => b['bone']), [
      '65d5ebe568bb61ab',
      '06c7ec4a9b429359',
    ]);
    expect(bones[1]['sphere'], [
      0.00033843517303466797,
      0.7345374822616577,
      0.03790438175201416,
      1.9213249683380127,
    ]);
    expect((bones[1]['box'] as List).length, 6);
  }, skip: skip);

  test('a material\'s blend mode picks its glTF alpha mode, S1\'s mapping', () {
    // The treasure room's armour-stand glow: an alpha-blended material
    // (material_environment_alpha.prop's Material - Blend Mode 1).
    final m = T3Mesh.fromMeta(
      load('obj_glowArmorStandOrderHallTreasureRoom201.d3dmesh'),
    );
    String? alphaMode(int? Function(MetaPropertySet)? mode) {
      final p = readGlb(convertT3Mesh(m, names: names, blendMode: mode));
      return ((p.json['materials'] as List).first as Map)['alphaMode']
          as String?;
    }

    expect(alphaMode(null), isNull);
    expect(alphaMode((_) => 0), 'OPAQUE');
    expect(alphaMode((_) => 1), 'BLEND');
    expect(alphaMode((_) => 3), 'MASK');
    expect(alphaMode((_) => 8), 'BLEND');
  }, skip: skip);
}
