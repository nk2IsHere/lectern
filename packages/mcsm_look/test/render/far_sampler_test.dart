import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/mesh_resources.dart';
import 'package:mcsm_look/src/render/builder/texture_filter.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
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

  test('is on with a look, and as the player sets it', () {
    PassSet of(Map<String, Object?> prefs, {bool look = false}) => _Passes()
      ..prefs = RenderPrefs.fromPrefs(prefs)
      ..look = look ? LookSlot(_Look()) : null;
    const key = RenderPrefs.smoothFarKey;
    expect(of({}).smoothFar, isFalse);
    expect(of({}, look: true).smoothFar, isTrue);
    expect(of({key: 1}).smoothFar, isTrue);
    expect(of({key: 0}, look: true).smoothFar, isFalse);
    final scaled = const RenderPrefs(smoothFar: 1).atHeight(2160);
    expect(scaled.smoothFar, 1);
  });
}

class _Look extends FrameLook {
  @override
  String get id => 'test';

  @override
  FrameLookPasses open() => _LookPasses();
}

class _LookPasses extends FrameLookPasses {
  @override
  void compose(LookInputs f, RenderPassPlan into) {}
}

class _Passes extends PassSet {
  @override
  FramePlan? build(FrameSource source) => null;

  @override
  Iterable<String> get warnings => const [];
}
