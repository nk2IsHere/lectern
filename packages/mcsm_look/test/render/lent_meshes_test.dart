import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// A GLB with one triangle that is [size] large.
Uint8List _triangle(double size) {
  final b = GltfBuilder();
  final at = b.addFloatAccessor(
    Float32List.fromList([0, 0, 0, size, 0, 0, 0, size, 0]),
    'VEC3',
  );
  b.addMesh('m', [
    {
      'attributes': {'POSITION': at},
      'indices': b.addIndexAccessor(Uint16List.fromList([0, 1, 2])),
    },
  ]);
  return b.toGlb();
}

void main() {
  late Directory tmp;
  late String root, ep;
  final log = <String>[];
  void put(String rel, List<int> bytes) => (File(
    '$root/$rel',
  )..parent.createSync(recursive: true)).writeAsBytesSync(bytes);
  void write(String rel, String text) => put(rel, utf8.encode(text));

  setUp(() {
    PlayerMods.shipped = false;
    log.clear();
    tmp = Directory.systemTemp.createTempSync('lent_meshes');
    root = slashed(tmp.path);
    ep = '$root/game/ep106_male';
    write('game/s1/metadata.yml', '');
    for (final n in ['ep105', 'ep106']) {
      write(
        'game/$n/metadata.yml',
        'dependencies: [s1]\noptions: [a, b]\nformat: 1\n',
      );
      write('game/${n}_male/metadata.yml', 'dependencies: [$n]\n');
      write('game/${n}_male/manifest.json', '{"season": "s1"}');
    }
    write(
      'game/ep106_male/cooked/Scene/cooked.json',
      '{"version": $cookVersion, "meshes": {"own#0": []}}',
    );
    put('game/ep105/meshes/Thing_A.glb', _triangle(1));
    write('game/ep105/meshes/bad.glb', 'no mesh at all');
    write('mods/m/metadata.yml', 'title: M\napi: 1\ndependencies: [s1]\n');
    write(
      'mods/m/ep106/borrow.yml',
      '- {from: ep105, files: [meshes/thing_a.glb, textures/t.ktx2]}\n'
          '- {from: ep105, files: [meshes/bad.glb, meshes/gone.glb]}\n',
    );
    write('mods/mods.json', '{"mods": [{"id": "m", "on": true}]}');
  });
  tearDown(() {
    PlayerMods.root = null;
    PlayerMods.shipped = true;
    SliceOverlays.forgetAll();
    tmp.deleteSync(recursive: true);
  });

  Future<List<LentSet>> prepare() {
    log.clear();
    return prepareLentMeshes(ep, log: log.add);
  }

  test('a run without the mod cooks nothing', () async {
    expect(await prepare(), isEmpty);
    expect(log, isEmpty);
    final cooked = slicePulledSource(ep)!;
    expect(withLentMeshes(cooked, const []), same(cooked));
  });

  test('the meshes of a mod are a set beside those of the scenes', () async {
    PlayerMods.root = '$root/mods';
    final sets = await prepare();
    // What cannot be cooked is left out with its reason.
    expect(log, [
      'mod m: no meshes/gone.glb in the game folder for ep105',
      startsWith('mod m: the mesh bad has no cooked form: '),
      'mod m: cooked 1 borrowed mesh',
    ]);
    expect(sets.single.name, 'mod_m');
    expect(sets.single.dir, '$root/mods/.prepared/m/meshes/ep106_male');

    final s = withLentMeshes(slicePulledSource(ep)!, sets);
    expect(s.folders(''), ['Scene', 'mod_m']);
    expect(s.files(''), contains('mod_m/pool_0.glb.gz'));
    for (final at in [
      s.read('mod_m/cooked.json'),
      s.at('mod_m').read('cooked.json'),
      await s.readAsync('mod_m/cooked.json'),
      s.reader('mod_m/cooked.json')(),
    ]) {
      final set = CookedScene.fromJson(
        (jsonDecode(utf8.decode(at)) as Map).cast(),
      );
      // Named by its file as the game folder spells it.
      expect(set.meshes.keys, ['Thing_A#0']);
      expect(set.meshes.values.single.single.indexCount, 3);
      expect(set.pools.single.vertexCount, 3);
    }
    expect(s.exists('Scene/cooked.json'), isTrue);
    expect(s.at('Scene').exists('cooked.json'), isTrue);
    // The game folder stays as it is.
    expect(Directory('$ep/cooked').listSync(), hasLength(1));
  });

  test('a set stays until one of its files changes', () async {
    PlayerMods.root = '$root/mods';
    final dir = (await prepare()).single.dir;
    final f = File('$dir/cooked.json'), first = f.readAsStringSync();
    f.setLastModifiedSync(DateTime(2020));
    await prepare();
    expect(log.last, 'mod m: has 1 borrowed mesh');
    expect(log, contains(startsWith('mod m: the mesh bad has no cooked form')));
    expect(f.lastModifiedSync(), DateTime(2020));

    put('game/ep105/meshes/Thing_A.glb', _triangle(2));
    await prepare();
    expect(log.last, 'mod m: cooked 1 borrowed mesh');
    expect(f.readAsStringSync(), isNot(first));

    // A set that was not written whole is made again.
    File('$dir/pool_0.glb.gz').deleteSync();
    await prepare();
    expect(log.last, 'mod m: cooked 1 borrowed mesh');
  });

  test('the switch of the mod counts at the next episode', () async {
    PlayerMods.root = '$root/mods';
    expect(await prepare(), hasLength(1));
    PlayerMods.setOn('m', false);
    expect(await prepare(), isEmpty);
    expect(log, isEmpty);
    PlayerMods.setOn('m', true);
    expect(await prepare(), hasLength(1));
  });
}
