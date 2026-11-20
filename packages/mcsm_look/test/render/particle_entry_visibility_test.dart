import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/particle_state.dart';
import 'package:test/test.dart';

/// A frame source of [agents] whose prop files are [props].
class _Source implements FrameSource {
  _Source(this.agents, this.props);
  @override
  final List<SceneAgent> agents;
  final Map<String, Map<String, Object?>> props;
  @override
  CameraState? get camera => null;
  @override
  KeyValue get sceneKeys =>
      (_) => null;
  @override
  double get step => 1 / 30;
  @override
  KeyValue? propKeys(String file) => switch (props[file]) {
    final p? => (k) => p[k],
    null => null,
  };
  @override
  GamePrefs? get prefs => null;
}

SceneAgent _agent(String name, KeyValue keys, {required bool visible}) =>
    SceneAgent(
      name: name,
      keys: keys,
      position: const [0, 0, 0],
      rotation: const [0, 0, 0, 1],
      world: Float32List.fromList([
        1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, //
      ]),
      visible: visible,
    );

SceneAgent _spark({required bool visible}) => _agent(
  'obj_sparkShulkerSnow01',
  (k) => switch (k) {
    'VFX Properties' => [
      {'file': 'fx_shulkerTrail.prop'},
    ],
    _ => null,
  },
  visible: visible,
);

void main() {
  // Ride C's shulker sparks are VFX groups whose fx_shulkerTrail entry keeps
  // `Emitter - Use Agent Visibility` false: Minecraft2.exe draws the trail
  // while the spark flies and nothing where the hidden spark is parked
  // (formats/s2/particles.md "VFX groups").
  test('a hidden VFX group\'s entries draw nothing', () {
    final props = {
      'module_vfx_group.prop': <String, Object?>{'Emitters - Enabled': true},
      'fx_shulkerTrail.prop': <String, Object?>{
        'Emitter - Enabled': false,
        'Emitter - Use Agent Visibility': false,
        'Emitter - Max Particles': 20,
      },
    };
    final particles = FrameParticles('/nonexistent');
    particles.step(_Source([_spark(visible: false)], props));
    final slot = particles.slots.values.single;
    expect(slot.emitter.visible, isFalse);
    particles.step(_Source([_spark(visible: true)], props));
    expect(slot.emitter.visible, isTrue);
  });

  // obj_destructibleTntBlock's explosion: entries of a group the agent's
  // group owns (`VFX Group Properties`) with Use Agent Visibility false burst
  // and draw when the block hides, in the exe as in the port.
  test('a hidden agent\'s owned groups\' entries keep drawing', () {
    final props = {
      'module_vfx_group.prop': <String, Object?>{'Emitters - Enabled': true},
      'fxg_explosionTNT.prop': <String, Object?>{
        'VFX Properties': [
          {'file': 'fx_explosionSmokeLight.prop'},
        ],
      },
      'fx_explosionSmokeLight.prop': <String, Object?>{
        'Emitter - Use Agent Visibility': false,
        'Emitter - Max Particles': 20,
      },
    };
    final block = _agent(
      'obj_destructibleTntBlock',
      (k) => switch (k) {
        'VFX Group Properties' => [
          {'file': 'fxg_explosionTNT.prop'},
        ],
        _ => null,
      },
      visible: false,
    );
    final particles = FrameParticles('/nonexistent');
    particles.step(_Source([block], props));
    expect(particles.slots.values.single.emitter.visible, isTrue);
  });
}
