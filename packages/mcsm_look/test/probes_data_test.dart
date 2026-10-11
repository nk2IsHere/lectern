@Tags(['slicedata'])
library;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/slice.dart';

void main() {
  // Goldens: research/2026-10-10/sp3e/probe/probe.py sample on the slice's
  // probe (the Ep101-mounted file; ledger Task 1).
  test('Jesse\'s rest-pose head samples cell 790 like probe.py; LightEnv at '
      '0.3 / saturation 4', () {
    final ps = ProbeSet.load(slicePath, 'adv_forestTreehouse.probe')!;
    final s = ps.sample(Vector3(-5.219, 1.542, -0.188));
    expect(s.cell, 790);
    expect(s.weights[0], closeTo(0.32437961733341225, 1e-5));
    expect(s.weights[2], closeTo(0.5420392562747002, 1e-5));
    expect(s.sh[0].x, closeTo(0.0876407536323666, 1e-6));
    expect(s.sh[0].y, closeTo(0.1062856370314577, 1e-6));
    final c = lightEnvConstants(
      s.sh,
      intensity: 0.3,
      saturation: 4,
      tint: Vector3.all(1),
    );
    expect(c[0].x, closeTo(0.021601600271360762, 1e-6));
    expect(c[0].y, closeTo(0.04397546035027007, 1e-6));
    expect(c[0].z, closeTo(-0.041547559478464204, 1e-6));
    expect(c[8].x, closeTo(0.002266082639309428, 1e-6));
  }, skip: sliceSkip);

  test(
    'outside the hull: an outer cell, w3 = 0, weights as probe.py (RF3)',
    () {
      final ps = ProbeSet.load(slicePath, 'adv_forestTreehouse.probe')!;
      final s = ps.sample(Vector3(120, 5, 0));
      expect(s.cell, 38869);
      expect(s.outer, isTrue);
      expect(s.weights[3], 0);
      expect(s.weights[0], closeTo(0.09310409501148287, 1e-5));
      expect(s.weights[2], closeTo(0.5912157253366319, 1e-5));
      expect(s.sh[0].x, closeTo(0.18856051373091906, 1e-5));
    },
    skip: sliceSkip,
  );
}
