import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';
import 'package:test/test.dart';

FramePlan _frame(VibrantSky sky, SkyValues values, {bool disc = true}) {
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
    ..[FrameInput.sceneColour] = const TargetTexture('scene')
    ..[FrameInput.depth] = const TargetTexture('depth');
  if (disc) f.light.disc[1] = 1;
  sky.add(f, values);
  return c.plan;
}

void main() {
  test('a mood without a sky adds no pass', () {
    expect(_frame(VibrantSky(), SkyValues()).passes, isEmpty);
  });

  test('the draw gives its program the block that it declares', () {
    final values = SkyValues()
      ..halo = 2
      ..haze = 0.5
      ..hazeFrom = 30;
    final plan = _frame(VibrantSky(), values);
    final draw = (plan.passes.single as RenderPassPlan).draws.single;
    final record = ShaderRecord(
      (programRecords('shaders')[draw.pixel!]! as Map).cast<String, Object?>(),
      null,
    );
    final block = draw.pixelResources.blocks['Sky']!;
    expect(record.blocks.single.name, 'Sky');
    expect(draw.pixelResources.textures.keys, ['depth']);
    final f = Float32List.sublistView(plan.frameBlocks[block]!);
    expect(f.length, record.blocks.single.rows * 4);
    expect(f.sublist(12, 16), [0, 1, 0, 2]);
    // Half of the light is left after 100 metres.
    expect(f[27] * 100, closeTo(0.6931, 1e-3));
    expect(f[28], 30);
  });

  test('a scene without a disc has no glow', () {
    final plan = _frame(VibrantSky(), SkyValues()..halo = 2, disc: false);
    final draw = (plan.passes.single as RenderPassPlan).draws.single;
    final block = draw.pixelResources.blocks['Sky']!;
    final f = Float32List.sublistView(plan.frameBlocks[block]!);
    expect(f[15], 0);
  });
}
