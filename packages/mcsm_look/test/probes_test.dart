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

/// [n] inner cells whose M rows only read d.x (v3 = probe 3 at the origin),
/// so at p = (1, 0, 0) cell c's weights are (wx[c][0..2], 1 − Σ); every
/// cell's neighbours are [nb][c] (−1 past the list); probe i's SH
/// coefficient k is (i + 1)·100 + k.
Uint8List walkCells(List<List<double>> wx, List<List<int>> nb) {
  final n = wx.length;
  final b = ByteData(72 * n + 80 * 4);
  for (var c = 0; c < n; c++) {
    for (var r = 0; r < 3; r++) {
      b.setFloat32(72 * c + 16 * r, wx[c][r], Endian.little);
    }
    for (var j = 0; j < 4; j++) {
      final v = j < nb[c].length ? nb[c][j] : -1;
      b.setInt32(72 * c + 48 + 4 * j, v, Endian.little);
    }
    for (var j = 0; j < 4; j++) {
      b.setUint16(72 * c + 64 + 2 * j, j, Endian.little);
    }
  }
  for (var i = 0; i < 4; i++) {
    for (var k = 0; k < 27; k++) {
      b.setInt16(
        72 * n + 96 + 56 * i + 2 * k,
        (i + 1) * 100 + k,
        Endian.little,
      );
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

  // A sliver (near-flat) cell has a near-singular M: its weights are huge.
  // The exe neither clamps nor renormalises them (0x6cc844..0x6cc8aa stop
  // only on all-non-negative or a step back to the cell just left), and
  // the accumulation skips only negative weights (0x6ccaca).
  test('a sliver cell: the walk stops on the step back with its raw '
      'weights; only the negative weight is dropped (0x6cc888, 0x6ccaca)', () {
    final ps = ProbeSet.fromBytes(
      walkCells(
        [
          [-2, 1, 1], // cell 0: w0 < 0 → neighbour 0 = cell 1
          [3e5, -7e5, 4e5], // cell 1 (sliver): w1 < 0 → neighbour 1 = cell 0
        ],
        [
          [1],
          [-1, 0],
        ],
      ),
      2,
      4,
    );
    final s = ps.sample(Vector3(1, 0, 0));
    expect(s.cell, 1);
    expect(s.steps, 1);
    expect(s.weights, [3e5, -7e5, 4e5, 1 - 3e5 + 7e5 - 4e5]);
    // 3e5·100 + 4e5·300 + 1·400 (probe 1's −7e5 adds nothing), unscaled.
    expect(
      s.sh[0].x / ProbeSet.shScale,
      closeTo(3e5 * 100 + 4e5 * 300 + 400, 1e-7 * 1.5e8),
    );
  });

  test('a walk that cycles runs T steps and ends in the next cell with the '
      'last evaluated cell\'s weights (0x6cc89f, 0x6cc8ad)', () {
    // 0 → 1 → 2 → 0 → … never steps straight back.
    final ps = ProbeSet.fromBytes(
      walkCells(
        [
          [-1, 1, 1],
          [-2, 1, 1],
          [-3, 1, 1],
        ],
        [
          [1],
          [2],
          [0],
        ],
      ),
      3,
      4,
    );
    final s = ps.sample(Vector3(1, 0, 0));
    expect(s.steps, 3);
    expect(s.cell, 0); // stepped into after evaluating cell 2
    expect(s.weights, [-3, 1, 1, 2]); // cell 2's
    expect(s.sh[0].x / ProbeSet.shScale, closeTo(200 + 300 + 2 * 400, 1e-6));
  });

  test('inner weights are float32 in the exe\'s order: '
      '(M1·dy + M0·dx) + M2·dz, w3 = ((1 − w0) − w1) − w2 (0x6cc792)', () {
    // Weights (0.4, 0.2, 0.4) as floats: in doubles w3 = −1.5e-8 and the
    // walk would step out of the cell; in float32 w3 = +3e-8 and it stays.
    final ps = ProbeSet.fromBytes(
      walkCells(
        [
          [0.4, 0.2, 0.4],
        ],
        [<int>[]],
      ),
      1,
      4,
    );
    final s = ps.sample(Vector3(1, 0, 0));
    expect(s.steps, 0);
    expect(s.weights[3], 2.9802322387695312e-08);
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
