import 'dart:math';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/msvc_sort.dart';
import 'package:mcsm_math/ucrt.dart' as ucrt;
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

  test('a look places the sun by its height and turns it', () {
    // A sun 60 degrees high over +x shines down and towards -x.
    const own = [-0.5, -0.8660254037844386, 0.0];
    final low = movedSun(own, 30, 0);
    expect(low[0], closeTo(-0.8660, 1e-3));
    expect(low[1], closeTo(-0.5, 1e-9));
    expect(low[2], closeTo(0, 1e-9));
    final turned = movedSun(own, 30, 90);
    expect(turned[0], closeTo(0, 1e-9));
    expect(turned[2], closeTo(-0.8660, 1e-3));
  });

  test('the shadow maps of a moved sun look along it', () {
    const q = [0.1, 0.5, 0.7, 0.5];
    final own = lightDirection(quatRotate(q, const [0, 0, 1]));
    for (final to in [
      movedSun(own, 30, 0),
      movedSun(own, 75, 140),
      [for (final x in own) -x],
      own,
    ]) {
      final z = quatRotate(turnedRotation(q, own, to), const [0, 0, 1]);
      for (var i = 0; i < 3; i++) {
        expect(z[i], closeTo(to[i], 1e-5));
      }
    }
  });

  test('floatToHalf rounds as the exe converts', () {
    expect(floatToHalf(1), 0x3c00);
    expect(floatToHalf(-0.00862068965), 0xa06a);
    expect(floatToHalf(65504), 0x7bff);
    expect(floatToHalf(65520), 0x7c00);
    // The NaN keeps its sign. The bits are given, since `double.nan` is
    // negative on x64 and positive on arm64.
    expect(floatToHalf(ucrt.f64FromBits(0x7ff8000000000000)), 0x7fff);
    expect(floatToHalf(ucrt.f64FromBits(0xfff8000000000000)), 0xffff);
    expect(floatToHalf(-4.7e-8), 0x8001);
    expect(floatToHalf(0), 0);
  });

  test('the sort key puts brighter lights first', () {
    EnvLight light(double intensity) => EnvLight(
      name: 'l',
      position: const [0, 0, 0],
      axisX: const [1, 0, 0],
      axisY: const [0, 1, 0],
      axisZ: const [0, 0, 1],
      intensity: intensity,
    );
    expect(lightSortKey(light(1)) >> 16, 0x87ff);
    expect(lightSortKey(light(1)) & 0xffff, 255);
    expect(lightSortKey(light(2)), greaterThan(lightSortKey(light(1))));
  });

  test('light groups resolve as the exe resolves a draw\'s', () {
    // eLightEnvGroup_None (-2) is none; Default (-1) and the groups clamp
    // to 0–19.
    expect(lightGroup(-2), isNull);
    expect(lightGroup(-1), 0);
    expect(lightGroup(3), 3);
    expect(lightGroup(16), 16);
    expect(lightGroup(25), 19);
    expect(lightGroupMask(null, 0), 0);
    expect(lightGroupMask(null, 0x5), 0x5);
    expect(lightGroupMask(3, 0x1), 0x9);
  });
}
