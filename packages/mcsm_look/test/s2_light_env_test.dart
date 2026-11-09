import 'dart:math';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/s2/msvc_sort.dart';
import 'package:test/test.dart';

void main() {
  test('msvcSort orders every size and keeps equal keys in order to 32', () {
    final rng = Random(7);
    for (final n in [0, 1, 2, 5, 32, 33, 41, 100, 1000]) {
      final v = [for (var i = 0; i < n; i++) (rng.nextInt(8), i)];
      msvcSort(v, (a, b) => a.$1 > b.$1);
      for (var i = 1; i < n; i++) {
        expect(v[i - 1].$1 >= v[i].$1, isTrue);
        if (n <= 32 && v[i - 1].$1 == v[i].$1) {
          expect(v[i - 1].$2 < v[i].$2, isTrue);
        }
      }
    }
  });

  test('s2Half rounds as the exe converts', () {
    expect(s2Half(1), 0x3c00);
    expect(s2Half(-0.00862068965), 0xa06a);
    expect(s2Half(65504), 0x7bff);
    expect(s2Half(65520), 0x7c00);
    expect(s2Half(double.nan), 0x7fff);
    expect(s2Half(-4.7e-8), 0x8001);
    expect(s2Half(0), 0);
  });

  test('the sort key puts brighter lights first', () {
    S2EnvLight light(double intensity) => S2EnvLight(
      name: 'l',
      position: const [0, 0, 0],
      axisX: const [1, 0, 0],
      axisY: const [0, 1, 0],
      axisZ: const [0, 0, 1],
      intensity: intensity,
    );
    expect(s2LightSortKey(light(1)) >> 16, 0x87ff);
    expect(s2LightSortKey(light(1)) & 0xffff, 255);
    expect(s2LightSortKey(light(2)), greaterThan(s2LightSortKey(light(1))));
  });

  test('light groups resolve as the exe resolves a draw\'s', () {
    // eLightEnvGroup_None (-2) is none; Default (-1) and the groups clamp
    // to 0–19.
    expect(s2LightGroup(-2), isNull);
    expect(s2LightGroup(-1), 0);
    expect(s2LightGroup(3), 3);
    expect(s2LightGroup(16), 16);
    expect(s2LightGroup(25), 19);
    expect(s2LightGroupMask(null, 0), 0);
    expect(s2LightGroupMask(null, 0x5), 0x5);
    expect(s2LightGroupMask(3, 0x1), 0x9);
  });
}
