// A material input that no texture fills binds the exe's static black
// texture: Ep203's free-build blocks (obj_blockDirtA, whose material leaves
// input 4 an empty handle) sample it as (0, 0, 0, 0).
// [formats/s2/materials.md "Empty texture inputs"]
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

void main() {
  test('every material input defaults to one transparent black texel', () {
    final first = materialInputDefault('Sampler_sMaterialInput0')!;
    for (var i = 0; i < 16; i++) {
      final t = materialInputDefault('Sampler_sMaterialInput$i');
      expect(t, isNotNull, reason: 'input $i');
      expect(identical(t!.$1, first.$1), isTrue, reason: 'input $i');
    }
    final texel = first.$1 as ConstantTexture;
    expect(texel.format, 'R8G8B8A8_UNORM');
    expect(texel.texel, [0, 0, 0, 0]);
    expect(first.$2!.address, ['wrap', 'wrap', 'clamp']);
  });

  test('other textures have no material default', () {
    expect(materialInputDefault('Sampler_sMaterialInput16'), isNull);
    expect(materialInputDefault('Sampler_sDiffuseMap'), isNull);
    expect(materialInputDefault('Sampler_sLightMap0'), isNull);
  });
}
