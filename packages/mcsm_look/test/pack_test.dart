import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'lighting_test.dart' show light;

void main() {
  materialParamsTests();
  test('slot i packs into SoA lane 3 − i with falloff, wrap and colour × fade '
      '× diffuse intensity; unlit slots pack black (LRE §2.5)', () {
    final key = light(
      'a_key',
      minD: 300,
      maxD: 300,
      wrap: 0.3,
      at: Vector3(1, 2, 3),
      color: Vector4(1, 0.5, 0.25, 1),
    );
    final p = light('b_p', at: Vector3(4, 5, 6));
    final o = ObjectLighting(
      [LightSlot(key, 1, lit: true), LightSlot(p, 0.5, lit: false)],
      [for (var k = 0; k < 9; k++) Vector3.all(k.toDouble())],
      Vector3.zero(),
      null,
      true,
    );
    final m = packLighting(o);
    expect(m['light_px']!.w, 1);
    expect(m['light_py']!.z, 5);
    expect(m['light_r']!.w, 1);
    expect(m['light_g']!.w, 0.5);
    expect(m['light_r']!.z, 0); // lit: false
    expect(m['light_min']!.w, 256);
    expect(m['light_inv']!.w, closeTo(-256 / 300, 1e-6));
    expect(m['light_wa']!.w, closeTo(1 / 1.3, 1e-6));
    expect(m['light_wa']!.x, 1); // unused lane
    expect(m['sh3']!.xyz, Vector3.all(3));
    expect(m['sh_min']!.w, 1); // VAR_SH
  });
}

void materialParamsTests() {
  test('material constants: families, alpha ref, vertex alpha, colours and '
      'fog with the agent override (LRE §2.2, §2.3)', () {
    // Built through AgentLook/SceneLook readers on plain maps.
    final agent = AgentLook.read(
      'A',
      (a, k) => switch (k) {
        'Fog Override settings' => true,
        'Fog Mesh Enabled' => true,
        'Fog Mesh Near Plane' => 2.0,
        'Fog Mesh Far Plane' => 6.0,
        'Fog Mesh Color' => [0.69, 0.05, 0.0, 1.0],
        'Render Diffuse Color' => [0.5, 1.0, 1.0, 1.0],
        'Render Emission Color' => [0.1, 0.0, 0.0, 0.0],
        _ => null,
      },
    );
    final p = materialParams(
      family: Family.skinned,
      alphaTest: true,
      vertexColor: false,
      lightmapScale: 1,
      lightmapOnUv1: true,
      materialDiffuse: Vector4(1, 0.5, 1, 1),
      materialAmbient: Vector4(0, 0.2, 0, 1),
      agent: agent,
      sceneFog: (
        enabled: false,
        near: 50.0,
        far: 290.0,
        color: Vector4(0.7, 0.6, 1, 1),
      ),
      emissiveIntensity: 0,
      exposure: 1,
    );
    expect(p['mode'], Vector4(0, 1, 1, 0));
    expect(p['lm']!.y, 0.5); // module_renderable's Render Sorted Alpha Ref
    expect(p['diffuse_color']!.xyz, Vector3(0.5, 0.5, 1));
    expect(p['ambient_color']!.xyz, Vector3(0.1, 0.2, 0));
    expect(p['misc']!.z, 1); // the override turns fog on for this agent
    expect(p['fog_params']!.x, 2);
    expect(p['fog_params']!.y, closeTo(1 / 4, 1e-9));
    // The override differs from the scene: the mesh's own colour.
    expect(p['fog_color']!.x, closeTo(0.69, 1e-6));
    expect(p['fog_color']!.w, 1);
  });

  test('Fog Mesh Color only while the override differs from the scene fog; '
      'mesh fog off zeroes the colour', () {
    Map<String, Vector4> params(
      Map<String, Object?> keys, {
      bool sceneOn = true,
    }) => materialParams(
      family: Family.lightmapped,
      alphaTest: false,
      vertexColor: false,
      lightmapScale: 1,
      lightmapOnUv1: true,
      materialDiffuse: Vector4.all(1),
      materialAmbient: Vector4(0, 0, 0, 1),
      agent: AgentLook.read('A', (a, k) => keys[k]),
      sceneFog: (
        enabled: sceneOn,
        near: 100.0,
        far: 220.0,
        color: Vector4(0.25, 0, 0, 1),
      ),
      emissiveIntensity: 0,
      exposure: 1,
    );
    const lava = {
      'Fog Override settings': true,
      'Fog Mesh Enabled': true,
      'Fog Mesh Near Plane': 10.0,
      'Fog Mesh Far Plane': 150.0,
      'Fog Mesh Color': [0.694118, 0.054902, 0.0, 1.0],
    };
    final p = params(lava);
    expect(p['misc']!.z, 1);
    expect(p['fog_params']!.x, 10);
    expect(p['fog_color']!.x, closeTo(0.694118, 1e-6));
    // Also with the scene's fog off: the mesh's block has its own colour.
    expect(
      params(lava, sceneOn: false)['fog_color']!.x,
      closeTo(0.694118, 1e-6),
    );
    // The same enabled/near/far as the scene: the view's block (scene colour).
    final same = params({
      ...lava,
      'Fog Mesh Near Plane': 100.0,
      'Fog Mesh Far Plane': 220.0,
    });
    expect(same['fog_color']!.x, closeTo(0.25, 1e-6));
    // A skydome: override on, mesh fog off → colour 0, no fog.
    final sky = params({'Fog Override settings': true});
    expect(sky['misc']!.z, 0);
    expect(sky['fog_color'], Vector4.zero());
    // No override: the scene's.
    expect(params(const {})['fog_color']!.x, closeTo(0.25, 1e-6));
  });

  test('misc.w is VAR_ALPHA; Constant Alpha × Multiply in [0, 1) forces '
      'alpha', () {
    AgentLook agent(Object? alpha, [Object? multiply]) => AgentLook.read(
      'A',
      (a, k) => switch (k) {
        'Render Constant Alpha' => alpha,
        'Render Constant Alpha Multiply' => multiply,
        _ => null,
      },
    );
    expect(agent(null).alphaForced, isFalse);
    expect(agent(-1.0).alphaForced, isFalse);
    expect(agent(1.0).alphaForced, isFalse);
    expect(agent(0.0).alphaForced, isTrue);
    expect(agent(0.5).alphaForced, isTrue);
    expect(agent(1.0, 0.5).alphaForced, isTrue);
    Vector4 misc({required bool varAlpha}) => materialParams(
      family: Family.vertexLit,
      alphaTest: false,
      vertexColor: false,
      lightmapScale: 1,
      lightmapOnUv1: false,
      materialDiffuse: Vector4.all(1),
      materialAmbient: Vector4.zero(),
      agent: agent(null),
      sceneFog: (enabled: false, near: 0.0, far: 1.0, color: Vector4.zero()),
      emissiveIntensity: 0,
      exposure: 1,
      varAlpha: varAlpha,
    )['misc']!;
    expect(misc(varAlpha: true).w, 1);
    expect(misc(varAlpha: false).w, 0);
  });

  test('texture instance keys: Alpha Mode, Alpha, Alpha Ref, Glow Intensity '
      'and Light Intensity', () {
    final agent = AgentLook.read(
      'obj_spotlightCone',
      (a, k) => switch (k) {
        'color_FFFFFF - Alpha Mode' => {r'$type': 'BlendMode', 'mVal': 8},
        'color_FFFFFF - Alpha' => 0.3,
        'color_FFFFFF - Glow Intensity' => 1.0,
        'color_FFFFFF - Light Intensity' => 2.0,
        'color_FFFFFF - Alpha Ref' => 0.25,
        'Render Constant Alpha' => 0.5,
        _ => null,
      },
    );
    final keys = agent.textureInstance('color_FFFFFF.d3dtx');
    expect(keys.alphaMode, 8);
    expect(keys.alpha, closeTo(0.3, 1e-9));
    expect(keys.glow, 1);
    expect(keys.lightIntensity, 2);
    expect(agent.textureInstance('other.d3dtx'), TextureInstanceKeys.none);
    expect(agent.textureInstance(null), TextureInstanceKeys.none);
    final p = materialParams(
      family: Family.vertexLit,
      alphaTest: false,
      vertexColor: false,
      lightmapScale: 1,
      lightmapOnUv1: false,
      materialDiffuse: Vector4.all(1),
      materialAmbient: Vector4.zero(),
      agent: agent,
      diffuseTexture: 'color_FFFFFF.d3dtx',
      sceneFog: (enabled: false, near: 0.0, far: 1.0, color: Vector4.zero()),
      emissiveIntensity: 0,
      exposure: 1,
      instance: keys,
    );
    // sAlphaRef = the instance's; sVertexAlpha = 0.5 × 0.3; diffuse × 2.
    expect(p['lm']!.y, 0.25);
    expect(p['lm']!.z, closeTo(0.15, 1e-6));
    expect(p['diffuse_color'], Vector4(2, 2, 2, 2));
  });

  test('Light Intensity Diffuse scales the diffuse colour with Light '
      'Intensity; Light Intensity, Light Intensity Specular and Light Color '
      'Specular scale the specular (Town Fair Hall: Lydia 0.8 × 0.9)', () {
    final agent = AgentLook.read(
      'Lydia',
      (a, k) => switch (k) {
        'skM1_lydia - Light Intensity' => 0.8,
        'skM1_lydia - Light Intensity Diffuse' => 0.9,
        'skM1_lydia - Light Intensity Specular' => 0.5,
        'skM1_lydia - Light Color Specular' => [0.25, 0.5, 1.0, 1.0],
        'Render Specular Intensity' => 2.0,
        _ => null,
      },
    );
    final keys = agent.textureInstance('skM1_lydia.d3dtx');
    expect(keys.lightIntensityDiffuse, closeTo(0.9, 1e-9));
    final p = materialParams(
      family: Family.skinned,
      alphaTest: false,
      vertexColor: false,
      lightmapScale: 1,
      lightmapOnUv1: false,
      materialDiffuse: Vector4.all(1),
      materialAmbient: Vector4.zero(),
      agent: agent,
      diffuseTexture: 'skM1_lydia.d3dtx',
      sceneFog: (enabled: false, near: 0.0, far: 1.0, color: Vector4.zero()),
      emissiveIntensity: 0,
      exposure: 1,
      instance: keys,
    );
    for (var i = 0; i < 4; i++) {
      expect(p['diffuse_color']![i], closeTo(0.72, 1e-6));
    }
    final s = specularParams(
      materialColor: Vector4.all(1),
      power: 20,
      reflectivity: 0.5,
      agent: agent,
      instance: keys,
    );
    // 0.8 × (2 × 0.5) × 0.5; the colour × (0.25, 0.5, 1).
    expect(s.intensity, closeTo(0.4, 1e-9));
    expect(s.rawColor.x, closeTo(0.25 * agent.specularColor.x, 1e-9));
    expect(s.rawColor.y, closeTo(0.5 * agent.specularColor.y, 1e-9));
  });

  test('uv_xform: the diffuse texture\'s Move U/V and Scale U/V keys '
      '(fx_blockBreak\'s crack stage)', () {
    Map<String, Vector4> params(AgentLook agent, String? texture) =>
        materialParams(
          family: Family.vertexLit,
          alphaTest: false,
          vertexColor: false,
          lightmapScale: 1,
          lightmapOnUv1: false,
          materialDiffuse: Vector4.all(1),
          materialAmbient: Vector4.zero(),
          agent: agent,
          diffuseTexture: texture,
          sceneFog: (
            enabled: false,
            near: 0.0,
            far: 1.0,
            color: Vector4.zero(),
          ),
          emissiveIntensity: 0,
          exposure: 1,
        );
    final keyed = AgentLook.read(
      'fx_blockBreak',
      (a, k) => switch (k) {
        'fx_mcBlockBreak - Move V' => 0.3125,
        'fx_mcBlockBreak - Scale U' => 2.0,
        _ => null,
      },
    );
    expect(
      params(keyed, 'fx_mcBlockBreak.d3dtx')['uv_xform'],
      Vector4(2, 1, 0, 0.3125),
    );
    // Unkeyed (or no diffuse texture): the exe's defaults, Scale 1, Move 0.
    expect(params(keyed, 'other.d3dtx')['uv_xform'], Vector4(1, 1, 0, 0));
    expect(params(keyed, null)['uv_xform'], Vector4(1, 1, 0, 0));
    // Scale Origin U/V (default 0): the texture matrix scales about it
    // (T(−o)·S·T(o), then + Move), so uv' = (uv − o)·s + o + m.
    // ui_peek_arrow's idle: Scale V 0.75 about 0.5, Move U 0.38.
    final peek = AgentLook.read(
      'ui_peek_arrow2',
      (a, k) => switch (k) {
        'ui_peek_arrow - Move U' => 0.375,
        'ui_peek_arrow - Scale V' => 0.75,
        'ui_peek_arrow - Scale Origin U' => 0.5,
        'ui_peek_arrow - Scale Origin V' => 0.5,
        _ => null,
      },
    );
    expect(
      params(peek, 'ui_peek_arrow.d3dtx')['uv_xform'],
      Vector4(1, 0.75, 0.375, 0.125),
    );
  });

  // `<diffuse stem> - Visible` (bool, default true) hides one triangle set
  // (formats/telltale/visual/materials.md "Visible, Texture and Light Color
  // Diffuse keys"): the QTE key icons' layers are hidden this way.
  test('textureVisible: the diffuse texture\'s Visible key, default true', () {
    final look = AgentLook.read(
      'ui_actionInWorld_x_icon',
      (a, k) => switch (k) {
        'ui_action_PromptKeyboardProgressQ - Visible' => false,
        'ui_action_PromptKeyboardText - Visible' => true,
        _ => null,
      },
    );
    expect(
      look.textureVisible('ui_action_PromptKeyboardProgressQ.d3dtx'),
      isFalse,
    );
    expect(look.textureVisible('ui_action_PromptKeyboardText.d3dtx'), isTrue);
    expect(look.textureVisible('ui_action_PromptKeyboardFillQ.d3dtx'), isTrue);
    expect(look.textureVisible(null), isTrue);
  });

  // `<stem> - Texture` (Handle<T3Texture>, default the instance's own)
  // swaps the texture: the QTE arrow's success fill, water/lava flipbooks,
  // hearts.
  test('textureKey: the texture\'s Texture key, as a stem when it differs', () {
    final look = AgentLook.read(
      'ui_action_arrowRight',
      (a, k) => switch (k) {
        'ui_action_arrow - Texture' => 'ui_action_arrowSuccess.d3dtx',
        'fx_waterStill01 - Texture' => {
          r'$handle': '0000000000000001',
          'file': 'fx_waterStill02.d3dtx',
        },
        'own - Texture' => 'own.d3dtx',
        _ => null,
      },
    );
    expect(look.textureKey('ui_action_arrow.d3dtx'), 'ui_action_arrowSuccess');
    expect(look.textureKey('fx_waterStill01.d3dtx'), 'fx_waterStill02');
    expect(look.textureKey('own.d3dtx'), isNull);
    expect(look.textureKey('ui_action_arrowStroke.d3dtx'), isNull);
    expect(look.textureKey(null), isNull);
  });

  // `Render Texture Overrides`: texture → replacement by name,
  // "" hides the instance; TownFair's night clouds.
  test('Render Texture Overrides swap a texture by name or hide it', () {
    final look = AgentLook.read(
      'obj_cloudsTownFair',
      (a, k) => switch (k) {
        'Render Texture Overrides' => {
          r'$map': [
            ['tile_cloudsA.d3dtx', 'tile_cloudsTownFairNight.d3dtx'],
            ['tile_gone.d3dtx', ''],
          ],
        },
        'own - Texture' => 'swapped.d3dtx',
        _ => null,
      },
    );
    expect(look.textureKey('tile_cloudsA.d3dtx'), 'tile_cloudsTownFairNight');
    expect(look.textureKey('TILE_CLOUDSA.d3dtx'), 'tile_cloudsTownFairNight');
    expect(look.textureVisible('tile_cloudsA.d3dtx'), isTrue);
    expect(look.textureVisible('tile_gone.d3dtx'), isFalse);
    expect(look.textureKey('tile_gone.d3dtx'), isNull);
    expect(look.textureKey('own.d3dtx'), 'swapped');
    expect(look.textureKey('other.d3dtx'), isNull);
  });

  // `<stem> - Light Color Diffuse` (Color, rgb only, default white) tints
  // that texture instance's sets (stored at +0xc8, multiplied into the
  // diffuse constant): the heart outline is black (ui_heartContainer.prop)
  // and flashes white.
  test('the texture\'s Light Color Diffuse tints its diffuse colour', () {
    final look = AgentLook.read(
      'ui_health_heart1',
      (a, k) => switch (k) {
        'ui_heartOutline - Light Color Diffuse' => [0.0, 0.0, 0.0, 1.0],
        _ => null,
      },
    );
    Vector4 diffuse(String texture) => materialParams(
      family: Family.vertexLit,
      alphaTest: false,
      vertexColor: false,
      lightmapScale: 1,
      lightmapOnUv1: false,
      materialDiffuse: Vector4.all(1),
      materialAmbient: Vector4.zero(),
      agent: look,
      diffuseTexture: texture,
      sceneFog: (enabled: false, near: 0.0, far: 1.0, color: Vector4.zero()),
      emissiveIntensity: 0,
      exposure: 1,
    )['diffuse_color']!;
    expect(diffuse('ui_heartOutline.d3dtx'), Vector4(0, 0, 0, 1));
    expect(diffuse('ui_heartFull.d3dtx'), Vector4(1, 1, 1, 1));
  });
}
