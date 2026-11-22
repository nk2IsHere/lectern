// The moment blur a shadow's filter radius picks. A light or rig with
// Shadow Softness 0 has no radius: Blur1–4 weigh their taps by 1/(2·radius),
// NaN at 0, and its map came out empty (the sea temple's craft light and
// box lights lit nothing). It takes CS_EnvLightMakeEVSM_Blur0, one dispatch,
// as does a radius up to 0.5, where Blur1's weights sum to more than 1.
import 'package:mcsm_look/src/render/builder/shadow_atlas.dart';
import 'package:test/test.dart';

void main() {
  test('Blur0 up to a radius of 0.5; else the taps that weigh, kept to 4', () {
    expect(shadowBlur(0), 0);
    expect(shadowBlur(0.2), 0);
    expect(shadowBlur(0.3625), 0);
    expect(shadowBlur(0.5), 0);
    expect(shadowBlur(0.51), 1);
    expect(shadowBlur(1), 1);
    expect(shadowBlur(1.5), 1);
    expect(shadowBlur(1.6), 2);
    expect(shadowBlur(2.67), 3);
    expect(shadowBlur(4.5), 4);
  });

  test('Blur0 covers the map in groups of 256 threads along x', () {
    for (final side in [1024, 504, 244]) {
      final g = unblurredGroups(side);
      expect(g[0] * 256, greaterThanOrEqualTo(side));
      expect((g[0] - 1) * 256, lessThan(side));
      expect(g.sublist(1), [side, 1]);
    }
  });
}
