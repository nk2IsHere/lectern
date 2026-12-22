import 'dart:io';

import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

void main() {
  final shipped = File('../../look/scenes.yml').readAsStringSync();

  test('a scene takes the defaults, then its own values', () {
    const yaml = '''
defaults:
  bloom: {strength: 1, threshold: 2}
  colour: {shadows: [1, 2, 3]}
display_values:
  bloom: {threshold: 0.5}
scenes:
  adv_One:
    bloom: {strength: 3}
''';
    final other = VibrantValues.read(yaml, 'adv_two', displayValues: false);
    expect((other.strength, other.threshold), (1, 2));
    expect(other.shadows, [1, 2, 3]);
    final one = VibrantValues.read(yaml, 'adv_one', displayValues: true);
    expect((one.strength, one.threshold), (3, 0.5));
  });

  test('a wrong value gives its place', () {
    for (final (yaml, place) in [
      ('defaults: {bloom: {size: 1}}', 'defaults.bloom.size'),
      ('defaults: {curve: {toe: high}}', 'defaults.curve.toe'),
      ('scenes: {adv_one: {colour: {shadows: [1]}}}', 'adv_one.colour.shadows'),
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

  test('the curves of the shipped values rise from black to white', () {
    for (final displayValues in [false, true]) {
      final v = VibrantValues.read(
        shipped,
        'adv_beaconTown',
        displayValues: displayValues,
      );
      expect(v.curve(0), 0);
      expect(v.curve(v.white) * v.whiteScale, closeTo(1, 1e-9));
      var sdr = 0.0, hdr = 0.0;
      for (var x = 0.01; x < 6; x += 0.01) {
        final s = v.curve(x), h = v.curve(x, peak: v.peak);
        expect(s, greaterThan(sdr));
        expect(h, greaterThan(hdr));
        // The range above white opens only past the linear part.
        if (x < v.lineEnd) expect(h, s);
        expect(h, greaterThanOrEqualTo(s));
        (sdr, hdr) = (s, h);
      }
      // The curve meets its linear part without a step.
      expect(v.curve(v.lineEnd), closeTo(v.lineTop, 1e-9));
      expect(v.curve(v.lineEnd - 1e-6), closeTo(v.lineTop, 1e-5));
    }
  });
}
