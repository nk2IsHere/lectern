@Tags(['gamedata'])
library;

import 'dart:math';

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  final dir = gameDir('s2');
  final skip = dir == null ? 'no s2 install' : false;
  final reg = MetaTypeRegistry.s2;
  late GameVfs all, ep201;
  setUpAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    final inst = GameInstall.open(dir, seasons: baseProfiles());
    all = GameVfs.mount(inst);
    // Ep201's own copies win in its scenes (later episodes re-bake meshes).
    ep201 = GameVfs.mount(
      inst,
      enabledSets: {
        for (final s in all.sets)
          if (s.enableMode.name == 'constant' || s.setName == 'Minecraft201')
            s.setName,
      },
      includeUnregistered: false,
    );
  });
  tearDownAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    all.close();
    ep201.close();
  });
  (MetaFile, List<int>) load(GameVfs vfs, String n) {
    final src = vfs.resolve(n)!.open();
    return (MetaFile.parse(src, reg), src.read(0, src.length));
  }

  test('S2 textures and meshes write back byte for byte', () {
    for (final n in [
      'adv_orderHallTreasureRoom201_lm_atlas00_hq.d3dtx',
      'tetrahedral_lookup.d3dtx',
      'skM1_jesse201_head.d3dmesh',
      // mVersion 46 with the second T3MeshLOD version.
      'obj_logoMinecraftSMJapan201.d3dmesh',
    ]) {
      final (f, bytes) = load(all, n);
      expect(f.toBytes(), bytes, reason: n);
    }
  }, skip: skip);

  test('texture layouts: an atlas array, a cube, a volume', () {
    final atlas = TextureInfo.fromMeta(
      load(ep201, 'adv_orderHallTreasureRoom201_lm_atlas00_hq.d3dtx').$1,
    );
    expect(atlas.version, 9);
    expect(atlas.layout, TextureLayout.array);
    expect(atlas.layers, 3);
    expect(atlas.format, 0x42);
    final blocks = ((atlas.width + 3) ~/ 4) * ((atlas.height + 3) ~/ 4) * 16;
    for (var l = 0; l < 3; l++) {
      expect(atlas.mip(0, layer: l).length, blocks);
    }
    final cube = TextureInfo.fromMeta(load(all, 'tetrahedral_lookup.d3dtx').$1);
    expect(cube.layout, TextureLayout.cube);
    expect(cube.layers, 6);
    expect(cube.mip(0, layer: 5).length, 128 * 128 * 8);
    final volume = TextureInfo.fromMeta(
      load(all, 'adv_beaconTownRebuilt_sv_mq.d3dtx').$1,
    );
    expect(volume.layout, TextureLayout.volume);
    expect(volume.layers, volume.depth);
    expect(
      volume.mip(0, layer: volume.depth - 1).length,
      volume.width * volume.height * 4,
    );
  }, skip: skip);

  test('Jesse 201 head: skinned, unit normals, palette indices', () {
    final skl = SkeletonInfo.fromMeta(load(all, 'skM1_jesse201.skl').$1);
    final m = T3Mesh.fromMeta(load(all, 'skM1_jesse201_head.d3dmesh').$1);
    expect(m.skinned, isTrue);
    final pos = m.decode(m.attribute(T3VertexSemantic.position)!);
    var minY = double.infinity, maxY = -double.infinity;
    for (var i = 1; i < pos.length; i += 3) {
      minY = min(minY, pos[i]);
      maxY = max(maxY, pos[i]);
    }
    // The head's bind pose, as its T3MeshData bounding box says.
    expect(minY, closeTo(1.512, 0.01));
    expect(maxY, closeTo(2.016, 0.01));
    final n = m.decode(m.attribute(T3VertexSemantic.normal)!);
    for (var v = 0; v < m.vertexCount; v++) {
      final l = sqrt(
        n[4 * v] * n[4 * v] +
            n[4 * v + 1] * n[4 * v + 1] +
            n[4 * v + 2] * n[4 * v + 2],
      );
      expect(l, closeTo(1.0, 0.02));
    }
    final idx = m.bytes(m.attribute(T3VertexSemantic.blendIndex)!);
    final w = m.decode(m.attribute(T3VertexSemantic.blendWeight)!);
    for (var v = 0; v < m.vertexCount; v++) {
      for (var k = 0; k < 4; k++) {
        if (w[4 * v + k] > 0) expect(idx[4 * v + k], lessThan(m.bones.length));
      }
    }
    for (final b in m.bones) {
      expect(skl.indexOf(b), isNotNull);
    }
    expect(m.uvTransform(0), isNotNull);
    expect(m.materials.first.textures, isNotEmpty);
  }, skip: skip);

  test('the treasure room interior: Ep201 copy, lightmap UVs in [0, 1]', () {
    final m = T3Mesh.fromMeta(
      load(ep201, 'adv_orderHallTreasureRoom201_meshesAInterior.d3dmesh').$1,
    );
    expect(m.skinned, isFalse);
    final lm = m.attribute(T3VertexSemantic.texCoord, 5)!;
    expect(lm.format, T3VertexFormat.sn16x2);
    expect(m.uvTransform(5), isNull);
    final uv = m.decode(lm);
    expect(uv.reduce(min), greaterThanOrEqualTo(0));
    expect(uv.reduce(max), lessThanOrEqualTo(1));
    expect(m.batches.where((b) => b.shadow), isNotEmpty);
  }, skip: skip);
}
