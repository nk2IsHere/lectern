import 'dart:typed_data';

import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// One inner tetrahedron over the unit corner (M = identity, v3 at the
/// origin); probe i's raw SH coefficients are all (i + 1)·100.
Uint8List _unitTetra() {
  final b = ByteData(72 + 80 * 4);
  const m = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0];
  for (var i = 0; i < 12; i++) {
    b.setFloat32(4 * i, m[i].toDouble(), Endian.little);
  }
  for (var j = 0; j < 4; j++) {
    b.setInt32(48 + 4 * j, -1, Endian.little);
    b.setUint16(64 + 2 * j, j, Endian.little);
  }
  const pos = [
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
      b.setInt16(72 + 96 + 56 * i + 2 * k, (i + 1) * 100, Endian.little);
    }
  }
  return b.buffer.asUint8List();
}

void main() {
  late SliceFixture fx;
  setUp(() {
    fx = SliceFixture();
    fx.json('manifest.json', {
      'agents': [
        {
          'name': 's.scene',
          'kind': 'scene',
          'skeleton': null,
          'keys': {
            'Ambient Color': [0.0, 0.0, 0.0, 1.0],
            'LightEnv Enabled': true,
            'LightEnv Intensity': 1.0,
            'LightEnv Saturation': 1.0,
          },
        },
        {
          'name': 'A',
          'kind': 'mesh',
          'skeleton': null,
          'keys': {'Render LightEnv Enable': true},
        },
        {
          'name': 'H',
          'kind': 'mesh',
          'skeleton': null,
          'keys': {'Render LightEnv Enable': true, 'Runtime: Visible': false},
        },
      ],
    });
  });
  tearDown(() => fx.close());

  LookFrame frameOf() {
    final slice = SliceIndex(fx.path);
    return LookFrame(
      slice,
      slice.agentValue,
      probes: ProbeSet.fromBytes(_unitTetra(), 1, 4),
    );
  }

  // 0x69d2d0 fills a light group's two BufferLights: the lightmapped one
  // (+0x14, struct +0x88 = 1 at 0x69d47e) keeps the SH pointer at 0
  // (0x69d39e), and only the other (+0x10) gets the render object's LightEnv
  // sample (+0x3c0 at 0x69d505).
  test('a lightmapped object gets no LightEnv SH; an unlightmapped one '
      'does', () {
    final frame = frameOf();
    final p = Vector3(0.25, 0.25, 0.25);
    final lm = LookObject('A', 'g', lightmapped: true);
    final vl = LookObject('A', 'g', lightmapped: false);
    final a = frame.solve(lm, lightEnvPoint: p);
    final b = frame.solve(vl, lightEnvPoint: p);
    expect(a.sh[0], Vector3.zero());
    // The mean of (i + 1)·100 over the four probes, scaled.
    expect(b.sh[0].x, closeTo(250 * ProbeSet.shScale, 1e-6));
  });

  // 0x6a8570 samples once per render object (the agent), before its light
  // groups: the point, the cell and the SH live at render object +0x3c0 and
  // +0x3f4, shared by every group and by lightmapped sets.
  test('an agent\'s objects share one probe sample: a lightmapped set '
      'samples too, and a point within √0.001 reuses it', () {
    final frame = frameOf();
    final p = Vector3(0.25, 0.25, 0.25);
    final lm = LookObject('A', 'g1', lightmapped: true);
    final vl = LookObject('A', 'g2', lightmapped: false);
    frame.solve(lm, lightEnvPoint: p);
    expect(lm.probePoint, p);
    // A nudge below √0.001: no re-sample, the lightmapped set's point stays.
    final q = p + Vector3(0.01, 0, 0);
    frame.solve(vl, lightEnvPoint: q);
    expect(vl.probePoint, p);
    expect(vl.probeCell, lm.probeCell);
    // Past √0.001 it re-samples for both.
    final r = p + Vector3(0.1, 0, 0);
    frame.solve(vl, lightEnvPoint: r);
    expect(lm.probePoint, r);
  });

  // The sample is taken in the render object's submit (0x6aa970), which a
  // hidden agent doesn't get [ORACLE 2026-10-29, Ep105 adv_newWorld's Cow].
  test('a hidden agent takes no probe sample: its point and cell stay', () {
    final frame = frameOf();
    final hidden = LookObject('H', 'g', lightmapped: false);
    final l = frame.solve(hidden, lightEnvPoint: Vector3(0.25, 0.25, 0.25));
    expect(hidden.probePoint, isNull);
    expect(l.sh[0], Vector3.zero());
  });

  test('the LightEnv node matches a joint by name or by its Symbol '
      '(SkeletonInstance joint Symbols, 0x690710)', () {
    expect(isLightEnvNode('65d5ebe568bb61ab', 'head'), isTrue);
    expect(isLightEnvNode('Head', 'head'), isTrue);
    expect(isLightEnvNode('65d5ebe568bb61ab', '65d5ebe568bb61ab'), isTrue);
    expect(isLightEnvNode('skM1_jesse_head', 'head'), isFalse);
    expect(isLightEnvNode('root', 'head'), isFalse);
  });
}
