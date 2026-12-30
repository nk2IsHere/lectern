import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_space/mcsm_space.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:test/test.dart';

import 'made_world.dart';

/// The bytes of a glb with [surface] and the material [material]. Its second
/// texture coordinates go once over the 32 units of the ground.
Uint8List glbOf(SpaceSurface surface, Map<String, Object?> material) {
  final points = Uint8List.sublistView(surface.positions);
  final indices = Uint8List.sublistView(surface.indices), p = surface.positions;
  final uvs = Uint8List.sublistView(
    Float32List.fromList([
      for (var i = 0; i < p.length; i += 3) ...[p[i] / 32, p[i + 2] / 32],
    ]),
  );
  final json = utf8.encode(
    jsonEncode({
      'accessors': [
        {
          'bufferView': 0,
          'componentType': 5126,
          'type': 'VEC3',
          'count': surface.positions.length ~/ 3,
        },
        {
          'bufferView': 1,
          'componentType': 5125,
          'type': 'SCALAR',
          'count': surface.indices.length,
        },
        {
          'bufferView': 2,
          'componentType': 5126,
          'type': 'VEC2',
          'count': surface.positions.length ~/ 3,
        },
      ],
      'bufferViews': [
        {'byteOffset': 0},
        {'byteOffset': points.length},
        {'byteOffset': points.length + indices.length},
      ],
      'images': [
        {'uri': 'textures/${material['name']}.ktx2'},
      ],
      'textures': [
        {'source': 0},
      ],
      'materials': [
        {
          ...material,
          'pbrMetallicRoughness': {
            'baseColorTexture': {'index': 0},
          },
        },
      ],
      'meshes': [
        {
          'extras': {
            'uvSets': {'uv0': 0, 'lightmap': 1},
          },
          'primitives': [
            {
              'attributes': {'POSITION': 0, 'TEXCOORD_1': 2},
              'indices': 1,
              'material': 0,
            },
          ],
        },
      ],
    }),
  );
  final padded = Uint8List((json.length + 3) & ~3)
    ..fillRange(0, (json.length + 3) & ~3, 32)
    ..setAll(0, json);
  final out = BytesBuilder()
    ..add(Uint32List.fromList([0x46546c67, 2, 0]).buffer.asUint8List())
    ..add(Uint32List.fromList([padded.length, 0x4e4f534a]).buffer.asUint8List())
    ..add(padded)
    ..add(
      Uint32List.fromList([
        points.length + indices.length + uvs.length,
        0x004e4942,
      ]).buffer.asUint8List(),
    )
    ..add(points)
    ..add(indices)
    ..add(uvs);
  return out.takeBytes();
}

void main() {
  late Directory dir;
  final names = <String>[];
  Float32List moved(double x, double y, double z) =>
      Float32List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, z, 1]);

  void mesh(String name, SpaceSurface s, Map<String, Object?> material) {
    names.add(name);
    File('${dir.path}/slice/meshes/$name.glb')
      ..createSync(recursive: true)
      ..writeAsBytesSync(glbOf(s, material));
  }

  SpaceSet setOf(List<(String, double)> meshes) => (
    folder: '${dir.path}/slice',
    rules: const [
      (kind: 'water', textures: ['fx_water*']),
      (kind: null, textures: ['fx_*', 'obj_banner*']),
      (kind: 'glass', textures: ['tile_glass*']),
    ],
    box: const [0, -4, 0, 32, 8, 32],
    cell: spaceCell,
    walkers: const [spaceWalker],
    meshes: [
      for (final (stem, x) in meshes) (stem: stem, world: moved(x, 0, 0)),
    ],
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('space_test');
    final block = box(0, 0, 8, 4, 3, 12);
    mesh('ground', box(0, -1, 0, 32, 0, 32), {'name': 'tile_grass'});
    mesh('block', block, {'name': 'tile_stone'});
    mesh('beam', block, {'name': 'obj_beam', 'alphaMode': 'BLEND'});
    mesh('pane', block, {'name': 'tile_glassA', 'alphaMode': 'BLEND'});
    mesh('banner', block, {'name': 'obj_bannerA'});
    mesh('sword', box(0, 0, 8, 0.5, 0.1, 8.5), {'name': 'obj_sword'});
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('the kinds come from the rules and the materials', () {
    final s = SceneSpace.of(
      setOf([
        ('ground', 0),
        ('block', 4),
        ('beam', 10),
        ('pane', 16),
        ('banner', 22),
        ('sword', 28),
      ]),
    )!;
    int kind(double x) => s.grid.kindAt(x, 1, 10);
    expect(kind(4.1), SpaceKind.solid);
    expect(kind(10.1), SpaceKind.free);
    expect(kind(16.1), SpaceKind.glass);
    expect(kind(22.1), SpaceKind.free);
    expect(s.grid.groundAt(28.2, 2, 8.2), 0);
  });

  test('a space is the same from the disk', () async {
    final store = SpaceStore(
      '${dir.path}/kept',
      freeBytes: (_) async => 1 << 40,
    );
    final set = setOf([('ground', 0), ('block', 4)]);
    expect(store.read(set), isNull);
    final made = (await store.load(set))!, had = store.read(set)!;
    expect(had.grid.index, made.grid.index);
    expect(had.grid.bricks, made.grid.bricks);
    expect((had.grid.x0, had.grid.y1), (made.grid.x0, made.grid.y1));
    expect(had.floors.first, made.floors.first);
    expect(had.floors.heights, made.floors.heights);
    expect(had.floors.rooms, made.floors.rooms);
    expect(had.floors.marks, made.floors.marks);
    expect(had.links.single, made.links.single);
    expect(had.walkers, made.walkers);
    // Another place of a mesh is another space.
    expect(store.read(setOf([('ground', 0), ('block', 5)])), isNull);
    // A broken file counts as none.
    final file = Directory(
      '${dir.path}/kept',
    ).listSync(recursive: true).whereType<File>().single;
    file.writeAsBytesSync(ZLibCodec().encode(Uint8List(4000)));
    expect(store.read(set), isNull);
  });

  test('the floors have the baked light of the map of a mesh', () async {
    // The left half of the map is red and the right one white, with a factor.
    Uint8List block(int colour) =>
        Uint8List.sublistView(Uint16List.fromList([colour, 0, 0, 0]));
    File('${dir.path}/slice/textures/lit_000.ktx2')
      ..createSync(recursive: true)
      ..writeAsBytesSync(
        encodeKtx2(
          format: Ktx2Format.bc1Srgb,
          width: 8,
          height: 4,
          levels: [
            (BytesBuilder()
                  ..add(block(0xf800))
                  ..add(block(0xffff)))
                .takeBytes(),
          ],
          values: {'telltale.hdrLightmapScale': '1.5'},
        ),
      );
    mesh('lit', box(0, -1, 0, 32, 0, 32), {
      'name': 'tile_grass',
      'extras': {
        'textures': {'lightmap': '../textures/lit_000.ktx2'},
      },
    });
    final store = SpaceStore(
      '${dir.path}/kept',
      freeBytes: (_) async => 1 << 40,
    );
    final set = setOf([('lit', 0), ('block', 20)]);
    await store.load(set);
    final live = SpaceBlocks(store.read(set)!), light = Float64List(3);
    List<double>? at(double x, double z, [double up = 0]) {
      final (bx, by) = (live.blockX(x), live.blockY(up + 0.5));
      return live.lightUnder(bx, by, live.blockZ(z), light) ? light : null;
    }

    // The game draws the square of a texel with its factor.
    Matcher is_(double v) => closeTo(v, 0.03);
    expect(at(4, 4), [is_(2.25), is_(0), is_(0)]);
    expect(at(28, 4), [is_(2.25), is_(2.25), is_(2.25)]);
    // Also under another block, but not where a mesh without a map is the floor.
    expect(live.put(live.blockX(4), live.blockY(0.5), live.blockZ(4)), isTrue);
    expect(at(4, 4, 1), [is_(2.25), is_(0), is_(0)]);
    expect(at(22, 10, 3), isNull);
    expect(SceneSpace.of(setOf([('ground', 0)]))!.light, isNull);
  });

  test('a full disk keeps nothing', () async {
    final store = SpaceStore(
      '${dir.path}/kept',
      freeBytes: (_) async => 1 << 20,
    );
    expect(await store.load(setOf([('ground', 0)])), isNotNull);
    expect(Directory('${dir.path}/kept').existsSync(), isFalse);
  });

  test('a take gives the space at once, with and without a prepare', () async {
    final set = setOf([('ground', 0), ('block', 4)]);
    final spaces = SceneSpaces(root: '${dir.path}/kept');
    expect(Directory('${dir.path}/kept').existsSync(), isFalse);
    final now = spaces.take(set)!;
    expect(spaces.take(set), same(now));
    final ahead = SceneSpaces(root: '${dir.path}/kept')..prepare(set);
    final early = ahead.take(set)!;
    expect(early.grid.bricks, now.grid.bricks);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(ahead.take(set), same(early));
    expect(spaces.take(setOf(const [])), isNull);
  });

  test('a set goes through a snapshot', () {
    final set = setOf([('ground', 0), ('block', 4.5)]);
    final had = spaceSetFromBytes(
      spaceSetToBytes(set),
      folder: set.folder,
      rules: set.rules,
    );
    expect(SpaceStore.nameOf(had), SpaceStore.nameOf(set));
    expect(had.cell, set.cell);
    expect(had.walkers, set.walkers);
    expect(had.meshes.last.stem, 'block');
    expect(had.meshes.last.world, set.meshes.last.world);
  });
}
