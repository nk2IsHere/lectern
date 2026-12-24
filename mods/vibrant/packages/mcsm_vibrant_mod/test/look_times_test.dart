import 'dart:io';

import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// The day, the evening and the night of a mood.
void main() {
  const scenes = '''
adv_a: {mood: garden, sky: {haze: 3}, relight: {toward: [0.6, 0.8, 0]}}
adv_b: {mood: garden, time: night, sky: {haze: 4}}
adv_c: {mood: cellar}
''';
  String read(String f) => switch (f) {
    'scenes.yml' => scenes,
    'moods/garden.yml' =>
      'time: day\nlight: {sun: 2, sun_tint: [1, 1, 1]}\nfog: {density: 1}\nsky: {share: 1, haze: 1}\n'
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
    expect(at(night, 'light.sun'), closeTo(0.14, 1e-9));
    expect(at(night, 'sky.stars'), greaterThan(1));
    expect(at(night, 'fog.density'), 9);
    // The scene's own values belong to its day, but for the side of the sun.
    expect(at(night, 'sky.haze'), 1);
    final [x, y, z] = at(night, 'relight.toward')! as List;
    expect((x > 0, y > 0.6 && y < 0.7, z), (true, true, 0));
  });

  test('only a scene and its shots have a side for the sun', () {
    VibrantValues values(String name, [String? edits]) =>
        VibrantValues.read(read, name, displayValues: false, edits: edits);
    expect(values('adv_a').towardOfScene, isTrue);
    expect(values('adv_b').towardOfScene, isFalse);
    const mood = 'moods: {garden: {relight: {toward: [0, 1, 1]}}}';
    expect(values('adv_b', mood).towardOfScene, isFalse);
    const own = 'scenes: {adv_b: {relight: {toward: [0, 1, 1]}}}';
    expect(values('adv_b', own).towardOfScene, isTrue);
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
    expect(at(of('adv_a', edits), 'light.sun'), closeTo(0.28, 1e-9));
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

  test('the light turns without a jump through a whole day', () {
    for (final name in ['adv_a', 'adv_b']) {
      Map<String, Object?>? last;
      for (var m = 0; m <= 1440; m += 3) {
        final l = of(
          name,
          'scenes: {$name: {time: ${m == 1440 ? 0 : m / 60}}}\n'
          'moods: {garden/17.25: {fog: {density: 3}}, garden/night: {sky: {haze: 7}}}',
        );
        final now = l.values().map((k, v) => MapEntry(k, v.$1));
        for (final k in {...?last?.keys, if (last != null) ...now.keys}) {
          final a = last![k], b = now[k];
          for (final (x, y) in switch ((a, b)) {
            (final num x, final num y) => [(x, y)],
            (final List x, final List y) => [
              for (var i = 0; i < x.length; i++) (x[i] as num, y[i] as num),
            ],
            _ => const <(num, num)>[],
          }) {
            final most = k == 'light.sun_height' ? 2.0 : 1.2;
            expect((x - y).abs(), lessThan(most), reason: '$name $k at $m');
          }
        }
        last = now;
      }
    }
  });

  test('the edits of an hour hold there and fade to the next ones', () {
    LookLayers hour(Object t) => of(
      'adv_a',
      'scenes: {adv_a: {time: $t}}\n'
          'moods: {garden: {water: {depth: 1}}, '
          'garden/17.00: {water: {depth: 5}}, garden/18.00: {water: {depth: 9}}}',
    );
    expect(at(hour(17), 'water.depth'), 5);
    expect(at(hour(18), 'water.depth'), 9);
    expect(at(hour(17.5), 'water.depth'), inExclusiveRange(5, 9));
    expect(at(hour(16.5), 'water.depth'), inExclusiveRange(1, 5));
    expect(at(hour(12), 'water.depth'), 1);
    expect(at(hour(14), 'water.depth'), 1);
    expect(at(hour(0), 'water.depth'), 1);
    expect(hour(17).moodEntry, 'garden/17.00');
    expect(hour(14).moodEntry, 'garden');
  });

  test('the sun goes down, and the moon comes up at another hour', () {
    double up(double h) => LookTimes.heightAt(LookTime(h));
    expect((up(12), up(18.5), up(0)), (48, 13, 42));
    expect(up(17), greaterThan(up(18)));
    expect(up(19.8), 4);
    expect(up(22), greaterThan(up(21)));
    final dusk = at(of('adv_a', 'scenes: {adv_a: {time: 19.8}}'), 'light.sun');
    expect(dusk, lessThan(0.3));
    // The sun of the scene's own time stays until an hour is asked for.
    expect(at(of('adv_a'), 'relight.toward'), [0.6, 0.8, 0]);
    final noon = of('adv_a', 'scenes: {adv_a: {time: day}}');
    expect(at(noon, 'light.sun_height'), 48);
    expect((at(noon, 'relight.toward')! as List)[1], closeTo(0.743, 1e-3));
    expect((at(noon, 'light.sun'), at(noon, 'sky.haze')), (2, 3));
    final own = of(
      'adv_a',
      'scenes: {adv_a: {time: 14, light: {sun_height: 9}}}',
    );
    expect(at(own, 'light.sun_height'), 9);
  });

  test('every mood of the mod reads at every time', () {
    for (final f in Directory('../../look/moods').listSync()) {
      final mood = f.uri.pathSegments.last.replaceAll('.yml', '');
      // Without a sun of its own a baked scene keeps its shipped soft shadows.
      if (!const {'default', LookLayers.bakedMood}.contains(mood)) {
        expect(
          f is File && f.readAsStringSync().contains('\nrelight:'),
          isTrue,
          reason: mood,
        );
      }
      for (final t in LookTime.named.values) {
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
