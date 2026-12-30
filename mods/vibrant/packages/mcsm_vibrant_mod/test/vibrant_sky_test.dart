import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

import 'look_bench.dart';
import 'programs.dart';

FramePlan _frame(SkyValues values, {bool displayValues = false}) {
  final c = FrameContext(
    ShaderIndex.empty(const FolderSource('none')),
    width: 1920,
    height: 1080,
    screens: DrawKeep(),
    slots: FrameSlots(),
  )..target('scene', const TargetSpec(1920, 1080, 'R11G11B10_FLOAT'));
  final f = LookInputs()
    ..begin(
      c,
      frame: 0,
      scene: 'adv_one.scene',
      camera: CameraState(
        agent: 'cam',
        keys: (k) => null,
        position: const [0, 0, 0],
        rotation: const [0, 0, 0, 1],
        fovDegrees: 50,
        near: 0.1,
        far: 1000,
      ),
      step: 1 / 60,
    )
    ..displayValues = displayValues
    ..[FrameInput.sceneColour] = const TargetTexture('scene')
    ..[FrameInput.depth] = const TargetTexture('depth');
  if (values.paintOf('adv_one') case final sky?) {
    f.light.sky = SkyPaint.of(sky)..aim(0, 1, 0, shown: true);
  }
  LookBench().run(f, (f) => VibrantAir().add(f, FogValues()));
  return c.plan;
}

void main() {
  test('a mood without a haze adds no pass', () {
    expect(_frame(SkyValues()).passes, isEmpty);
    expect(_frame(SkyValues()..share = 1).passes, isEmpty);
  });

  test('the draw gives its program the blocks that it declares', () {
    final plan = _frame(SkyValues()..haze = 0.5);
    final draw = (plan.passes.single as RenderPassPlan).draws.single;
    final record = modPrograms()[draw.pixel!]!;
    expect(record.blocks.map((b) => b.name), {'Sky', 'LookSky'});
    expect(draw.pixelResources.blocks.keys, {'Sky', 'LookSky'});
    expect(draw.pixelResources.textures.keys, ['depth']);
    final block = draw.pixelResources.blocks['Sky']!;
    final rows = {for (final b in record.blocks) b.name: b.rows};
    expect(plan.frameBlocks[block]!.length, rows['Sky']! * 16);
    expect(SkyValues().paintOf(''), isNull);
    expect(
      SkyPaint.of((SkyValues()..haze = 1).paintOf('')!).bytes.length,
      rows['LookSky']! * 16,
    );
  });

  test(
    'a scene of display values turns into linear light in the same draw',
    () {
      final programs = modPrograms();
      for (final (haze, textures) in [
        (0.0, ['source']),
        (0.5, ['depth', 'source']),
      ]) {
        final plan = _frame(SkyValues()..haze = haze, displayValues: true);
        final pass = plan.passes.single as RenderPassPlan;
        final draw = pass.draws.single;
        expect(pass.colors.single.target, 'look.${VibrantAir.light}');
        expect(draw.pixelResources.textures.keys, textures);
        expect(draw.pixelResources.textures['source'], isA<TargetTexture>());
        expect(
          programs[draw.pixel!]!.textures.map((t) => t.name).toSet(),
          textures.toSet(),
        );
      }
    },
  );

  test('the haze and the sides follow their names', () {
    final values = SkyValues()
      ..haze = 0.5
      ..hazeFrom = 30
      ..warmWidth = 90;
    final sky = SkyPaint.of(values.paintOf('')!);
    // Half of the light is left after 100 metres, and half of the warm colour
    // at a right angle to the sun.
    expect(sky.values[14] * 100, closeTo(0.6931, 1e-3));
    expect(sky.values[15], 30);
    expect(sky.values[12], closeTo(1, 1e-6));
  });

  test('the light takes the hue of the sky and keeps its brightness', () {
    final v = SkyValues()
      ..share = 1
      ..light = 1
      ..zenith = const [0, 0, 1]
      ..horizon = const [0, 0, 1];
    final own = v.tinted(const [1, 1, 1], v.zenith, 1);
    expect(own[0], 0);
    expect(0.11 * own[2], closeTo(1, 1e-9));
    expect(v.tint, own);
    expect((SkyValues()..light = 1).tint, [1, 1, 1]);
  });
}
