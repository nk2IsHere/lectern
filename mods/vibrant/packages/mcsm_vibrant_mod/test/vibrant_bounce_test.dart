import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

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

Float32List _at(double height) =>
    Float32List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, height, 0, 1]);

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
    File('${tmp.path}/look/materials.yml').writeAsStringSync('''
fallback: {roughness: 0.9}
materials:
  - {match: ['*sky*'], light: shipped}
  - {match: ['tile_lamp*'], emissive: 4, from: 0.2}
''');
    File('${tmp.path}/look/bounce.yml').writeAsStringSync('''
defaults: {bounce: {settle: 3, day: 1, zenith: [0, 0, 1]}}
scenes: {adv_other: {bounce: {view: 1}}}
''');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  BounceSet set(List<(String, double)> meshes) => (
    folder: tmp.path,
    meshes: [for (final (stem, y) in meshes) (stem: stem, world: _at(y))],
    materials: '${tmp.path}/look/materials.yml',
    box: null,
    cells: 8000,
    probes: 64,
  );

  test('the copy has the solid blocks of the sets alone', () {
    final v = buildBounceVolume(
      set([('floor', 0), ('lamp', 4), ('glass', 6), ('sky', 90)]),
    )!;
    // The sky and the glass would make the grid higher.
    expect(v.origin.y + v.ny * v.cell, inInclusiveRange(4, 5));
    int emission(double y) {
      final at = ((y - v.origin.y) / v.cell).floor();
      return v.voxels[2 * (9 + v.nx * (at + v.ny * 9)) + 1] >> 24;
    }

    expect(emission(0), 0);
    // The square root of 4 / 16 in a byte.
    expect(emission(4), 128);
    expect(buildBounceVolume(set([('skM1_jesse', 0), ('none', 0)])), isNull);
  });

  test('the shipped values are read and a wrong one gives its place', () {
    final shipped = File('../../look/bounce.yml').readAsStringSync();
    expect(BounceValues.read(shipped, 'adv_none').box, isNull);
    expect(BounceValues.read(shipped, 'adv_none').view, 0);
    expect(
      BounceValues.read(shipped, 'adv_rivalTownTreasureRoom').box,
      hasLength(6),
    );
    expect(
      () => BounceValues.read('defaults: {bounce: {sky: 1}}', ''),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('defaults.bounce.sky'),
        ),
      ),
    );
  });

  group('the frames', () {
    final records = modPrograms();
    late VibrantBounce bounce;
    late LookInputs inputs;
    final slots = FrameSlots(), screens = DrawKeep();
    var frame = 0;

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
        ..[3] = 5
        ..[14] = 0
        ..[16 + 3] = 6
        ..[16 + 14] = 1;
      l.lampCount = 2;
      if (now) bounce.loadNow(inputs);
      bounce
        ..update(inputs)
        ..view(inputs);
      return c.plan;
    }

    setUp(() {
      bounce = VibrantBounce('${tmp.path}/look')
        ..optionsChanged(const {vibrantBounceKey: 'medium'});
      inputs = LookInputs();
    });

    test('have no pass without the option', () {
      bounce.optionsChanged(const {});
      expect(next().passes, isEmpty);
      expect(bounce.lightOf('adv_one'), isNull);
    });

    test('bind what the programs declare', () {
      final plan = next(scene: 'adv_other');
      expect(plan.passes, hasLength(3 * 3 + 1));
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

    test('settle a new scene, then update once and keep the light', () {
      final version = bounce.version;
      final first = next();
      expect(first.passes, hasLength(9));
      final light = bounce.lightOf('adv_one')!;
      expect(bounce.version, isNot(version));
      expect(bounce.lightOf('adv_two'), isNull);
      final d = first.passes.first as DispatchPlan;
      final lamps = first.frameBlocks[d.resources.blocks['Bounce']!]!;
      final f = lamps.buffer.asFloat32List(lamps.offsetInBytes);
      expect((f[2], f[3]), (1, 2));
      // The lamp of the lightmaps comes first.
      expect((f[16 + 3], f[32 + 3]), (6, 5));
      var plan = first;
      for (var i = 0; i < 60 && plan.passes.length > 3; i++) {
        plan = next();
      }
      expect(plan.passes, hasLength(3));
      expect(bounce.lightOf('adv_one'), same(light));
      expect(next().passes.first, same(plan.passes.first));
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
