// The values of the look's editor against the files and the code of the look.
import 'dart:io';

import 'package:test/test.dart';
import 'package:vibrant_program/vibrant.dart';
import 'package:yaml/yaml.dart';

const _look = '../look';

String _read(String file) => File('$_look/$file').readAsStringSync();

void main() {
  late Directory folder;
  late String file;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('look_editor');
    file = '${folder.path}/vibrant/edits.yml';
  });
  tearDown(() => folder.deleteSync(recursive: true));

  const fields = lookFields;

  test('the look takes every value of the editor at its standard', () {
    for (final f in fields) {
      final value = switch (f) {
        NumberField(:final standard) => standard,
        ColourField(:final standard) => standard,
        SwitchField(:final words, :final standard) =>
          words ? standard : (standard ? 1 : 0),
        ChoiceField(:final standard) => standard,
        DirectionField() => const [0.0, 1.0, 0.0],
      };
      final (section, key) = (f.key.split('.').first, f.key.split('.').last);
      VibrantValues.read(
        _read,
        'adv_beaconTown',
        displayValues: false,
        edits: 'scenes: {adv_beaconTown: {$section: {$key: $value}}}',
      );
    }
    expect({for (final f in fields) f.key}, hasLength(fields.length));
  });

  test('the ranges hold the values of every mood and scene', () {
    final scenes = loadYaml(_read(LookLayers.scenesFile)) as Map;
    final outside = <String>{};
    void check(String at, Object? v, num least, num most) {
      if (v is! num || v < least || v > most) outside.add('$at $v');
    }

    for (final scene in scenes.keys) {
      final values = LookLayers.read(
        _read,
        '$scene',
        displayValues: false,
      ).values();
      for (final f in fields) {
        final value = values[f.key]?.$1;
        if (value == null) continue;
        switch (f) {
          case NumberField(:final least, :final most):
            check('$scene ${f.key}', value, least, most);
          case ColourField(:final most):
            for (final c in value as List) {
              check('$scene ${f.key}', c, 0, most);
            }
          case SwitchField() || ChoiceField() || DirectionField():
        }
      }
    }
    expect(outside, isEmpty);
  });

  test(
    'an edit of the scene covers one of its mood and undo takes it back',
    () {
      var changes = 0;
      final edits = LookEdits(file, changed: () => changes++);
      VibrantValues values() => VibrantValues.read(
        _read,
        'adv_rivalTown',
        displayValues: false,
        edits: File(file).existsSync() ? File(file).readAsStringSync() : null,
      );
      final mood = LookLayers.read(
        _read,
        'adv_rivalTown',
        displayValues: false,
      ).mood!;
      final before = values().skyPaint.stars;
      edits
        ..set(EditTarget.mood, mood, 'sky.stars', 3.5)
        ..flush();
      expect(values().skyPaint.stars, 3.5);
      edits
        ..begin()
        ..set(EditTarget.scene, 'adv_rivaltown', 'sky.stars', 2.0)
        ..flush();
      expect(values().skyPaint.stars, 2);
      expect(edits.countOf(EditTarget.scene, 'adv_rivalTown'), 1);
      edits
        ..undo()
        ..flush();
      expect(values().skyPaint.stars, 3.5);
      edits
        ..clear(EditTarget.mood, mood)
        ..flush();
      expect(values().skyPaint.stars, before);
      expect(edits.isEmpty, isTrue);
      expect(changes, 4);
      // Another editor finds what the last one saved.
      edits
        ..set(EditTarget.scene, 'adv_rivalTown', 'sky.warm', [1.0, 0.5, 0.25])
        ..flush();
      final next = LookEdits(file, changed: () {});
      expect(next.text, edits.text);
    },
  );

  test('every value has its place in one topic', () {
    final seen = <String>{...sunPadKeys};
    for (final t in lookTopics) {
      for (final k in t.keys) {
        expect(seen.add(k), isTrue, reason: k);
      }
      for (final q in t.quick.whereType<QuickScale>()) {
        for (final baked in [false, true]) {
          for (final k in q.partsFor(baked: baked).keys) {
            expect(fieldOf(k).usedIn(baked: baked), isTrue, reason: k);
          }
        }
      }
    }
    expect({for (final f in fields) f.key}.difference(seen), isEmpty);
    final moods = {
      for (final f in Directory('$_look/moods').listSync())
        f.uri.pathSegments.last.replaceFirst('.yml', ''),
    };
    for (final m in moodGroups.values.expand((m) => m)) {
      expect(moods, contains(m));
    }
  });

  test('the editor has the values of the default mood but the named ones', () {
    final all = LookLayers.read(
      _read,
      'adv_beaconTown',
      displayValues: false,
    ).values((l) => l.kind == LookLayerKind.defaults).keys.toSet();
    expect(all.difference({for (final f in fields) f.key, ...sunPadKeys}), {
      'bloom.bright', 'bloom.threshold', 'bloom.knee', //
      'light.zenith', 'light.horizon', //
      'light.ground', 'light.skyline', 'light.bloom_from', //
      'light.reflectance', //
      'water.caustic_cells', 'water.caustic_speed', //
      'water.caustics_below', //
      'shadow.skin_levels', 'shadow.texels', 'shadow.contrast', //
      'exposure.key', 'exposure.lowest', 'exposure.highest', //
      'exposure.brighter', 'exposure.darker', //
      'fog.largest_lamp', 'fog.beam_from', //
      'sky.scene_light', //
      'bounce.ambient', 'bounce.fade', 'bounce.lamps', 'bounce.baked', //
      'bounce.whiten', 'bounce.zenith', 'bounce.horizon', //
      'bounce.ground', 'bounce.day', 'bounce.box', 'bounce.view', //
    });
  });

  test('a master slider finds its place again', () {
    for (final base in [0.0, 0.002, 1.5]) {
      for (final f in [0.25, 1.0, 1.7, 3.0]) {
        if (base == 0 && f < 1) continue;
        final v = QuickScale.value(base, 0.5, f);
        expect(QuickScale.factorOf(base, 0.5, v), closeTo(f, 1e-9));
      }
    }
    expect(QuickScale.factorAt(QuickScale.placeOf(1.7)), closeTo(1.7, 1e-9));
    const sun = [1.2, 1.0, 0.7];
    for (final w in [-1.0, -0.3, 0.0, 0.8]) {
      final v = QuickWarmth.value(sun, w);
      expect(QuickWarmth.warmthOf(sun, v), closeTo(w, 1e-9));
    }
  });
}
