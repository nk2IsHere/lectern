import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

class _Look extends FrameLook {
  @override
  String get id => 'test';

  @override
  FrameLookPasses open() => _Passes();
}

class _Passes extends FrameLookPasses {
  final seen = <Map<String, Object?>>[];

  @override
  void optionsChanged(Map<String, Object?> prefs) => seen.add(prefs);

  @override
  void compose(LookInputs f, RenderPassPlan into) {}
}

class _Set extends PassSet {
  @override
  Iterable<String> get warnings => const [];

  @override
  FramePlan? build(FrameSource source) => null;
}

CameraState _camera(
  String agent, {
  List<double> position = const [0, 0, 0],
  List<double> rotation = const [0, 0, 0, 1],
  double exposure = 0,
}) => CameraState(
  agent: agent,
  keys: (k) => k == 'Exposure' ? exposure : null,
  position: position,
  rotation: rotation,
  fovDegrees: 50,
  near: 0.1,
  far: 100,
);

void main() {
  tearDown(FrameLooks.clear);

  test(
    'a builder has a look only while its option selects a registered one',
    () {
      final set = _Set();
      final on = RenderPrefs.fromPrefs(const {FrameLooks.key: 'test'});
      set.prefs = on;
      expect(set.look, isNull);

      FrameLooks.register(_Look());
      set.prefs = on;
      final slot = set.look!;
      set.prefs = RenderPrefs.fromPrefs(const {
        FrameLooks.key: 'test',
        'Test - Option': '1',
      });
      expect(set.look, same(slot));
      expect((slot.passes as _Passes).seen.last['Test - Option'], '1');

      set.prefs = const RenderPrefs();
      expect(set.look, isNull);
    },
  );

  test('a cut is another camera, a jump or a sharp turn', () {
    final cut = CameraCut();
    expect(cut.next(_camera('a')), isTrue);
    expect(cut.next(_camera('a', position: const [1, 0, 0])), isFalse);
    expect(cut.next(_camera('a', position: const [9, 0, 0])), isTrue);
    expect(cut.next(_camera('a', position: const [9, 0, 0])), isFalse);
    // A half turn about y.
    const turned = [0.0, 1.0, 0.0, 0.0];
    expect(
      cut.next(_camera('a', position: const [9, 0, 0], rotation: turned)),
      isTrue,
    );
    expect(
      cut.next(_camera('b', position: const [9, 0, 0], rotation: turned)),
      isTrue,
    );
  });

  test('the history starts again at a cut, a new scene and after a gap', () {
    final slots = FrameSlots();
    final inputs = LookInputs();
    bool reset(int frame, String scene, String camera) {
      inputs.begin(
        FrameContext(
          ShaderIndex.empty(FolderSource('none')),
          width: 64,
          height: 32,
          slots: slots,
        ),
        frame: frame,
        scene: scene,
        camera: _camera(camera, exposure: 1.5),
        step: 1 / 60,
      );
      return inputs.reset;
    }

    expect(reset(0, 'adv_one.scene', 'a'), isTrue);
    expect(reset(1, 'adv_one.scene', 'a'), isFalse);
    expect(inputs.scene, 'adv_one');
    expect(inputs.exposureStops, 1.5);
    expect(reset(2, 'adv_one.scene', 'b'), isTrue);
    expect(reset(3, 'adv_two.scene', 'b'), isTrue);
    expect(reset(4, 'adv_two.scene', 'b'), isFalse);
    expect(reset(6, 'adv_two.scene', 'b'), isTrue);
  });

  test('a steady frame gives the same draws, with the bytes of its blocks', () {
    final slots = FrameSlots(), screens = DrawKeep();
    final inputs = LookInputs();
    FramePlan frame(int n, double value) {
      final c = FrameContext(
        ShaderIndex.empty(FolderSource('none')),
        width: 64,
        height: 32,
        screens: screens,
        slots: slots,
      );
      inputs.begin(
        c,
        frame: n,
        scene: 'adv_one.scene',
        camera: _camera('a'),
        step: 1 / 60,
      );
      inputs.draw(
        'pass',
        'Test/pass.frag',
        target: inputs.target('out', 32, 16, 'R11G11B10_FLOAT'),
        blocks: {
          'Values': inputs.block(
            'test values',
            Float32List.fromList([value]).buffer.asUint8List(),
          ),
        },
        textures: {'exposure': inputs[FrameInput.exposure]!},
      );
      return c.plan;
    }

    final a = frame(0, 1), b = frame(1, 2);
    final pass = a.passes.single as RenderPassPlan;
    expect(pass.name, 'look.pass');
    expect(a.targets.keys, containsAll(['look.out', 'look.exposure']));
    expect(b.passes.single, same(pass));
    final block = pass.draws.single.pixelResources.blocks['Values']!;
    expect(Float32List.sublistView(b.frameBlocks[block]!), [2]);
  });

  test('a draw of instances stays the same object while it binds the same', () {
    final slots = FrameSlots(), inputs = LookInputs();
    const maps = {'depth': TargetTexture('depth')};
    DrawPlan draw(int n, double value, {int count = 3, bool add = false}) {
      final c = FrameContext(
        ShaderIndex.empty(FolderSource('none')),
        width: 64,
        height: 32,
        slots: slots,
      )..target('scene', const TargetSpec(48, 24, 'R11G11B10_FLOAT'));
      inputs.begin(
        c,
        frame: n,
        scene: 'adv_one.scene',
        camera: _camera('a'),
        step: 0,
      );
      final block = inputs.block(
        'instances',
        Float32List.fromList([value]).buffer.asUint8List(),
      );
      inputs.drawInstances(
        'dots',
        'Test/dots.vert',
        'Test/dots.frag',
        count,
        target: const TargetTexture('scene'),
        vertexBlocks: {'Values': block},
        blocks: {'Values': block},
        textures: maps,
        add: add,
      );
      final plan = c.plan, pass = plan.passes.single as RenderPassPlan;
      expect(pass.name, 'look.dots');
      // The texels of the target stay.
      expect(pass.colors.single.clear, isNull);
      expect(pass.depth, isNull);
      expect(Float32List.sublistView(plan.frameBlocks[block]!), [value]);
      return pass.draws.single;
    }

    final a = draw(0, 1);
    final g = a.geometry as ScreenGeometry;
    expect((g.vertexCount, g.instances), (4, 3));
    expect(a.viewport, [0, 0, 48, 24, 0, 1]);
    expect(a.state.blends.single.color, ['one', 'invSrcAlpha', 'add']);
    expect(draw(1, 2), same(a));
    expect((draw(2, 2, count: 5).geometry as ScreenGeometry).instances, 5);
    expect(draw(3, 2, add: true).state.blends.single.color, [
      'one',
      'one',
      'add',
    ]);
  });
}
