@Tags(['gamedata'])
library;

import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  final reg = MetaTypeRegistry.s1;
  late GameVfs vfs;
  late Directory out;
  setUpAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs = GameVfs.mount(GameInstall.open(dir, seasons: baseProfiles()));
    out = Directory.systemTemp.createTempSync('glb');
  });
  tearDownAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs.close();
  });
  MetaFile load(String n) => MetaFile.parse(vfs.resolve(n)!.open(), reg);

  test('Jesse (skinned) and the treehouse (static) convert to valid glb', () {
    final skl = SkeletonInfo.fromMeta(load('skM1_jesse.skl'));
    final names = MapSymbolNames(vfs.allCopies().map((c) => c.first.name));
    for (final part in ['head', 'torso', 'legs', 'armLeft', 'armRight']) {
      final glb = convertD3dMesh(
        D3dMesh.fromMeta(load('skM1_jesseMale_$part.d3dmesh')),
        skeleton: skl,
        names: names,
      );
      final p = readGlb(glb);
      expect(validateGltf(p.json, p.bin), isEmpty, reason: part);
      expect((p.json['skins'] as List).length, 1, reason: part);
      File('${out.path}/skM1_jesseMale_$part.glb').writeAsBytesSync(glb);
    }
    final tree = convertD3dMesh(
      D3dMesh.fromMeta(load('adv_forestTreehouse_meshesA.d3dmesh')),
    );
    final p = readGlb(tree);
    expect(validateGltf(p.json, p.bin), isEmpty);
    File('${out.path}/adv_forestTreehouse_meshesA.glb').writeAsBytesSync(tree);
    print('glb samples in ${out.path}');
  }, skip: dir == null ? 'no s1 install' : false);

  test('every 50th S1 mesh converts (static) and validates', () {
    final winners = [
      for (final c in vfs.allCopies())
        if (c.first.name.toLowerCase().endsWith('.d3dmesh')) c.first,
    ]..sort((a, b) => a.name.compareTo(b.name));
    final failures = <String>[];
    var n = 0;
    for (var i = 0; i < winners.length; i += 50) {
      n++;
      try {
        final p = readGlb(
          convertD3dMesh(
            D3dMesh.fromMeta(MetaFile.parse(winners[i].open(), reg)),
          ),
        );
        final problems = validateGltf(p.json, p.bin);
        if (problems.isNotEmpty) {
          failures.add('${winners[i].name}: ${problems.first}');
        }
      } on TelltaleFormatError catch (e) {
        failures.add('${winners[i].name}: ${e.message}');
      }
    }
    print(
      'meshes: $n converted, ${failures.length} failed\n  ${failures.take(10).join('\n  ')}',
    );
    expect(failures, isEmpty);
  }, skip: dir == null ? 'no s1 install' : false);
}
