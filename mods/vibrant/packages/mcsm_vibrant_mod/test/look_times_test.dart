import 'dart:io';

import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// The day, the evening and the night of a mood.
void main() {
  const scenes = '''
adv_a: {mood: garden, sky: {haze: 3}, relight: {toward: [3, 4, 0]}}
adv_b: {mood: garden, time: night, sky: {haze: 4}}
adv_c: {mood: cellar}
''';
  String read(String f) => switch (f) {
    'scenes.yml' => scenes,
    'moods/garden.yml' =>
      'time: day\nlight: {sun: 2, sun_tint: [1, 1, 1]}\nsky: {share: 1, haze: 1}\n'
          'times: {night: {fog: {density: 9}}}',
    'moods/cellar.yml' => 'light: {sun: 0}',
    _ => '',
  };
  LookLayers of(String name, [String? edits]) =>
      LookLayers.read(read, name, displayValues: false, edits: edits);
  Object? at(LookLayers l, String key) => l.values()[key]?.$1;

  test('a night has less light, a moon and what the file has for it', () {
    final day = of('adv_a');
    expect((day.time, at(day, 'light.sun')), (LookTime.day, 2));
    final night = of('adv_a', 'scenes: {adv_a: {time: night}}');
    expect(night.time, LookTime.night);
    expect(at(night, 'light.sun'), closeTo(0.64, 1e-9));
    expect(at(night, 'sky.stars'), greaterThan(1));
    expect(at(night, 'fog.density'), 9);
    // The scene's own values belong to its day, but for the side of the sun.
    expect(at(night, 'sky.haze'), 1);
    final [x, y, z] = at(night, 'relight.toward')! as List;
    expect((x > 0, y > 0.6 && y < 0.7, z), (true, true, 0));
  });

  test('a scene that is made for the night keeps its values there', () {
    expect(at(of('adv_b'), 'sky.haze'), 4);
    final day = of('adv_b', 'scenes: {adv_b: {time: day}}');
    expect((at(day, 'sky.haze'), at(day, 'light.sun')), (1, 2));
  });

  test('a time has edits of its own, and a cellar has no times', () {
    const edits =
        'scenes: {adv_a: {time: night}}\n'
        'moods: {garden: {light: {sun: 4}}, garden/night: {fog: {start: 6}}}';
    expect(at(of('adv_a', edits), 'light.sun'), closeTo(1.28, 1e-9));
    expect(at(of('adv_a', edits), 'fog.start'), 6);
    expect(at(of('adv_b', edits), 'fog.start'), 6);
    expect(of('adv_a', edits).moodEntry, 'garden/night');
    final cellar = of('adv_c', 'scenes: {adv_c: {time: night}}');
    expect((cellar.time, at(cellar, 'light.sun')), (null, 0));
  });

  test('a time to another and back is the same light', () {
    const day = {
      'light.sun_tint': [1.2, 1.0, 0.8],
      'relight.sun': [2.0, 1.5, 1.0],
      'light.sun': 1.5,
    };
    final night = LookTimes.between(day, LookTime.day, LookTime.night);
    final flat = {
      for (final MapEntry(:key, :value) in night.entries)
        for (final e in (value! as Map).entries) '$key.${e.key}': e.value,
    };
    final back = LookTimes.between(flat, LookTime.night, LookTime.day);
    expect((back['light']! as Map)['sun'], closeTo(1.5, 1e-9));
    final sun = (back['relight']! as Map)['sun'] as List;
    for (final (i, v) in const [2.0, 1.5, 1.0].indexed) {
      expect(sun[i], closeTo(v, 1e-9));
    }
  });

  test('every mood of the mod reads at every time', () {
    for (final f in Directory('../../look/moods').listSync()) {
      final mood = f.uri.pathSegments.last.replaceAll('.yml', '');
      for (final t in LookTime.values) {
        VibrantValues.read(
          (f) => f == 'scenes.yml'
              ? 'adv_a: {mood: $mood, time: ${t.name}}'
              : File('../../look/$f').readAsStringSync(),
          'adv_a',
          displayValues: true,
        );
      }
    }
  });
}
