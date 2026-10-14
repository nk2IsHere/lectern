import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// ShaderOverrideTexture (0x7386d0), ShaderOverrideAllTextures (0x73a7c0),
/// ShaderRestoreAllTextures (0x73a950), ShaderHideTexture (0x7383c0): one
/// agent's slot-0 texture instances, keyed by their own (original) texture
/// (docs/formats/visual.md). Button.lua swaps a button's texture per
/// platform; Inventory.lua puts each item's icon on its slot.
void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());

  TextureOverrides of(String agent) =>
      f.session.textureOverrides(f.session.scenes.findAgent(agent)!);

  test('an override swaps one texture by its original stem', () {
    final v0 = f.session.textureOverrideVersion;
    f.run('ShaderOverrideTexture("Hero", "a_default.d3dtx", "a_pc.d3dtx")');
    expect(of('Hero').textureFor('a_default'), 'a_pc');
    expect(of('Hero').textureFor('other'), 'other');
    expect(f.session.textureOverrideVersion, greaterThan(v0));
    // Button.lua's SetTexture: always from the mesh's own default.
    f.run('ShaderOverrideTexture("Hero", "a_default", "a_select")');
    expect(of('Hero').textureFor('a_default'), 'a_select');
    f.run('ShaderOverrideTexture("Hero", "a_default", "a_default")');
    expect(of('Hero').textureFor('a_default'), 'a_default');
  });

  test('all textures, then restore', () {
    f.run('ShaderOverrideAllTextures("Hero", "trigger_keyboard.d3dtx")');
    expect(of('Hero').textureFor('x'), 'trigger_keyboard');
    expect(of('Hero').textureFor('y'), 'trigger_keyboard');
    f.run('ShaderRestoreAllTextures("Hero")');
    expect(of('Hero').textureFor('x'), 'x');
  });

  test('hide and show a texture\'s sets', () {
    f.run('ShaderHideTexture("Hero", "a_default", true)');
    expect(of('Hero').hidden('a_default'), isTrue);
    expect(of('Hero').hidden('b'), isFalse);
    f.run('ShaderHideTexture("Hero", "a_default", false)');
    expect(of('Hero').hidden('a_default'), isFalse);
  });
}
