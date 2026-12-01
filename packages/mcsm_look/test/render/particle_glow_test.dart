import 'package:mcsm_look/src/render/builder/particle_glow.dart';
import 'package:test/test.dart';

void main() {
  test('flames, sparks and glows glow, their smoke and dust do not', () {
    for (final n in [
      'fx_fireTorchEmitter.sprite',
      'fx_embersEmitter.sprite',
      'fx_sparksSwords.sprite',
      'fx_medallionOrderGlowCyan.sprite',
      'fx_lightningStreaks.sprite',
    ]) {
      expect(glowingParticle(n), isTrue, reason: n);
    }
    for (final n in [
      'fx_torchSmokeMobile.sprite',
      'fx_smokeFireblock.sprite',
      'fx_dustEmitter.sprite',
      'fx_rain.sprite',
      null,
    ]) {
      expect(glowingParticle(n), isFalse, reason: n);
    }
  });
}
