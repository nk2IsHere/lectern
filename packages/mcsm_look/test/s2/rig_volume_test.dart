import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/src/render/builder/rig_volume.dart';
import 'package:test/test.dart';

void main() {
  // Reuben in the recap at cs_Enter_16 36.296 s: his hidden dragon
  // costume's two bone entries (bind-pose spheres) and their bones'
  // skinning rows as posed then (the headless session's), against the
  // volume the exe fitted his self-shadow to. [ORACLE2 ep201 recap, tag
  // shpig, pass 4: BufferCamera] [LOCAL s2_plan_check.dart]
  final spheres = Float64List.fromList([
    -1.1920928955078125e-07, 0.7009410858154297, 0.5624774694442749,
    0.6153193712234497, //
    0.00033843517303466797, 0.7345374822616577, 0.03790438175201416,
    1.9213249683380127,
  ]);
  final skin = Float32List.fromList([
    0.9996680617332458, 0.025731641799211502, 0.0012635205639526248,
    -0.01087822113186121, -0.02574685774743557, 0.9961365461349487,
    0.08396031707525253, 0.25076553225517273, 0.000901797495316714,
    -0.08396498113870621, 0.9964684247970581, -0.0462837815284729, //
    1.0, 9.966144176587477e-08, -2.9265282819324057e-07,
    0.004881151951849461, -2.2720427761413475e-09, 0.9489589929580688,
    0.31539955735206604, 0.22059266269207, 3.0914870308151876e-07,
    -0.31539955735206604, 0.9489589929580688, 0.08033046126365662,
  ]);

  test('a rig volume is each posed bone sphere as a box, unioned', () {
    final out = Float64List(6);
    expect(
      poseBoneSpheres(Int32List.fromList([0, 1]), spheres, skin, out),
      isTrue,
    );
    // The costume's body sphere (radius 1.92) holds the head one, so the
    // volume is a cube of its radius about the posed centre.
    for (var i = 0; i < 3; i++) {
      expect(out[3 + i] - out[i], closeTo(2 * 1.9213249683380127, 1e-5));
    }
    // The centre the exe's rig camera looked at, in Reuben's root space.
    final centre = [for (var i = 0; i < 3; i++) (out[i] + out[3 + i]) / 2];
    expect(centre[0], closeTo(0.0052, 1e-3));
    expect(centre[1], closeTo(0.9296, 1e-3));
    expect(centre[2], closeTo(-0.1154, 1e-3));
  });

  test('its corners through Reuben\'s world fill the exe\'s rig camera', () {
    final out = Float64List(6);
    poseBoneSpheres(Int32List.fromList([0, 1]), spheres, skin, out);
    // Reuben's sWorldMatrix rows and the rig camera's sViewMatrix (row
    // vectors) and projection, as the capture holds them.
    const world = [
      [-0.49795, 0.31332, -0.80863, 1.52565],
      [0.05979, 0.94264, 0.32843, 1.39618],
      [0.86514, 0.11519, -0.48812, 295.52814],
    ];
    const view = [
      [-0.938814, 0.1178, -0.323654],
      [7.37607e-07, 0.939693, 0.342018],
      [0.344425, 0.321091, -0.882197],
      [-100.054, -97.2702, 250.88],
    ];
    final lo = List.filled(3, double.infinity);
    final hi = List.filled(3, -double.infinity);
    final wlo = List.filled(3, double.infinity);
    final whi = List.filled(3, -double.infinity);
    for (var k = 0; k < 8; k++) {
      final p = [for (var i = 0; i < 3; i++) out[i + 3 * ((k >> i) & 1)]];
      final w = [
        for (final r in world) r[0] * p[0] + r[1] * p[1] + r[2] * p[2] + r[3],
      ];
      for (var j = 0; j < 3; j++) {
        final v =
            w[0] * view[0][j] +
            w[1] * view[1][j] +
            w[2] * view[2][j] +
            view[3][j];
        lo[j] = math.min(lo[j], v);
        hi[j] = math.max(hi[j], v);
        wlo[j] = math.min(wlo[j], w[j]);
        whi[j] = math.max(whi[j], w[j]);
      }
    }
    // Width and height from sProjectionMatrix (2 / 0.323083, 2 / 0.402958),
    // near and far from sCameraNear / sCameraFar.
    expect(hi[0] - lo[0], closeTo(2 / 0.323083, 2e-3));
    expect(hi[1] - lo[1], closeTo(2 / 0.402958, 2e-3));
    expect(-hi[2], closeTo(6.94284, 2e-3));
    expect(-lo[2], closeTo(12.7285, 2e-3));
    // The camera stands back twice the half-diagonal of the world box.
    final d = [for (var j = 0; j < 3; j++) (whi[j] - wlo[j]) / 2];
    expect(
      2 * math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]),
      closeTo((6.94284 + 12.7285) / 2, 2e-3),
    );
  });
}
