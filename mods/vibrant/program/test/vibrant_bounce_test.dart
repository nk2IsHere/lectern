import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lectern_mod/look.dart' show SceneGeometry, ScenePlace;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_gi/prismarine_gi.dart' show GiMesh;
import 'package:test/test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:vibrant_program/vibrant.dart';

import 'look_bench.dart';
import 'programs.dart';

/// A glb with a floor of 8 by 8 in the texture [texture].
Uint8List _floor(String texture, {String? alphaMode}) {
  final data = ByteData(4 * 12 * 2 + 6 * 2);
  const corners = [0, 0, 0, 0, 0, 8, 8, 0, 8, 8, 0, 0];
  for (var i = 0; i < 12; i++) {
    data
      ..setFloat32(i * 4, corners[i].toDouble(), Endian.little)
      ..setFloat32(48 + i * 4, i % 3 == 1 ? 1 : 0, Endian.little);
  }
  for (final (i, v) in const [0, 1, 2, 0, 2, 3].indexed) {
    data.setUint16(96 + i * 2, v, Endian.little);
  }
  final json = utf8.encode(
    jsonEncode({
      'meshes': [
        {
          'primitives': [
            {
              'attributes': {'POSITION': 0, 'NORMAL': 1},
              'indices': 2,
              'material': 0,
            },
          ],
        },
      ],
      'materials': [
        {
          'alphaMode': ?alphaMode,
          'pbrMetallicRoughness': {
            'baseColorFactor': [0.25, 0.25, 0.25, 1],
            'baseColorTexture': {'index': 0},
          },
        },
      ],
      'textures': [
        {'source': 0},
      ],
      'images': [
        {'uri': '../textures/$texture.ktx2'},
      ],
      'accessors': [
        for (final (view, type, count) in const [
          (0, 'VEC3', 4),
          (1, 'VEC3', 4),
          (2, 'SCALAR', 6),
        ])
          {
            'bufferView': view,
            'componentType': view == 2 ? 5123 : 5126,
            'count': count,
            'type': type,
          },
      ],
      'bufferViews': [
        {'byteLength': 48},
        {'byteOffset': 48, 'byteLength': 48},
        {'byteOffset': 96, 'byteLength': 12},
      ],
    }).padRight(1600),
  );
  final head = ByteData(20)
    ..setUint32(0, 0x46546c67, Endian.little)
    ..setUint32(12, json.length, Endian.little);
  return Uint8List.fromList([
    ...head.buffer.asUint8List(),
    ...json,
    ...Uint8List(8),
    ...data.buffer.asUint8List(),
  ]);
}

List<LookMesh> _placed(List<(String, double)> meshes) => [
  for (final (stem, y) in meshes) (stem: stem, world: _at(y)),
];

Uint8List _joined(List<TypedData> parts) =>
    (BytesBuilder()..add([for (final p in parts) ...Uint8List.sublistView(p)]))
        .takeBytes();

Float32List _at(double height) =>
    Float32List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, height, 0, 1]);

const _materials = '''
fallback: {roughness: 0.9}
materials:
  - {match: ['*sky*'], light: shipped}
  - {match: ['tile_lamp*'], emissive: 4, from: 0.2}
  - {match: ['tile_glass*'], glass: {reflectance: 0.05}}
''';

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bounce');
    Directory('${tmp.path}/meshes').createSync();
    Directory('${tmp.path}/look').createSync();
    void mesh(String stem, Uint8List glb) =>
        File('${tmp.path}/meshes/$stem.glb').writeAsBytesSync(glb);
    mesh('floor', _floor('tile_stone'));
    mesh('lamp', _floor('tile_lampA'));
    mesh('glass', _floor('tile_glassA', alphaMode: 'BLEND'));
    mesh('sky', _floor('obj_skydomeA'));
    mesh('skM1_jesse', _floor('tile_stone'));
    File('${tmp.path}/look/materials.yml').writeAsStringSync(_materials);
    File('${tmp.path}/look/bounce.yml').writeAsStringSync('''
defaults: {bounce: {on: true, day: 1, sky: 0.5, strength: 0.8, zenith: [0, 0, 1], horizon: [1, 1, 1]}}
scenes:
  adv_other: {bounce: {view: 1}}
  adv_off: {bounce: {on: false}}
''');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  SceneGeometry geometryOf(BounceSet set) => SceneGeometry.fromBytes(
    _joined(
      readSceneGeometry(tmp.path, set.scene, stillMeshes(set.meshes)).toBytes(),
    ),
  );
  BounceCopy? cut(BounceSet set) => buildBounceCopy(set, geometryOf(set));

  BounceSet set(List<(String, double)> meshes) => (
    scene: 'adv_one',
    meshes: _placed(meshes),
    fileSizes: sceneFileSizes(tmp.path, 'adv_one', _placed(meshes)),
    materialsText: _materials,
    box: null,
    cells: 8000,
    probes: 64,
  );

  /// The first word of the mark at [x], [y], [z], or null for a cell without.
  int? markAt(BounceGrid g, double x, double y, double z) {
    final cx = ((x - g.origin.x) / g.cell).floor();
    final cy = ((y - g.origin.y) / g.cell).floor();
    final cz = ((z - g.origin.z) / g.cell).floor();
    final mark = g.words[cx + g.nx * (cy + g.ny * cz)] >> 8;
    return mark == 0 ? null : g.words[g.marksAt + (mark - 1) * 2];
  }

  test('a cell lies just inside of its surface and lines up with it', () {
    final g = cut(set([('floor', 0.25), ('lamp', 4.25)]))!.grid;
    expect(g.cell, 0.5);
    // The border of a cell is at the height of the floor.
    final at = (0.25 - g.origin.y) / g.cell;
    expect(at, closeTo(at.roundToDouble(), 1e-4));
    expect(markAt(g, 4.1, 0.3, 4.1), isNull);
    expect(markAt(g, 4.1, 0.1, 4.1)! >> 24, 0);
    // The square root of 4 / 16 in a byte.
    expect(markAt(g, 4.1, 4.1, 4.1)! >> 24, 128);
    // A floor of 16 by 16 cells has an open side above and one below each.
    expect(g.sides, greaterThanOrEqualTo(2 * 2 * 16 * 16));
  });

  test('a long and thin side has each of its cells and its own colour', () {
    // The corner between the long sides comes first, last or in the middle.
    for (final turn in const [0, 1, 2]) {
      final corners = [
        0.0,
        0.0,
        0.0,
        60.0,
        0.0,
        0.0,
        60.0,
        0.0,
        1.0,
        0.0,
        0.0,
        1.0,
      ];
      List<int> turned(List<int> i) => [
        for (var k = 0; k < 3; k++) i[(k + turn) % 3],
      ];
      final g = BounceGrid.of([
        GiMesh(
          positions: Float32List.fromList(corners),
          normals: Float32List.fromList([
            for (var i = 0; i < 4; i++) ...[0, 1, 0],
          ]),
          indices: Uint32List.fromList([
            ...turned([0, 1, 2]),
            ...turned([0, 2, 3]),
          ]),
          color: const [0.25, 0.25, 0.25, 1],
        ),
      ])!;
      expect(g.cell, 0.5);
      for (var x = 0.25; x < 60; x += 0.5) {
        for (final z in const [0.25, 0.75]) {
          expect(markAt(g, x, -0.1, z)! & 255, 128, reason: '$turn $x $z');
        }
      }
      expect(g.sides, greaterThanOrEqualTo(2 * 120 * 2));
    }
  });

  test('a button and a post are no blocks, unlike a wall and a step', () {
    final box = <double>[], index = <int>[];
    void add(List<double> lo, List<double> hi) {
      for (var axis = 0; axis < 3; axis++) {
        for (final side in [lo, hi]) {
          final at = box.length ~/ 3, u = (axis + 1) % 3, v = (axis + 2) % 3;
          for (final (a, b) in const [(0, 0), (1, 0), (1, 1), (0, 1)]) {
            final p = [0.0, 0.0, 0.0];
            p[axis] = side[axis];
            p[u] = a == 0 ? lo[u] : hi[u];
            p[v] = b == 0 ? lo[v] : hi[v];
            box.addAll(p);
          }
          index.addAll(
            identical(side, hi)
                ? [at, at + 1, at + 2, at, at + 2, at + 3]
                : [at, at + 2, at + 1, at, at + 3, at + 2],
          );
        }
      }
    }

    // A wall whose front is at z = 1, with a button, a post and a step on it.
    add([0, 0, 0], [8, 4, 1]);
    add([1.31, 1.38, 1], [1.81, 1.62, 1.125]);
    add([3.375, 1, 1], [3.625, 3, 1.25]);
    add([5, 1, 1], [6, 2, 1.5]);
    final g = BounceGrid.of([
      GiMesh(
        positions: Float32List.fromList(box),
        indices: Uint32List.fromList(index),
      ),
    ])!;
    expect(g.cell, 0.5);
    int? sides(double x, double y, double z) {
      final cx = ((x - g.origin.x) / g.cell).floor();
      final cy = ((y - g.origin.y) / g.cell).floor();
      final cz = ((z - g.origin.z) / g.cell).floor();
      final mark = g.words[cx + g.nx * (cy + g.ny * cz)] >> 8;
      return mark == 0 ? null : g.words[g.marksAt + (mark - 1) * 2 + 1];
    }

    for (final (x, y) in const [
      (1.25, 1.25), (1.75, 1.25), (1.25, 1.75), (1.75, 1.75), //
      (3.25, 1.25), (3.25, 2.25), (3.75, 2.25), //
    ]) {
      expect(sides(x, y, 1.2), isNull, reason: '$x $y');
      // The wall behind keeps its open side, the one towards +z.
      expect(sides(x, y, 0.8)! >> BounceGrid.maskAt & 16, 16);
    }
    for (final (x, y, z) in const [
      (2.25, 2.25, 0.8), (0.2, 0.2, 0.8), //
      (5.25, 1.25, 1.2), (5.75, 1.75, 1.2), //
    ]) {
      expect(sides(x, y, z), isNotNull, reason: '$x $y $z');
    }
    expect(sides(5.25, 1.25, 0.8)! >> BounceGrid.maskAt & 16, 0);
  });

  test('a pane has a mark without sides and the sky has none', () {
    final g = cut(set([('floor', 0), ('glass', 2), ('lamp', 4), ('sky', 90)]))!
        .grid;
    // The sky would make the cells higher.
    expect(g.origin.y + g.ny * g.cell, lessThan(9));
    final pane = g.words.sublist(g.marksAt, g.sidesAt);
    expect([
      for (var i = 1; i < pane.length; i += 2) pane[i],
    ], contains(BounceGrid.glass));
    expect(cut(set([('skM1_jesse', 0), ('none', 0)])), isNull);
  });

  test('the played part of a scene leaves out its far agents', () {
    ScenePlace place(String name, double x, double y, double z) =>
        (name: name, at: [x, y, z]);
    final people = [
      for (var i = 0; i < 40; i++) place('lamp$i', i.toDouble(), 2, i / 2),
      place('far', 900, 300, 900),
      place('set', 0, 0, 0),
    ];
    final box = playedBox(people)!;
    expect(box[3], lessThan(60));
    expect(box[0], lessThan(0));
    expect(playedBox(people.sublist(0, 4)), isNull);
  });

  test('a part grows as far as its cells allow and ends inside of a wall', () {
    // A floor of 40 by 40 units
    final floor = GiMesh(
      positions: Float32List.fromList([
        -20, 0, -20, -20, 0, 20, 20, 0, 20, 20, 0, -20, //
      ]),
      indices: Uint32List.fromList([0, 1, 2, 0, 2, 3]),
      color: const [1, 1, 1, 1],
    );
    BounceGrid cut(int most, {bool grows = true}) => BounceGrid.of(
      [floor],
      min: Vector3(-5, -5, -5),
      max: Vector3(5, 5, 5),
      most: most,
      grows: grows,
    )!;
    final small = cut(25 * 25 * 25, grows: false);
    expect((small.cell, small.nx), (0.5, 25));
    // A cut face has the end of the light in front of it.
    expect((small.low.x, small.high.x), (0, 0));
    expect((small.low.y, small.high.y), (0, 0));
    final wide = cut(25 * 25 * 25);
    expect(wide.cell, 0.5);
    expect(wide.nx, greaterThan(40));
    expect(wide.cells, lessThanOrEqualTo(25 * 25 * 25));
    // The whole floor has all of the light up to its edge.
    final whole = cut(100000);
    expect((whole.low.x, whole.high.z), (-20, 20));
  });

  test('the scene file gives the places, whatever the game moves', () {
    Map<String, Object?> node(
      String name,
      List<double> t, {
      List<String> children = const [],
      List<double> r = const [0, 0, 0, 1],
      bool agent = true,
    }) => {
      'name': name,
      'transform': {
        'trs': {
          't': t,
          'r': r,
          's': const [1.0, 1.0, 1.0],
        },
      },
      'children': children,
      if (agent)
        'components': const [
          {'type': 'telltale.agent'},
        ],
    };
    Directory('${tmp.path}/scenes').createSync();
    final file = File('${tmp.path}/scenes/adv_one.fscene');
    void write(double x) => file.writeAsStringSync(
      jsonEncode({
        'nodes': {
          // A quarter turn about the y axis
          'a': node(
            'rig',
            [x, 1, 2],
            children: ['b', 'c'],
            r: [0, 0.7071067811865476, 0, 0.7071067811865476],
          ),
          'b': node('lamp', [0, 0, 4]),
          'c': node('mesh', [9, 9, 9], agent: false),
        },
        'roots': ['a'],
      }),
    );
    write(3);
    final places = scenePlaces(tmp.path, 'adv_one');
    expect([for (final p in places) p.name], ['rig', 'lamp']);
    expect(places.first.at, [3, 1, -2]);
    for (final (i, v) in const [7.0, 1.0, -2.0].indexed) {
      expect(places.last.at[i], closeTo(v, 1e-6));
    }
    expect(scenePlaces(tmp.path, 'adv_two'), isEmpty);
    // A store knows the copy by the file.
    final cut = set([('floor', 0)]), name = BounceStore.nameOf(cut);
    write(3.25);
    expect(BounceStore.nameOf(set([('floor', 0)])), isNot(name));
  });

  test('the light rests by the size of the scene and of its change', () {
    int rounds(int updates, [BounceQuality q = VibrantBounce.medium]) =>
        VibrantBounce.roundsOf(updates * q.sides, q);
    expect(
      [
        for (final u in const [1, 3, 6, 7, 15, 40]) rounds(u),
      ],
      [
        40, 40, 40, 35, 16, 16, //
      ],
    );
    expect(rounds(3, VibrantBounce.high), 64);
    expect(rounds(40, VibrantBounce.high), 26);
    int after(double change, [int rounds = 16]) =>
        VibrantBounce.roundAfter(change, rounds);
    expect(
      [
        for (final c in const [0.05, 0.1, 0.2, 0.3, 0.9]) after(c),
      ],
      [
        4, 3, 2, 1, 1, //
      ],
    );
    expect((after(0.3, 40), after(0.9, 40)), (4, 1));
  });

  test('the shipped values are read and a wrong one gives its place', () {
    String text(String file) => File('../look/$file').readAsStringSync();
    BounceValues of(String scene) =>
        VibrantValues.read(text, scene, displayValues: false).bounce;
    expect(of('adv_none').on, isFalse);
    expect(of('adv_none').box, isNull);
    expect(of('adv_none').view, 0);
    final hall = of('adv_rivalTownTreasureRoom');
    expect(hall.on, isTrue);
    expect(hall.box, hasLength(6));
    expect(
      () => VibrantValues.read(
        (f) => f == 'bounce.yml' ? 'defaults: {bounce: {skies: 1}}' : '',
        '',
        displayValues: false,
      ),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('defaults: bounce.skies'),
        ),
      ),
    );
  });

  test('a cut scene comes back from the disk as it was', () async {
    final scene = set([('floor', 0), ('lamp', 4)]);
    var free = 1000;
    final store = BounceStore(
      '${tmp.path}/store',
      freeBytes: (_) async => free,
    );
    Future<SceneGeometry> geometry() async => geometryOf(scene);
    // A nearly full disk keeps nothing.
    await loadBounceCopy(scene, store, geometry);
    expect(Directory(store.root).existsSync(), isFalse);
    free = 6 * 1024 * 1024 * 1024;
    final made = (await loadBounceCopy(scene, store, geometry))!;
    final name = BounceStore.nameOf(scene);
    final read = store.read(name)!;
    expect(read.grid.words, made.grid.words);
    expect(read.grid.origin, made.grid.origin);
    expect(read.grid.sides, made.grid.sides);
    expect(read.probes.probes, made.probes.probes);
    expect(read.probes.probeOrigin, made.probes.probeOrigin);
    // Other meshes have another file, and a broken file gives no copy.
    expect(name, matches(r'^adv_one-[0-9a-f]{16}$'));
    expect(BounceStore.nameOf(set([('floor', 0), ('lamp', 5)])), isNot(name));
    final file = File('${store.root}/cells-${BounceStore.version}/$name.z');
    file.writeAsBytesSync(file.readAsBytesSync().sublist(0, 40));
    expect(store.read(name), isNull);
    expect(
      (await loadBounceCopy(scene, store, geometry))!.grid.words,
      made.grid.words,
    );
  });

  group('the frames', () {
    final records = modPrograms();
    late VibrantBounce bounce;
    late LookBench bench;
    late LookInputs inputs;
    final slots = FrameSlots(), screens = DrawKeep();
    var frame = 0;
    // The brightness of the lamp of the frame.
    var dim = 1.0;

    VibrantValues moodOf(String scene) => VibrantValues.read(
      (f) => f == 'bounce.yml'
          ? File('${tmp.path}/look/$f').readAsStringSync()
          : '',
      scene,
      displayValues: false,
    );
    BounceLight? lightOf(String scene) =>
        bounce.lightOf(scene, moodOf(scene).bounce);

    /// The numbers that the surfaces read in [plan].
    Float32List shownIn(FramePlan plan) => Float32List.fromList(
      Float32List.sublistView(plan.frameBlocks[BounceLight.role.block]!),
    );

    FramePlan next({bool now = true, String scene = 'adv_one'}) {
      final c = FrameContext(
        ShaderIndex.empty(const FolderSource('none')),
        width: 1920,
        height: 1080,
        screens: screens,
        slots: slots,
      )..target('scene', const TargetSpec(1920, 1080, 'R11G11B10_FLOAT'));
      inputs
        ..begin(
          c,
          frame: frame++,
          scene: '$scene.scene',
          camera: CameraState(
            agent: 'cam',
            keys: (k) => null,
            position: const [0, 0, 0],
            rotation: const [0, 0, 0, 1],
            fovDegrees: 50,
            near: 0.1,
            far: 100,
          ),
          step: 1 / 60,
        )
        ..folder = tmp.path
        ..source = _Source()
        ..[FrameInput.sceneColour] = const TargetTexture('scene')
        ..[FrameInput.linearDepth] = const TargetTexture('depth');
      final l = inputs.light;
      // A lamp of the frame, then one of the lightmaps.
      l.sources
        ..fillRange(4, 7, dim)
        ..fillRange(20, 23, 1)
        ..[3] = 5
        ..[14] = 0
        ..[16 + 3] = 6
        ..[16 + 14] = 1;
      l.lampCount = 2;
      final mood = moodOf(scene);
      bench.run(inputs, (f) {
        if (now) bounce.loadNow(f, mood.bounce);
        bounce
          ..update(f, mood)
          ..view(f);
      });
      return c.plan;
    }

    setUp(() {
      bench = LookBench();
      bounce = VibrantBounce('${tmp.path}/look', store: '${tmp.path}/store')
        ..optionsChanged(const {vibrantBounceKey: 'medium'});
      inputs = LookInputs();
      dim = 1;
    });

    test('have no pass without the option or in a mood without it', () {
      expect(next(scene: 'adv_off').passes, isEmpty);
      expect(lightOf('adv_off'), isNull);
      bounce.optionsChanged(const {vibrantBounceKey: 'off'});
      expect(next().passes, isEmpty);
      expect(lightOf('adv_one'), isNull);
    });

    test('keep the light of the scene until its cells are there', () {
      // The surfaces have their programs from the first frame on.
      final waits = lightOf('adv_late');
      expect(waits, isNotNull);
      final plan = next(now: false, scene: 'adv_late');
      expect(plan.passes, isEmpty);
      expect(shownIn(plan), everyElement(0));
      final version = bounce.version;
      // It then fades in over a second.
      final shown = [
        for (var i = 0; i < 80; i++) shownIn(next(scene: 'adv_late'))[20],
      ];
      expect(bounce.version, version + 1);
      expect(lightOf('adv_late'), isNot(same(waits)));
      expect(shown.first, lessThan(0.01));
      for (var i = 1; i < shown.length; i++) {
        expect(shown[i] - shown[i - 1], inInclusiveRange(0, 0.03));
      }
      expect(shown.last, 1);
    });

    test('get the cells from an isolate, cut or from their file', () async {
      // Lectern reads the scenes. The last one was let go of for the others by
      // then and comes back from its file.
      const scenes = ['adv_cut', 'adv_a', 'adv_b', 'adv_c'];
      int files() =>
          Directory('${tmp.path}/store')
              .listSync(recursive: true)
              .whereType<File>()
              .length;
      for (final scene in [...scenes, 'adv_cut']) {
        final waits = lightOf(scene);
        for (var i = 0; i < 500 && identical(lightOf(scene), waits); i++) {
          next(now: false, scene: scene);
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(lightOf(scene), isNot(same(waits)), reason: scene);
        expect(bounce.problem, isNull);
      }
      expect(files(), scenes.length);
    });

    test('tell why the cells of a scene cannot be cut', () async {
      final own = File('${tmp.path}/meshes/floor.glb');
      own.writeAsBytesSync([1, 2, 3]);
      for (var i = 0; i < 500 && bounce.problem == null; i++) {
        next(now: false, scene: 'adv_broken');
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(bounce.problem, contains('the bounce light of adv_broken failed'));
    });

    test('show the light at once in a scene whose cells are there', () {
      next(scene: 'adv_ready');
      bounce = VibrantBounce('${tmp.path}/look', store: '${tmp.path}/store')
        ..optionsChanged(const {vibrantBounceKey: 'medium'});
      inputs = LookInputs();
      final light = lightOf('adv_ready');
      final version = bounce.version;
      final f = shownIn(next(scene: 'adv_ready'));
      expect((f[19], f[20]), (0.5, 1));
      expect(f[41], closeTo(0.8, 1e-6));
      expect(bounce.version, version);
      expect(lightOf('adv_ready'), same(light));
    });

    test('bind what the programs declare', () {
      final plan = next(scene: 'adv_other');
      // The cells, two rounds over the sides, the probes and the view.
      expect(plan.passes, hasLength(1 + 2 * 5 + 1));
      for (final p in plan.passes) {
        final (id, r) = switch (p) {
          DispatchPlan(:final shader, :final resources) => (shader, resources),
          RenderPassPlan(:final draws) => (
            draws.single.pixel!,
            draws.single.pixelResources,
          ),
        };
        final record = records[id]!;
        expect(r.blocks.keys.toSet(), {
          for (final b in record.blocks) b.name,
        }, reason: id);
        expect(
          r.textures.keys.toSet(),
          containsAll([for (final t in record.textures) t.name]),
          reason: id,
        );
      }
    });

    test('settle a new scene, then rest and keep the light', () {
      next(now: false);
      final first = next();
      expect(first.passes, hasLength(1 + 6 * 5));
      final light = lightOf('adv_one')!;
      expect(lightOf('adv_off'), isNull);
      final d = first.passes[1] as DispatchPlan;
      final lamps = first.frameBlocks[d.resources.blocks['Bounce']!]!;
      final f = lamps.buffer.asFloat32List(lamps.offsetInBytes);
      expect((f[2], f[3]), (1, 2));
      // The lamp of the lightmaps comes first.
      expect((f[28 + 3], f[44 + 3]), (6, 5));
      var plan = first;
      for (var i = 0; i < 400 && plan.passes.isNotEmpty; i++) {
        plan = next();
      }
      expect(plan.passes, isEmpty);
      expect(lightOf('adv_one'), same(light));
      // A small change starts them again, and the light rests again.
      dim = 0.8;
      var ran = 0;
      for (var i = 0; i < 300; i++) {
        if (next().passes.isNotEmpty) ran++;
      }
      expect(ran, inInclusiveRange(30, 120));
      expect(next().passes, isEmpty);
      // So does another light.
      dim = 0.1;
      plan = next();
      for (var i = 0; i < 40 && plan.passes.isEmpty; i++) {
        plan = next();
      }
      expect(plan.passes, isNotEmpty);
    });
  });
}

/// A source whose scene has a floor and a ceiling.
class _Source implements FrameSource {
  @override
  List<SceneAgent> get agents => [
    for (final y in const [0.0, 4.0])
      SceneAgent(
        name: 'set$y',
        keys: (k) => null,
        position: const [0, 0, 0],
        rotation: const [0, 0, 0, 1],
        world: _at(y),
        meshes: const ['floor'],
      ),
  ];

  @override
  Object? noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
