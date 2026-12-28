import 'package:mcsm_look/src/render/builder/mesh_resources.dart';
import 'package:mcsm_look/src/render/builder/texture_filter.dart';
import 'package:mcsm_look/src/render/constant_block.dart';
import 'package:test/test.dart';

void main() {
  test('smooths the world in the distance and keeps its texels close by', () {
    final shipped = textureSampler(0x11);
    expect((shipped.minLinear, shipped.mipLinear), (false, false));
    final far = farSampler('tile_dirt', shipped);
    expect((far.minLinear, far.mipLinear, far.magLinear), (true, true, false));
    expect(far.anisotropy, 16);
    expect(far.address, shipped.address);
    expect(far.maxLod, shipped.maxLod);
  });

  test('leaves skins, the interface and filtered textures alone', () {
    final shipped = textureSampler(0x11), filtered = textureSampler(0x111);
    expect(farSampler('skM1_jesse_body', shipped), same(shipped));
    expect(farSampler('ui_reticle', shipped), same(shipped));
    expect(farSampler('tile_dirt', filtered), same(filtered));
  });

  test('is off unless the player turns it on', () {
    expect(const RenderPrefs().smoothFar, isFalse);
    RenderPrefs of(Map<String, Object?> m) => RenderPrefs.fromPrefs(m);
    expect(of({RenderPrefs.smoothFarKey: 1}).smoothFar, isTrue);
    expect(of({RenderPrefs.smoothFarKey: 1}).atHeight(2160).smoothFar, isTrue);
    expect(of({}).smoothFar, isFalse);
  });
}
