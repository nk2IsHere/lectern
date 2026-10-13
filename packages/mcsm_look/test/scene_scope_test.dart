import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

// Episode M0b (Task 1): an episode slice tags every 3D agent with its scene;
// a look is one scene's — its lights and its scene agent.
void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  Map<String, Object?> light(String name, String? scene, double i) => {
    'name': name,
    'kind': 'light',
    'skeleton': null,
    'scene': ?scene,
    'keys': {'Light Intensity': i},
  };
  Map<String, Object?> sceneAgent(String name, String? tag, double fog) => {
    'name': name,
    'kind': 'scene',
    'skeleton': null,
    'scene': ?tag,
    'keys': {'Fog Near Plane': fog},
  };

  test('an episode slice: one scene\'s lights and scene look', () {
    fx.json('manifest.json', {
      'scene': 'a.scene',
      'scenes': [
        {'name': 'a.scene', 'kind': '3d'},
        {'name': 'b.scene', 'kind': '3d'},
        {'name': 'ui_x.scene', 'kind': 'ui'},
      ],
      'agents': [
        sceneAgent('a.scene', 'a.scene', 1),
        light('sun', 'a.scene', 1),
        sceneAgent('b.scene', 'b.scene', 2),
        light('sun', 'b.scene', 2),
        light('lamp', 'b.scene', 3),
        light('uiLight', 'ui_x.scene', 9),
      ],
    });
    final slice = SliceIndex(fx.path);
    Object? v(SliceAgent a, String key) => slice.agentValueOf(a, key);
    final b = readLights(
      slice,
      (n, k) => v(slice.agent(n, scene: 'b.scene')!, k),
      scene: 'b.scene',
    );
    expect(
      [for (final l in b) (l.name, l.intensity)],
      [('sun', 2), ('lamp', 3)],
    );
    final look = SceneLook.read(
      slice,
      (n, k) => v(slice.agent(n, scene: 'b.scene')!, k),
      scene: 'b.scene',
    );
    expect(look.fogNear, 2);
  });

  test('a single-scene slice: untagged lights, the first scene agent', () {
    fx.json('manifest.json', {
      'scene': 'a.scene',
      'agents': [
        sceneAgent('a.scene', null, 1),
        light('sun', null, 1),
        sceneAgent('ui_x.scene', 'ui_x.scene', 5),
        light('uiLight', 'ui_x.scene', 9),
      ],
    });
    final slice = SliceIndex(fx.path);
    Object? v(String n, String k) => slice.agentValue(n, k);
    expect(readLights(slice, v).map((l) => l.name), ['sun']);
    expect(SceneLook.read(slice, v).fogNear, 1);
  });
}
