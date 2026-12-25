import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

import 'programs.dart';

/// Frames of the look with the weather of the edits [weather].
class _Frames {
  _Frames(String weather, {this.fogs = true, this.displayValues = false}) {
    final folder = Directory.systemTemp.createTempSync('weather');
    addTearDown(() => folder.deleteSync(recursive: true));
    final edits = File('${folder.path}/edits.yml')
      ..writeAsStringSync('scenes: {adv_beaconTown: {$weather}}');
    look = VibrantLook('../../look', edits: edits.path).open()
      ..optionsChanged({if (!fogs) vibrantShaftsKey: 'off'});
  }

  late final FrameLookPasses look;
  final bool fogs, displayValues;
  final inputs = LookInputs();
  final slots = FrameSlots();
  final screens = DrawKeep();
  int _frame = 0;

  FramePlan next({double step = 1 / 60, double light = 1}) {
    final c = FrameContext(
      ShaderIndex.empty(const FolderSource('none')),
      width: 1920,
      height: 1081,
      screens: screens,
      slots: slots,
    );
    for (final t in ['scene', 'graded']) {
      c.target(t, const TargetSpec(1920, 1081, 'R16G16B16A16_FLOAT'));
    }
    inputs
      ..begin(
        c,
        frame: _frame++,
        scene: 'adv_beaconTown.scene',
        camera: CameraState(
          agent: 'cam',
          keys: (k) => null,
          position: const [0, 0, 0],
          rotation: const [0, 0, 0, 1],
          fovDegrees: 50,
          near: 0.1,
          far: 100,
        ),
        step: step,
      )
      ..displayValues = displayValues
      ..displayOutput = displayValues
      ..[FrameInput.sceneColour] = const TargetTexture('scene')
      ..[FrameInput.depth] = const TargetTexture('depth')
      ..[FrameInput.shadowMaps] = const TargetTexture('maps')
      ..[FrameInput.shadowCascades] = _texels
      ..[FrameInput.lightGrid] = const TargetTexture('grid')
      ..[FrameInput.lightGridSlices] = _texels
      ..light.list = _lights;
    inputs.light.sky =
        (SkyValues()
                ..share = 1
                ..sceneLight = 1)
              .paintOf('adv_beaconTown')!
          ..takeLight(light, light, light, step: step);
    inputs.light.ambient.fillRange(0, 3, 1);
    look.beforeOpaque(inputs);
    if (!displayValues) look.afterOpaque(inputs);
    look
      ..beforePost(inputs)
      ..compose(inputs, c.renderPass('compose', const [Attachment('graded')]));
    expect(c.warnings, isEmpty);
    return c.plan;
  }

  static final _lights = Uint8List(768 * 16);
  static const _texels = BufferTextureRef(BufferRef('texels'));
}

DrawPlan? _draw(FramePlan p, String name) => p.passes
    .whereType<RenderPassPlan>()
    .where((r) => r.name == 'look.$name')
    .firstOrNull
    ?.draws
    .single;

Float32List _floats(FramePlan p, Uint8List block) {
  final bytes = p.frameBlocks[block]!;
  return Float32List.fromList(
    bytes.buffer.asFloat32List(bytes.offsetInBytes, bytes.length ~/ 4),
  );
}

Float32List _weather(FramePlan p, [String name = 'weather']) =>
    _floats(p, _draw(p, name)!.pixelResources.blocks['Weather']!);

void main() {
  final records = modPrograms();
  const all = 'weather: {embers: 0.5, dust: 0.25, rain: 1, wind_speed: 4}';

  test('the values parse, clamp and are off by default', () {
    VibrantValues of(String own) => VibrantValues.read(
      (f) => f == 'scenes.yml'
          ? 'adv_a: {$own}'
          : File('../../look/$f').readAsStringSync(),
      'adv_a',
      displayValues: false,
    );
    final none = of('');
    expect(none.weather.any, isFalse);
    expect(none.fog.flash, 0);
    final v = of(
      'weather: {embers: 3, dust: -1, rain: 0.5, embers_size: 9, '
      'rain_colour: [1, 2, 3], wind_direction: -90, gusts: 2}, '
      'fog: {flash: 4}',
    );
    final w = v.weather;
    expect((w.embers, w.dust, w.rain, w.embersSize), (1, 0, 0.5, 0.5));
    expect((w.windDirection, w.gusts, v.fog.flash), (270, 1, 1));
    expect(w.rainColour, [1, 2, 3]);
    expect(w.any, isTrue);
    for (final wrong in ['snow: 1', 'rain: [1, 2, 3]', 'dust_colour: 1']) {
      expect(() => of('weather: {$wrong}'), throwsFormatException);
    }
  });

  test('a scene without weather has no pass and no target of it', () {
    // The scene of these frames has some of its own.
    final plan = _Frames(
      'weather: {embers: 0, dust: 0, rain: 0, wind_speed: 9, gusts: 1}',
    ).next();
    expect(
      plan.passes.map((p) => p.name),
      isNot(contains(contains('weather'))),
    );
    final wet = _Frames(all).next();
    expect(wet.passes, hasLength(plan.passes.length + 2));
    expect(wet.targets.keys, plan.targets.keys);
  });

  test('the draws bind what their programs declare', () {
    for (final (fogs, displayValues) in [
      (true, false),
      (false, false),
      (true, true),
    ]) {
      final frames = _Frames(all, fogs: fogs, displayValues: displayValues);
      final plan = frames.next();
      final fog = fogs && !displayValues;
      for (final name in ['weather', 'weatherGlow']) {
        final d = _draw(plan, name)!;
        expect(
          d.vertex,
          fog ? 'Vibrant/weather_fog.vert' : 'Vibrant/weather.vert',
        );
        for (final (id, r) in [
          (d.vertex, d.vertexResources),
          (d.pixel!, d.pixelResources),
        ]) {
          final record = records[id]!;
          expect(r.blocks.keys.toSet(), {
            for (final b in record.blocks) b.name,
          });
          expect(r.textures.keys.toSet(), {
            for (final t in record.textures) t.name,
          });
          expect(record.attributes, isEmpty);
          for (final b in record.blocks) {
            expect(b.rows * 16, plan.frameBlocks[r.blocks[b.name]!]!.length);
            if (b.name == 'Weather') expect(b.rows, VibrantWeather.rows);
          }
        }
      }
      expect(_weather(plan)[19], displayValues ? 1 : 0);
      expect(_weather(plan)[15], displayValues ? 1 : 0);
    }
  });

  test('one instanced draw has every kind and the bloom gets the embers', () {
    final plan = _Frames(all).next();
    int instances(String name) =>
        (_draw(plan, name)!.geometry as ScreenGeometry).instances;
    expect(instances('weather'), 600 + 300 + 1600);
    expect(instances('weatherGlow'), 600);
    final b = _weather(plan), glow = _weather(plan, 'weatherGlow');
    expect([b[31], b[35], b[39]], [600, 300, 1600]);
    // The first level of the bloom has half of the odd height.
    expect(glow[17], closeTo(1081 / 540, 1e-6));
    expect(glow[16], closeTo(b[16] * 1081 / 540, 1e-6));
    expect((b[58], glow[58]), (1, 0));
    final names = [for (final p in plan.passes) p.name];
    expect(
      names.indexOf('look.weatherGlow'),
      names.indexOf('look.bloomDown0') + 1,
    );
    expect(
      names.indexOf('look.weather'),
      lessThan(names.indexOf('look.bloomDown0')),
    );
    final rain = _Frames('weather: {rain: 1}').next();
    expect(_draw(rain, 'weather'), isNotNull);
    expect(_draw(rain, 'weatherGlow'), isNull);
  });

  test('the particles hold with the game and follow its time alone', () {
    final one = _Frames(all), other = _Frames(all);
    final a = one.next(step: 0.5), held = one.next(step: 0);
    expect(_weather(held), _weather(a));
    expect(_draw(held, 'weather'), same(_draw(a, 'weather')));
    for (var i = 0; i < 4; i++) {
      other.next(step: 0.125);
    }
    expect(_weather(other.next(step: 0)), _weather(a));
    final later = one.next(step: 0.5);
    expect(_weather(later), isNot(_weather(a)));
    expect(_draw(later, 'weather'), same(_draw(a, 'weather')));
    // The listing of another scene's passes takes no time.
    one.inputs.listing = true;
    one.next(step: 5);
    one.inputs.listing = false;
    expect(_weather(one.next(step: 0)), _weather(later));
  });

  test('the way of the wind is the sum of its speed', () {
    const h = 1e-4;
    for (final gusts in [0.0, 0.4, 1.0]) {
      for (var t = 0.0; t < 40; t += 1.7) {
        final speed = VibrantWeather.speedAt(t, gusts);
        expect(speed, inInclusiveRange(-1e-9, 2));
        final way =
            VibrantWeather.blown(t + h, gusts) -
            VibrantWeather.blown(t - h, gusts);
        expect(way / (2 * h), closeTo(speed, 1e-6));
      }
    }
  });

  test('the wind slants the rain towards its direction', () {
    final b = _weather(
      _Frames(
        'weather: {rain: 1, wind_speed: 13, wind_direction: 90, gusts: 0}',
      ).next(),
    );
    final s = math.sqrt1_2;
    expect(b[24], closeTo(s, 1e-6));
    expect(b[25], closeTo(-s, 1e-6));
    expect(b[26], closeTo(0, 1e-6));
  });

  test('lightning lights the fog, the dust and the rain by the share', () {
    List<double> ambient(FramePlan p) {
      final d = p.passes.whereType<DispatchPlan>().firstWhere(
        (d) => d.shader.startsWith('Vibrant/fog_inject'),
      );
      final b = _floats(p, d.resources.blocks['Fog']!);
      return [b[52], b[23], b[27], b[31]];
    }

    final still = _Frames('$all, fog: {flash: 0, ambient: 0.4}');
    final calm = ambient(still.next());
    expect(ambient(still.next(light: 5)), calm);
    expect(calm.sublist(1), [0, 0, 0]);

    final frames = _Frames('$all, fog: {flash: 0.5, ambient: 0.4}');
    final before = frames.next(), flash = frames.next(light: 5);
    expect(ambient(before), calm);
    // Half of the way from 1 to 5 more.
    expect(ambient(flash)[0], closeTo(3 * calm[0], 1e-5));
    expect(ambient(flash)[1], closeTo(2 * calm[0], 1e-5));
    final after = frames.next();
    expect(ambient(after)[0], closeTo(calm[0], 1e-6));
    expect(ambient(after)[1], closeTo(-2 * calm[0], 1e-5));
    expect(ambient(frames.next())[1], 0);
    final a = _weather(before), b = _weather(flash);
    expect(b[40], a[40]);
    expect(b[44], closeTo(3 * a[44], 1e-5));
    expect(b[48], closeTo(3 * a[48], 1e-5));
  });
}
