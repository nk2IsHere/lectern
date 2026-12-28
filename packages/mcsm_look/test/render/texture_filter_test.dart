import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart' show SamplerState;
import 'package:test/test.dart';

/// The filters of the corrections of the original games.
void main() {
  // The sampler state of most textures: wrapped and without a filter.
  final shipped = textureSampler(0x11);

  test('the texture of a block is smooth where it is small', () {
    final s = correctedSampler('tile_grassTop', shipped);
    expect(
      (s.minLinear, s.mipLinear, s.magLinear, s.anisotropy),
      (true, true, false, 16),
    );
    expect(s.address, shipped.address);
  });

  test('a noisy skin starts at its second mip level', () {
    final SamplerState(:minLod, :minLinear, :magLinear) = correctedSampler(
      'skM1_prismarineSoldier_skin',
      shipped,
    );
    expect((minLod, minLinear, magLinear), (1, false, false));
  });

  test('other textures keep the sampler of the game', () {
    expect(correctedSampler('skM1_jesse201_head', shipped), same(shipped));
    final filtered = textureSampler(0x111);
    expect(correctedSampler('tile_grassTop', filtered), same(filtered));
  });
}
