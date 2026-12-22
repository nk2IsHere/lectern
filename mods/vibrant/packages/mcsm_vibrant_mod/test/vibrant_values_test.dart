import 'dart:io';

import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

void main() {
  final shipped = File('../../look/scenes.yml').readAsStringSync();

  test('a scene takes the defaults, then its own values', () {
    const yaml = '''
defaults:
  bloom: {strength: 1, threshold: 2}
  light: {ambient: [1, 2, 3]}
display_values:
  bloom: {threshold: 0.5}
scenes:
  adv_One:
    bloom: {strength: 3}
''';
    final other = VibrantValues.read(yaml, 'adv_two', displayValues: false);
    expect((other.strength, other.threshold), (1, 2));
    expect(other.ambient, [1, 2, 3]);
    final one = VibrantValues.read(yaml, 'adv_one', displayValues: true);
    expect((one.strength, one.threshold), (3, 0.5));
  });

  test('a wrong value gives its place', () {
    for (final (yaml, place) in [
      ('defaults: {bloom: {size: 1}}', 'defaults.bloom.size'),
      ('defaults: {curve: {toe: high}}', 'defaults.curve.toe'),
      ('scenes: {adv_one: {light: {ambient: [1]}}}', 'adv_one.light.ambient'),
    ]) {
      expect(
        () => VibrantValues.read(yaml, 'adv_one', displayValues: false),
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

  test('the curve rises and keeps a middle grey', () {
    for (final displayValues in [false, true]) {
      final v = VibrantValues.read(
        shipped,
        'adv_beaconTown',
        displayValues: displayValues,
      );
      expect(v.curveStrength, 0);
      expect(v.curve(0), 0);
      expect(v.curve(0.18) * v.greyScale, closeTo(0.18, 1e-9));
      var last = 0.0;
      for (var x = 0.01; x < 6; x += 0.01) {
        final now = v.curve(x);
        expect(now, greaterThan(last));
        last = now;
      }
      // The curve meets its linear part without a step.
      expect(v.curve(v.lineEnd), closeTo(v.lineTop, 1e-9));
      expect(v.curve(v.lineEnd - 1e-6), closeTo(v.lineTop, 1e-5));
    }
  });
}
