import 'dart:io';
import 'dart:math' as math;

import 'package:test/test.dart';

import '../../tool/effect_table.dart';

/// The relief of `bodies/lit_material.glsl` and `lit_texels.glsl` on a texture of [size] by [size]
/// texels, with the shader's constants read from its text.
class _Relief {
  _Relief(this.height, this.relief) {
    double constant(String pattern) =>
        double.parse(RegExp(pattern).firstMatch(_glsl)![1]!);
    bevel = constant(r'const float bevel = ([\d.]+);');
    noise = constant(r'abs\(d\) - ([\d.]+)');
    diffuseShare = constant(r'LIT_DIFFUSE_RELIEF = ([\d.]+);');
  }
  static const size = 16;
  static final _glsl = [
    for (final part in ['lit_material', 'lit_texels'])
      File('$effectsDir/bodies/$part.glsl').readAsStringSync(),
  ].join();
  final double Function(int x, int y) height;
  final double relief;
  late final double bevel, noise, diffuseShare;

  double _step(double from, double to) {
    final d = to - from;
    return d.sign * math.max(d.abs() - noise, 0);
  }

  double _slope(double at, double low, double here, double high) =>
      (at <= bevel
          ? _step(low, here)
          : at >= 1 - bevel
          ? _step(here, high)
          : 0) *
      0.5 /
      bevel;

  /// The normal of the diffuse light at ([x], [y]) in texels, over a side
  /// whose normal is the z axis.
  List<double> normal(double x, double y) {
    double at(int x, int y) => height(x % size, y % size);
    final cx = x.floor(), cy = y.floor();
    final here = at(cx, cy);
    final sx = _slope(x - cx, at(cx - 1, cy), here, at(cx + 1, cy));
    final sy = _slope(y - cy, at(cx, cy - 1), here, at(cx, cy + 1));
    final k = diffuseShare * relief;
    final l = math.sqrt(1 + k * k * (sx * sx + sy * sy));
    return [-k * sx / l, -k * sy / l, 1 / l];
  }
}

void main() {
  test('the relief keeps the mean diffuse light of a flat side', () {
    final random = math.Random(7);
    final wool = [
      for (var i = 0; i < 256; i++) 0.4 + 0.2 * random.nextDouble(),
    ];
    final stone = [
      for (var i = 0; i < 256; i++) 0.2 + 0.5 * random.nextDouble(),
    ];
    for (final (heights, relief) in [(wool, 1.2), (stone, 1.0)]) {
      final r = _Relief((x, y) => heights[y * 16 + x], relief);
      for (final light in [
        [0.0, 0.0, 1.0],
        [0.5, 0.3, 0.81],
        [-0.8, 0.3, 0.52],
      ]) {
        var sum = 0.0;
        var n = 0;
        for (var y = 1 / 16; y < 16; y += 1 / 8) {
          for (var x = 1 / 16; x < 16; x += 1 / 8) {
            final m = r.normal(x, y);
            sum += math.max(
              m[0] * light[0] + m[1] * light[1] + m[2] * light[2],
              0,
            );
            n++;
          }
        }
        expect(sum / n / light[2], closeTo(1, 0.02), reason: '$light');
      }
    }
  });

  test('a texel is flat on its top and beside a texel of its height', () {
    final r = _Relief((x, y) => x < 8 ? 0.3 : 0.6, 1);
    expect(r.normal(7.5, 4.5), [0, 0, 1]);
    expect(r.normal(4.1, 4.9), [0, 0, 1]);
    // The border to the higher texel faces the lower one.
    expect(r.normal(7.9, 4.5)[0], lessThan(-0.05));
    expect(r.normal(8.1, 4.5), r.normal(7.9, 4.5));
  });

  test("one light keeps the hue of a texture's colours", () {
    final light = File('$effectsDir/bodies/lit_light.glsl').readAsStringSync();
    // Every term is the texture's colour times one light and one number, and
    // the light of the surroundings reads the side without its relief.
    final terms = [
      for (final m in RegExp(r'sum\.diffuse \+= ([^;]+);').allMatches(light))
        m[1]!,
    ];
    expect(terms, hasLength(5));
    for (final t in terms) {
      expect(
        t,
        matches(RegExp(r'^half3\(m\.(diffuse|through) \* (light|around)')),
      );
    }
    for (final call in ['ambient(', 'litLightmap(g, ', 'enlighten(']) {
      expect(light, contains('${call}m.side'));
      expect(light, isNot(contains('${call}m.normal')));
    }
  });
}
