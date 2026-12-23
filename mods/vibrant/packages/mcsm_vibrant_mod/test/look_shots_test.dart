import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// The shots of a scene with a mood of their own.
void main() {
  const scenes = '''
adv_a: {mood: day, sky: {haze: 3}, relight: {toward: [1, 0, 0]}}
adv_a/2: {camera: cam, at: [10, 0, 0], toward: [0, 0, 1], mood: night, fog: {density: 7}}
adv_a/3: {camera: cam, at: [40, 0, 0], toward: [0, 0, 1], fog: {density: 8}}
''';
  String read(String f) => switch (f) {
    'scenes.yml' => scenes,
    'moods/day.yml' => 'sky: {haze: 1}',
    'moods/night.yml' => 'sky: {haze: 2}',
    _ => '',
  };
  Map<String, Object?> of(String name, [String? edits]) => LookLayers.read(
    read,
    name,
    displayValues: false,
    edits: edits,
  ).values().map((k, v) => MapEntry(k, v.$1));

  test('a shot covers the scene, and its mood that of the scene', () {
    final two = of('adv_a/2');
    expect((two['sky.haze'], two['fog.density']), (2, 7));
    expect(two['relight.toward'], [1, 0, 0]);
    final three = of('adv_a/3');
    expect((three['sky.haze'], three['fog.density']), (3, 8));
    expect(of('adv_a').containsKey('fog.density'), isFalse);
    const edits = 'scenes: {adv_a/3: {mood: night}, adv_a: {sky: {haze: 5}}}';
    expect(of('adv_a', edits)['sky.haze'], 5);
    expect(of('adv_a/3', edits)['sky.haze'], 2);
    expect(LookLayers.scenesOf(read, 'night'), 0);
  });

  test('a cut finds the shot that starts closest to its place', () {
    final shots = LookLayers.shotsOf(
      read,
      'adv_a',
      edits:
          'scenes: {adv_a/4: {camera: cam, at: [11, 0, 0], toward: [0, 0, 1]}}',
    );
    expect(shots.keys, ['adv_a/2', 'adv_a/3', 'adv_a/4']);
    String? at(
      double x, {
      String camera = 'cam',
      double fx = 0,
      double fz = 1,
    }) => LookShots.find(shots, camera, [x, 0, 0, fx, 0, fz]);
    expect(at(10.2), 'adv_a/2');
    expect(at(10.9), 'adv_a/4');
    expect(at(41), 'adv_a/3');
    expect(at(25), isNull);
    expect(at(10, camera: 'other'), isNull);
    expect(at(10, fx: 1, fz: 0), isNull);
  });

  test('a camera that goes on stays in its shot', () {
    final w = ShotWatch();
    bool at(String scene, double x) => w.next(scene, 'cam', x, 0, 0, 0, 0, 1);
    expect(at('adv_a', 0), isTrue);
    expect(at('adv_a', 1), isFalse);
    expect(at('adv_a', 30), isTrue);
    expect(w.start!.at, [30, 0, 0]);
    expect(at('adv_a', 31), isFalse);
    expect(w.start!.at, [30, 0, 0]);
    expect(at('adv_b', 31), isTrue);
  });
}
