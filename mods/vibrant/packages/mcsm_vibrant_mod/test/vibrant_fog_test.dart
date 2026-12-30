import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

import 'look_bench.dart';
import 'programs.dart';

/// Frames of the fog alone over targets of the test's own.
class _Frames {
  _Frames([Map<String, Object?> prefs = const {}]) {
    air.optionsChanged(prefs);
  }

  final air = VibrantAir();
  final bench = LookBench();
  final values = FogValues()
    ..density = 0.01
    ..sun = 2;
  final inputs = LookInputs();
  final slots = FrameSlots();
  final screens = DrawKeep();
  int _frame = 0;

  FramePlan next({
    bool light = true,
    double height = 0,
    String scene = 'adv_one',
    bool haze = false,
    bool relit = false,
  }) {
    final c = FrameContext(
      ShaderIndex.empty(const FolderSource('none')),
      width: 1920,
      height: 1080,
      screens: screens,
      slots: slots,
    )..target('scene', const TargetSpec(1920, 1080, 'R11G11B10_FLOAT'));
    inputs.begin(
      c,
      frame: _frame++,
      scene: '$scene.scene',
      camera: CameraState(
        agent: 'cam',
        keys: (k) => null,
        position: [0, height, 0],
        rotation: const [0, 0, 0, 1],
        fovDegrees: 50,
        near: 0.1,
        far: 100,
      ),
      step: 1 / 60,
    );
    inputs[FrameInput.sceneColour] = const TargetTexture('scene');
    inputs[FrameInput.depth] = const TargetTexture('depth');
    inputs.view.position[1] = height;
    if (haze) {
      inputs.light.sky = SkyPaint.of((SkyValues()..haze = 0.5).paintOf(scene)!);
    }
    if (light) {
      inputs
        ..light.list = _lights
        ..light.cascades = 4
        ..[FrameInput.shadowMaps] = const TargetTexture('maps')
        ..[FrameInput.shadowCascades] = _texels
        ..[FrameInput.lightGrid] = const TargetTexture('grid')
        ..[FrameInput.lightGridSlices] = _texels;
    }
    if (relit) {
      inputs
        ..light.list = null
        ..light.sunMaps = _maps
        ..light.lamps = _lights
        ..[FrameInput.sunNear] = const TargetTexture('near', layers: 2)
        ..[FrameInput.sunFar] = const TargetTexture('far')
        ..[FrameInput.lampShadows] = const TargetTexture('lamps', layers: 96);
    }
    bench.run(inputs, (f) => air.add(f, values));
    return c.plan;
  }

  static final _lights = Uint8List(768 * 16);
  static final _maps = Float32List(28);
  static const _texels = BufferTextureRef(BufferRef('texels'));
}

Float32List _block(FramePlan p) {
  final d = p.passes.first as DispatchPlan;
  final bytes = p.frameBlocks[d.resources.blocks['Fog']!]!;
  return bytes.buffer.asFloat32List(bytes.offsetInBytes, 128);
}

void main() {
  final records = modPrograms();

  test('the passes bind what their programs declare', () {
    final plain = _Frames().next();
    expect(plain.passes, hasLength(5));
    final shaped = (_Frames()..values.shafts = 3).next();
    expect(shaped.passes, hasLength(5));
    final hazy = _Frames().next(haze: true);
    expect(hazy.passes, hasLength(5));
    for (final p in [...plain.passes, ...shaped.passes, ...hazy.passes]) {
      final (id, r) = switch (p) {
        DispatchPlan() => (p.shader, p.resources),
        RenderPassPlan() => (
          p.draws.single.pixel!,
          p.draws.single.pixelResources,
        ),
      };
      final record = records[id]!;
      expect(r.blocks.keys.toSet(), {for (final b in record.blocks) b.name});
      expect(r.textures.keys.toSet(), {
        for (final t in record.textures) t.name,
      });
      expect(r.storage.keys.toSet(), record.storage.keys.toSet());
      final names = r.textures.keys.toList();
      for (final b in (record.json['bindings']! as List).cast<Map>()) {
        if (b['sampler'] case final int s) expect(names[s], b['name']);
      }
      for (final b in record.blocks) {
        expect(b.rows, switch (b.name) {
          'Fog' => 37,
          'LookSky' => 9,
          _ => 768,
        }, reason: '$id ${b.name}');
      }
    }
  });

  test("the rows of the sun's own maps are the block of the shader", () {
    final text = File(
      'shaders/Vibrant/bodies/fog_inject.glsl',
    ).readAsStringSync();
    final block = text.split('uniform SunMaps {')[1].split('}')[0];
    var rows = 0;
    for (final m in RegExp(r'vec4 \w+(?:\[(\d)\])?;').allMatches(block)) {
      rows += int.parse(m[1] ?? '1');
    }
    expect(rows, 7);
    expect(LookLight().sunMaps, isNull);
  });

  const effects = '../../../../packages/mcsm_look_scene/shaders/effects/bodies';

  // The types and sizes of the members of the block [name].
  List<String> members(String path, String name) => [
    for (final m
        in RegExp(r'^\s+(u?vec4) \w+(\[\d+\])?;', multiLine: true).allMatches(
          File(
            path,
          ).readAsStringSync().split('uniform $name {')[1].split('}')[0],
        ))
      '${m[1]}${m[2] ?? ''}',
  ];

  test('the light list of the shader is the one of the mesh programs', () {
    expect(members('shaders/Vibrant/bodies/fog_inject.glsl', 'LightList'), [
      for (final size in ['128', '128', '128', '128', '256']) 'uvec4[$size]',
    ]);
    final list = File(
      '$effects/buffer_light_env_data_high.glsl',
    ).readAsStringSync();
    expect(
      [for (final m in RegExp(r'uvec4 \w+\[(\d+)\]').allMatches(list)) m[1]],
      ['128', '128', '128', '128', '256'],
    );
  });

  test('the glowing blocks of the shader are those of the mesh program', () {
    final block = members('$effects/sunlit_lamps.glsl', 'Lamps');
    expect(block, [
      'vec4',
      'vec4[32]',
      'vec4[32]',
      'vec4[32]',
      'vec4[32]',
      'uvec4[432]',
    ]);
    expect(members('shaders/Vibrant/bodies/fog_inject.glsl', 'Lamps'), block);
  });

  test('the fog is laid over the scene, which the alpha scales', () {
    final pass = _Frames().next().passes.last as RenderPassPlan;
    expect(pass.colors.single.target, 'scene');
    expect(pass.colors.single.clear, isNull);
    expect(pass.draws.single.state.blends.single.color, [
      'one',
      'srcAlpha',
      'add',
    ]);
  });

  test('a strong colour of the fog shows in light of another hue', () {
    const night = [0.02, 0.04, 0.1];
    List<double> of(List<double> colour) {
      final v = FogValues()..colour = colour;
      return [for (var i = 0; i < 3; i++) v.inLight(night, i)];
    }

    expect(of(const [1, 1, 1]), night);
    expect(of(const [2, 2, 2]), [0.04, 0.08, 0.2]);
    final red = of(const [1, 0, 0]);
    expect(red[0], closeTo(0.0406, 1e-9));
    expect(red.sublist(1), [0, 0]);
    expect(of(const [0, 0, 0]), [0, 0, 0]);
  });

  test('the history starts once and again after a frame without the fog', () {
    final frames = _Frames();
    double keep(FramePlan p) => _block(p)[19];
    final a = frames.next();
    expect(keep(a), 0);
    final b = frames.next();
    // The first frame has three times the samples of the second one.
    expect(keep(b), 0.75);
    // The froxels change places in every frame, thus the passes of the frame
    // before the last one come back.
    final again = frames.next();
    for (var i = 0; i < a.passes.length; i++) {
      expect(again.passes[i], same(a.passes[i]));
    }
    var c = b;
    for (var i = 0; i < 9; i++) {
      c = frames.next();
      // Each slice gets its light in the frames after a cut.
      expect(_block(c)[11], 0);
    }
    for (var i = 0; i < 10; i++) {
      c = frames.next();
    }
    // Then each slice takes its turn every second frame and keeps the light of
    // two frames.
    expect(keep(c), closeTo(0.92 * 0.92, 0.01));
    final turn = _block(c)[11];
    expect(turn, anyOf(1, 2));
    expect(_block(frames.next())[11], 3 - turn);
    expect(frames.next(light: false).passes, isEmpty);
    expect(keep(frames.next()), 0);
  });

  test('the depth of a scene that the look lights anew is 0 at the camera', () {
    // The columns of the grid would else end at the nearest thing.
    expect(_block(_Frames().next())[15], 0);
    final p = _Frames().next(relit: true);
    expect(_block(p)[15], 1);
    expect([
      for (final d in p.passes.whereType<DispatchPlan>()) d.shader,
    ], contains(startsWith('Vibrant/fog_inject_maps')));
  });

  test('the grid follows the option', () {
    TargetSpec? grid(Map<String, Object?> prefs) =>
        _Frames(prefs).next().targets['look.fogScatterA'];
    expect(grid(const {})!.width, 160);
    expect(grid(const {vibrantShaftsKey: 'high'})!.width, 240);
    expect(grid(const {vibrantShaftsKey: 'off'}), isNull);
    expect(grid(const {FrameLooks.noVolumesKey: '1'}), isNull);
    final spec = grid(const {})!;
    expect((spec.layers, spec.volume, spec.storage), (64, true, true));
  });

  test('a scene with fog near the camera has denser air', () {
    final v = FogValues()
      ..density = 0.002
      ..sceneShare = 0.5;
    expect(v.scatteringOf(0, 0, 0), 0.002);
    expect(v.scatteringOf(0.02, 0, 1), closeTo(0.002 + 0.01 * math.ln2, 1e-9));
    expect(v.scatteringOf(0.02, 150, 1), lessThan(0.0025));
    expect(v.scatteringOf(10, 0, 1), 0.014);
  });

  test('a scene takes the values of its group', () {
    FogValues of(String scene) => VibrantValues.read(
      (file) => File('../../look/$file').readAsStringSync(),
      scene,
      displayValues: false,
    ).fog;
    const unlisted = 'adv_unlisted';
    expect(of(unlisted).sun, 1);
    // The air of a room with windows adds beams alone, also with a fog of the
    // scene.
    final room = of('adv_orderHallTreasureRoom201');
    expect(room.scatteringOf(0.1, 0, 1), room.density);
    expect(room.hides, 0);
    expect(room.even, lessThan(0.5));
    expect(of('adv_keyArt201').density, lessThan(of(unlisted).density));
    // The lamps of a night have a stronger halo than those of a scene without
    // a mood.
    expect(of('adv_beaconTownAlley').lamps, greaterThan(of(unlisted).lamps));
    expect(of('adv_beaconTown').set('no_value', 1), isFalse);
  });

  test('the ground is at the lowest height of the camera in a scene', () {
    final frames = _Frames();
    double ground(double y, String scene) =>
        _block(frames.next(height: y, scene: scene))[42];
    expect(ground(20, 'adv_one'), 20);
    expect(ground(2, 'adv_one'), 2);
    expect(ground(20, 'adv_one'), 2);
    expect(ground(20, 'adv_two'), 20);
  });
}
