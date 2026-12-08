@Tags(['gamedata'])
library;

import 'dart:math';

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  final reg = MetaTypeRegistry.s1;
  late GameVfs vfs;
  setUpAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs = GameVfs.mount(GameInstall.open(dir, seasons: baseProfiles()));
  });
  tearDownAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs.close();
  });
  MetaFile load(String n) => MetaFile.parse(vfs.resolve(n)!.open(), reg);

  test('Jesse skeleton and head mesh decode sensibly', () {
    final skl = SkeletonInfo.fromMeta(load('skM1_jesse.skl'));
    expect(skl.joints.length, 53);
    final grouped = [for (final j in skl.joints) ...j.resourceGroups.keys];
    expect(grouped, isNotEmpty);
    expect(
      grouped.every((k) => k.startsWith('AG_')),
      isTrue,
      reason: '$grouped',
    );
    final m = D3dMesh.fromMeta(load('skM1_jesseMale_head.d3dmesh'));
    final pos = m.attribute(0);
    expect(pos.length, m.vertexCount * 3);
    var minY = double.infinity, maxY = -double.infinity;
    for (var i = 1; i < pos.length; i += 3) {
      minY = min(minY, pos[i]);
      maxY = max(maxY, pos[i]);
    }
    expect(
      minY,
      closeTo(1.506, 0.01),
    ); // head bind pose (docs/formats/visual.md)
    expect(maxY, closeTo(2.008, 0.01));
    final n = m.attribute(2);
    for (var v = 0; v < m.vertexCount; v++) {
      final l = sqrt(
        n[3 * v] * n[3 * v] +
            n[3 * v + 1] * n[3 * v + 1] +
            n[3 * v + 2] * n[3 * v + 2],
      );
      expect(l, closeTo(1.0, 1e-3));
    }
    for (final i in m.indices) {
      expect(i, lessThan(m.vertexCount));
    }
    final blend = m.attributeBytes(4);
    expect(blend.length, m.vertexCount * m.component(4)!.count);
    for (var v = 0; v < m.vertexCount; v++) {
      expect(blend[v * m.component(4)!.count] % 3, 0);
    }
    for (final b in m.bonePalettes.expand((p) => p)) {
      expect(
        skl.indexOf(b),
        isNotNull,
        reason: 'palette bone ${hex64(b)} in skeleton',
      );
    }
  }, skip: dir == null ? 'no s1 install' : false);

  test('treehouse lightmap texture header and mip 0 size', () {
    final t = TextureInfo.fromMeta(
      load('adv_forestTreehouse_meshesA_000.d3dtx'),
    );
    expect((t.width, t.height, t.format, t.type), (684, 1084, 0x40, 17));
    expect(t.topMip().length, ((684 + 3) ~/ 4) * ((1084 + 3) ~/ 4) * 8);
    expect(t.pointSampled, isFalse);
  }, skip: dir == null ? 'no s1 install' : false);

  test('Jesse animations decode; |q| ≈ 1', () {
    var compressed = 0, uncompressed = 0;
    final anims =
        [for (final c in vfs.allCopies()) c.first.name]
            .where(
              (n) => n.toLowerCase().contains('jesse') && n.endsWith('.anm'),
            )
            .toList()
          ..sort();
    for (final n in anims.take(150)) {
      for (final v in AnimationData.fromMeta(load(n)).values) {
        final s = v.skeletal;
        if (s == null) continue;
        v.type == 'CompressedSkeletonPoseKeys' ? compressed++ : uncompressed++;
        final q = s.rotations;
        for (var i = 0; i < q.length; i += 4) {
          expect(
            sqrt(
              q[i] * q[i] +
                  q[i + 1] * q[i + 1] +
                  q[i + 2] * q[i + 2] +
                  q[i + 3] * q[i + 3],
            ),
            closeTo(1, 1e-3),
            reason: n,
          );
        }
      }
    }
    expect(compressed, greaterThan(0));
    expect(uncompressed, greaterThan(0));
  }, skip: dir == null ? 'no s1 install' : false);
}
