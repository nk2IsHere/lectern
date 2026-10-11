import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// One inner tetrahedron over the unit corner (v3 at the origin), so M is the
/// identity; probe i's SH coefficient k is (i + 1)·100 + k (raw i16).
Uint8List unitTetra() {
  final b = ByteData(72 + 80 * 4);
  const m = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0];
  for (var i = 0; i < 12; i++) {
    b.setFloat32(4 * i, m[i].toDouble(), Endian.little);
  }
  for (var j = 0; j < 4; j++) {
    b.setInt32(48 + 4 * j, -1, Endian.little);
    b.setUint16(64 + 2 * j, j, Endian.little);
  }
  final pos = [
    [1, 0, 0],
    [0, 1, 0],
    [0, 0, 1],
    [0, 0, 0],
  ];
  for (var i = 0; i < 4; i++) {
    for (var c = 0; c < 3; c++) {
      b.setFloat32(72 + 12 * i + 4 * c, pos[i][c].toDouble(), Endian.little);
    }
    for (var k = 0; k < 27; k++) {
      b.setInt16(72 + 96 + 56 * i + 2 * k, (i + 1) * 100 + k, Endian.little);
    }
  }
  return b.buffer.asUint8List();
}

void main() {
  test('inside a tetrahedron: barycentric weights and the weighted SH '
      '(0x6cc200)', () {
    final ps = ProbeSet.fromBytes(unitTetra(), 1, 4);
    final s = ps.sample(Vector3(0.25, 0.25, 0.25));
    expect(s.cell, 0);
    expect(s.outer, isFalse);
    for (final w in s.weights) {
      expect(w, closeTo(0.25, 1e-9));
    }
    // Mean of (i + 1)·100 over i = 0..3 is 250; coefficient 0 of red.
    expect(s.sh[0].x, closeTo(250 * ProbeSet.shScale, 1e-9));
    expect(s.sh[0].y, closeTo((250 + 9) * ProbeSet.shScale, 1e-9));
  });

  test('LightEnv constants: luminance, saturation, tint, intensity '
      '(0x98207b)', () {
    final c = lightEnvConstants(
      [Vector3(0.2, 0.4, 0.1), for (var k = 1; k < 9; k++) Vector3.zero()],
      intensity: 0.5,
      saturation: 2,
      tint: Vector3(1, 1, 0.5),
    );
    const l =
        0.30000001192092896 * 0.2 +
        0.5899999737739563 * 0.4 +
        0.10999999940395355 * 0.1;
    expect(c[0].x, closeTo((l + 2 * (0.2 - l)) * 0.5, 1e-6));
    expect(c[0].z, closeTo((l + 2 * (0.1 - l)) * 0.5 * 0.5, 1e-6));
  });
}
