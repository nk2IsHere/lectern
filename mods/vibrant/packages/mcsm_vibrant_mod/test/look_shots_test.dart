import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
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

  test('a case holds while one of its agents is visible', () {
    String text(String file) =>
        'adv_a: {mood: m}\n'
        "adv_a/storm: {while: ['storm*'], fog: {density: 1}}\n"
        'adv_b/2: {camera: cam, at: [0, 0, 0], toward: [0, 0, 1]}\n';
    final cases = LookLayers.casesOf(text, 'adv_A');
    expect(cases.keys, ['adv_a/storm']);
    expect(LookLayers.casesOf(text, 'adv_b'), isEmpty);
    expect(LookLayers.shotsOf(text, 'adv_a'), isEmpty);
    SceneAgent agent(String name, {bool visible = true}) => SceneAgent(
      name: name,
      keys: (_) => null,
      position: Float32List(3),
      rotation: Float32List(4),
      world: Float32List(16),
      visible: visible,
    );
    String? of(SceneAgent a) => LookShots.caseOf(cases, [a], null);
    expect(of(agent('stormA')), 'adv_a/storm');
    expect(of(agent('a_stormA')), isNull);
    expect(of(agent('stormA', visible: false)), isNull);
  });

  test('a case holds while the camera stands on its ground', () {
    String text(String file) =>
        'adv_a: {mood: m}\n'
        'adv_a/yard: {within: [-10, 0, 10, 20], fog: {density: 1}}\n';
    final cases = LookLayers.casesOf(text, 'adv_a');
    String? at(double x, double z) => LookShots.caseOf(cases, [], [x, 5, z]);
    expect(at(0, 10), 'adv_a/yard');
    expect(at(0, 21), isNull);
    expect(at(-11, 10), isNull);
    expect(LookShots.caseOf(cases, [], null), isNull);
  });

  test('a case of a fight holds in a free fight alone', () {
    String text(String file) =>
        'adv_a: {mood: m}\n'
        'adv_a/fight: {fight: true, fog: {density: 1}}\n'
        'adv_a/yard: {within: [-10, 0, 10, 20], fog: {density: 1}}\n';
    final cases = LookLayers.casesOf(text, 'adv_a');
    const at = [0.0, 5.0, 10.0];
    expect(LookShots.caseOf(cases, [], at, fight: true), 'adv_a/fight');
    expect(LookShots.caseOf(cases, [], at), 'adv_a/yard');
  });

  test('a case that shows another place has the values of that place', () {
    String read(String file) => switch (file) {
      'scenes.yml' =>
        'adv_a: {mood: m, fog: {density: 1, sun: 5}}\n'
            'adv_a/b: {while: [group_b], like: adv_b, fog: {start: 3}}\n'
            'adv_b: {mood: n, fog: {density: 2}}\n',
      'moods/m.yml' => 'fog: {sun: 4}',
      'moods/n.yml' => 'fog: {sun: 7}',
      _ => '',
    };
    final own = LookLayers.read(read, 'adv_a', displayValues: true);
    final at = LookLayers.read(read, 'adv_a/b', displayValues: true);
    Object? value(LookLayers l, String name) => l.values()['fog.$name']?.$1;
    expect((own.mood, value(own, 'density'), value(own, 'sun')), ('m', 1, 5));
    expect((at.mood, value(at, 'density'), value(at, 'sun')), ('n', 2, 7));
    expect(value(at, 'start'), 3);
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
