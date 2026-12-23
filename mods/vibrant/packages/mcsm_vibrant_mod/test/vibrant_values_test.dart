import 'dart:io';

import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

VibrantValues _read(
  Map<String, String> files,
  String scene, {
  bool displayValues = false,
}) => VibrantValues.read(
  (file) => files[file] ?? '',
  scene,
  displayValues: displayValues,
);

void main() {
  String shipped(String file) => File('../../look/$file').readAsStringSync();

  test('a scene takes the default, then its mood, then its own values', () {
    const files = {
      'scenes.yml': '''
adv_One: {mood: dusk, bloom: {strength: 3}}
adv_three: {light: {sun: 2}}
''',
      'moods/default.yml': '''
bloom: {strength: 1, threshold: 2}
light: {ambient: [1, 2, 3]}
''',
      'moods/dusk.yml': 'bloom: {strength: 2, threshold: 0.5}',
      'moods/baked_light.yml': 'bloom: {threshold: 7}',
    };
    final other = _read(files, 'adv_two');
    expect((other.strength, other.threshold, other.sun), (1, 2, 1));
    expect(other.ambient, [1, 2, 3]);
    final one = _read(files, 'adv_one', displayValues: true);
    expect((one.strength, one.threshold), (3, 0.5));
    expect(_read(files, 'adv_three').sun, 2);
    // Baked light has a mood of its own.
    expect(_read(files, 'adv_two', displayValues: true).threshold, 7);
  });

  test('a wrong value gives its place', () {
    for (final (files, place) in [
      (
        {'moods/default.yml': 'bloom: {size: 1}'},
        'moods/default.yml: bloom.size',
      ),
      (
        {'moods/default.yml': 'grade: {share: high}'},
        'moods/default.yml: grade.share',
      ),
      (
        {'scenes.yml': 'adv_one: {light: {ambient: [1]}}'},
        'scenes.yml: adv_one: light.ambient',
      ),
      ({'scenes.yml': 'adv_one: dusk'}, 'scenes.yml: adv_one'),
    ]) {
      expect(
        () => _read(files, 'adv_one'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(place),
          ),
        ),
      );
    }
  });

  test('each mood and each scene of the mod reads', () {
    final moods = {
      for (final f in Directory('../../look/moods').listSync())
        f.uri.pathSegments.last.replaceAll('.yml', ''),
    };
    final scenes = loadYaml(shipped('scenes.yml')) as Map;
    final used = {
      'default',
      'baked_light',
      for (final v in scenes.values) ?(v as Map)['mood'],
    };
    // Some moods have no scene yet. They are a start for the editor.
    expect(moods, containsAll(used));
    for (final mood in moods) {
      VibrantValues.read(
        (f) => f == 'scenes.yml' ? 'adv_a: {mood: $mood}' : shipped(f),
        'adv_a',
        displayValues: false,
      );
    }
    for (final scene in scenes.keys) {
      VibrantValues.read(shipped, '$scene', displayValues: false);
    }
  });

  test('a scene like another one has its values and its own over them', () {
    VibrantValues of(String own) => VibrantValues.read(
      (f) => switch (f) {
        'scenes.yml' =>
          'adv_a: {mood: day, light: {sun: 2, blocks: 3}}\nadv_b: $own\n',
        'moods/day.yml' => 'light: {rig: 0.5}',
        _ => '',
      },
      'adv_b',
      displayValues: true,
    );
    final v = of('{like: adv_a, light: {blocks: 1}}');
    expect((v.rig, v.sun, v.blocks), (0.5, 2, 1));
    expect(() => of('{like: adv_c}'), throwsFormatException);
  });

  test('another mood from the editor leaves the place of the scene alone', () {
    Map<String, Object?> of(String? edits) => LookLayers.read(
      (f) => switch (f) {
        'scenes.yml' =>
          'adv_a: {mood: day, sky: {haze: 3}, '
              'relight: {toward: [1, 0, 0], shade: 0.2}}\nadv_b: {like: adv_a}\n',
        'moods/day.yml' => 'sky: {haze: 1}',
        'moods/night.yml' => 'sky: {haze: 2}\nrelight: {shade: 0.5}',
        _ => '',
      },
      'adv_b',
      displayValues: false,
      edits: edits,
    ).values().map((k, v) => MapEntry(k, v.$1));
    expect(of(null)['sky.haze'], 3);
    expect(of('scenes: {adv_b: {mood: day}}')['sky.haze'], 3);
    for (final scene in ['adv_a', 'adv_b']) {
      final v = of('scenes: {$scene: {mood: night, fog: {density: 9}}}');
      expect(v['sky.haze'], 2);
      expect(v['relight.shade'], 0.5);
      expect(v['relight.toward'], [1, 0, 0]);
      expect(v['fog.density'], 9);
    }
  });

  test('a mood without a share of its own keeps the shipped grading', () {
    VibrantValues of(String scene, bool displayValues) =>
        VibrantValues.read(shipped, scene, displayValues: displayValues);
    expect(of('adv_any', true).grade, isNull);
    final v = of('adv_beaconTown', false);
    expect(v.grade!.share, v.gradeShare);
    // The builder compares the object.
    expect(v.grade, same(v.grade));
  });
}
