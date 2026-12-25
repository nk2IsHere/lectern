import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

import 'programs.dart';

const _values = '../../look';

/// Frames of a look over targets of the test's own.
class _Frames {
  _Frames(
    Map<String, Object?> prefs, {
    this.displayValues = false,
    this.scene = 'adv_beaconTown',
  }) {
    look.optionsChanged(prefs);
  }

  final look = VibrantLook(_values).open();
  final bool displayValues;
  final String scene;
  final inputs = LookInputs();
  final slots = FrameSlots();
  final screens = DrawKeep();
  int _frame = 0;

  FramePlan next({int width = 3840, int height = 2160}) {
    final c = FrameContext(
      ShaderIndex.empty(const FolderSource('none')),
      width: width,
      height: height,
      screens: screens,
      slots: slots,
    );
    for (final t in ['scene', 'glow', 'graded']) {
      c.target(t, TargetSpec(width, height, 'R16G16B16A16_FLOAT'));
    }
    inputs
      ..begin(
        c,
        frame: _frame++,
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
      ..displayValues = displayValues
      ..[FrameInput.sceneColour] = const TargetTexture('scene')
      ..[FrameInput.glowMask] = const TargetTexture('glow');
    look
      ..beforePost(inputs)
      ..compose(inputs, c.renderPass('compose', const [Attachment('graded')]));
    expect(c.warnings, isEmpty);
    return c.plan;
  }
}

void main() {
  final records = modPrograms();

  /// Checks that [r] gives program [id] what it declares and no more.
  void bound(String id, StageResources r) {
    final record = records[id]!;
    expect(r.blocks.keys.toSet(), {for (final b in record.blocks) b.name});
    expect(r.textures.keys.toSet(), {for (final t in record.textures) t.name});
    expect(r.storage.keys.toSet(), record.storage.keys.toSet());
    final registers = {
      for (final b in (record.json['bindings']! as List).cast<Map>())
        if (b['sampler'] case final int s) b['name']: s,
    };
    for (final (i, name) in r.textures.keys.indexed) {
      expect(registers[name], i, reason: '$id $name');
      expect(r.samplers, contains(i));
    }
  }

  for (final (name, prefs, passes) in [
    ('every pass', const <String, Object?>{}, 15),
    ('no bloom', const {vibrantBloomKey: '0'}, 3),
    ('no adaptation', const {vibrantAdaptationKey: '0'}, 13),
  ]) {
    test('$name binds what its programs declare', () {
      for (final displayValues in [false, true]) {
        final plan = _Frames(prefs, displayValues: displayValues).next();
        expect(plan.passes, hasLength(passes));
        for (final p in plan.passes) {
          if (p is DispatchPlan) {
            bound(p.shader, p.resources);
          } else if (p is RenderPassPlan) {
            bound(p.draws.single.pixel!, p.draws.single.pixelResources);
          }
        }
      }
    });
  }

  test('a steady view gives the same passes and starts its history once', () {
    final frames = _Frames(const {});
    double reset(FramePlan p) {
      final d = p.passes.whereType<DispatchPlan>().first;
      final block = d.resources.blocks['Exposure']!;
      final bytes = p.frameBlocks[block]!;
      return bytes.buffer.asFloat32List(bytes.offsetInBytes, 16)[3];
    }

    final a = frames.next();
    expect(reset(a), 1);
    final b = frames.next();
    expect(reset(b), 0);
    for (var i = 0; i < a.passes.length; i++) {
      expect(b.passes[i], same(a.passes[i]));
    }
  });

  test('lamps end at white but in the extended range', () {
    for (final (extended, most) in [(false, 1.1), (true, 6.0)]) {
      // A scene whose lamps have a core.
      final frames = _Frames(const {}, scene: 'adv_townFair')
        ..inputs.extendedRange = extended;
      final plan = frames.next();
      final draw = (plan.passes.last as RenderPassPlan).draws.single;
      expect(draw.pixel, 'Vibrant/compose_glow.frag');
      final bytes = plan.frameBlocks[draw.pixelResources.blocks['Compose']!]!;
      final row = bytes.buffer.asFloat32List(bytes.offsetInBytes + 48, 2);
      expect(row[1], closeTo(most, 1e-6));
    }
  });

  test('the bloom chain starts at half the size of the view', () {
    final frames = _Frames(const {});
    final sizes = [
      for (final MapEntry(:key, :value) in frames.next().targets.entries)
        if (key.startsWith('look.bloom')) (value.width, value.height),
    ];
    expect(sizes, hasLength(VibrantPasses.levels + 1));
    expect(sizes.first, (1920, 1080));
    expect(sizes[VibrantPasses.levels - 1], (60, 33));
    // The squares of the bloom, 135 down the height of the view.
    expect(sizes.last, (240, 135));
    // A small view keeps every level at a pixel or more.
    expect(
      frames.next(width: 40, height: 16).targets['look.bloom5']!.height,
      1,
    );
  });
}
