import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// TtShadowInfo's rows as the shadow plan lays them out: 64 maps, the
/// camera, 8 projectors × 2 and 12 lights.
const _lightRow = 81, _rows = 93, _reach = 2 / 1024;

final _f = Float32List(1);
double _f32(double x) => (_f..[0] = x)[0];

/// A float32 dot product of [rows]' texel at [o] with (p, 1), rounded after
/// each step as a GPU without fused steps rounds it.
double _dot(Float32List rows, int o, Vector3 p) {
  var s = _f32(rows[o] * p.x);
  s = _f32(s + _f32(rows[o + 1] * p.y));
  s = _f32(s + _f32(rows[o + 2] * p.z));
  return _f32(s + rows[o + 3]);
}

/// A caster box of half size [h] around [c] (Telltale frame), its corners in
/// the order of exeCorners.
List<Vector3> _box(Vector3 c, double h) => [
  for (final x in [c.x - h, c.x + h])
    for (final (y, z) in [
      (c.y - h, c.z - h),
      (c.y - h, c.z + h),
      (c.y + h, c.z + h),
      (c.y + h, c.z - h),
    ])
      Vector3(x, y, z),
];

/// The sample matrix of a map as the shadow plan makes it: the map fills
/// texels [1, 1023)².
Matrix4 _sample(ShadowFit fit) {
  const s = 1022 / 1024;
  final m = Matrix4.identity()
    ..setRow(0, Vector4(0.5 * s, 0, 0, 0.5 * s))
    ..setRow(1, Vector4(0, -0.5 * s, 0, 0.5 * s))
    ..setRow(2, Vector4(0, 0, 1, -fit.biasDepth));
  return m * lightNdc(fit);
}

/// Writes map [i] of light [k] with [sample] into [rows].
void _putMap(Float32List rows, int i, int k, Matrix4 sample) {
  for (var r = 0; r < 3; r++) {
    for (var c = 0; c < 4; c++) {
      rows[i * 16 + r * 4 + c] = sample.entry(r, c);
    }
  }
  rows[i * 16 + 15] = 7 + 16.0 * k;
}

/// The maps that [cells] list at [p] for light [k], as occlusion.frag finds
/// them.
(int, int) _listed(OcclusionCells cells, Float32List rows, int k, Vector3 p) {
  final r = (_lightRow + k) * 16;
  final cx = _dot(rows, r + 8, p), cy = _dot(rows, r + 12, p);
  const n = OcclusionCells.side;
  if (!(cx >= 0 && cy >= 0 && cx < n && cy < n)) return (0, 0);
  final at = (k * OcclusionCells.cells + cy.floor() * n + cx.floor()) * 2;
  return (cells.words[at], cells.words[at + 1]);
}

bool _has((int, int) words, int i) =>
    (i < 32 ? words.$1 >> i : words.$2 >> (i - 32)) & 1 == 1;

void main() {
  final rng = math.Random(7);
  final directions = [
    Vector3(0.3, -1, 0.2)..normalize(),
    Vector3(-0.6, -0.5, 0.4)..normalize(),
  ];
  final eye = Vector3(3, 6, 25);
  const radius = 90.0;
  final rows = Float32List(_rows * 16);
  final samples = <Matrix4>[];
  final lightOf = <int>[];
  // Casters of every size across the scene, light 1 after light 0's.
  for (var i = 0; i < 56; i++) {
    final k = i < 40 ? 0 : 1;
    final c = i == 1
        ? Vector3(5, 2, -10)
        : Vector3(
            rng.nextDouble() * 160 - 80,
            rng.nextDouble() * 10,
            rng.nextDouble() * 160 - 80,
          );
    final h = i == 0 ? 40.0 : 0.3 + rng.nextDouble() * 3;
    final sample = _sample(fitCaster(_box(c, h), directions[k], 0.1));
    _putMap(rows, i, k, sample);
    samples.add(sample);
    lightOf.add(k);
  }
  final cells = OcclusionCells(12);

  test('every point within the reach of a map\'s taps finds the map in its '
      'cell, on and around the edges of the map', () {
    expect(cells.build(rows, 56, _lightRow, _reach, eye, radius), 2);
    var checked = 0;
    for (var i = 0; i < samples.length; i++) {
      final inverse = Matrix4.inverted(samples[i]);
      for (var j = 0; j < 400; j++) {
        // A point whose map coordinates lie on or near the reach's edge.
        double edge() => switch (rng.nextInt(3)) {
          0 => -_reach + (rng.nextDouble() - 0.5) * 1e-4,
          1 => 1 + _reach + (rng.nextDouble() - 0.5) * 1e-4,
          _ => rng.nextDouble() * (1 + 2 * _reach) - _reach,
        };
        final p = inverse.transformed3(
          Vector3(edge(), edge(), rng.nextDouble() * 6 - 3),
        );
        if (p.distanceTo(eye) > radius) continue;
        final sx = _dot(rows, i * 16, p), sy = _dot(rows, i * 16 + 4, p);
        if (sx < -_reach || sx > 1 + _reach) continue;
        if (sy < -_reach || sy > 1 + _reach) continue;
        checked++;
        expect(
          _has(_listed(cells, rows, lightOf[i], p), i),
          isTrue,
          reason: 'map $i at $p (s $sx, $sy)',
        );
      }
    }
    expect(checked, greaterThan(5000));
  });

  test('a small map is listed in a few cells, a light\'s grid only in its '
      'own maps\' cells', () {
    cells.build(rows, 56, _lightRow, _reach, eye, radius);
    var marked = 0, small = 0;
    for (var c = 0; c < OcclusionCells.cells; c++) {
      final at = c * 2;
      if (cells.words[at] & 2 != 0) small++;
      if (cells.words[at] != 0 || cells.words[at + 1] != 0) marked++;
      // Light 0's cells list only maps 0 to 39.
      expect(cells.words[at + 1] & ~0xff, 0);
    }
    expect(small, inInclusiveRange(1, OcclusionCells.cells ~/ 20));
    expect(marked, greaterThan(0));
  });

  test('without a bound on the visible points every map of a light is in '
      'its cell 0, where every point goes', () {
    expect(cells.build(rows, 56, _lightRow, _reach, eye, double.infinity), 2);
    final p = Vector3(11, 2, -40);
    for (var i = 0; i < 56; i++) {
      expect(_has(_listed(cells, rows, lightOf[i], p), i), isTrue);
    }
  });
}
