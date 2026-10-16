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
    expect(p['fog_color']!.x, closeTo(0.7, 1e-6));
  });

  test('misc.w is VAR_ALPHA; Constant Alpha × Multiply in [0, 1) forces '
      'alpha (0x6a1cd2–0x6a1d15)', () {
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
      'and Light Intensity (0x697a60; 0x6a1fa0..0x6a2558)', () {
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

  test('uv_xform: the diffuse texture\'s Move U/V and Scale U/V keys '
      '(0x697a60; fx_blockBreak\'s crack stage)', () {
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
  });

  // `<diffuse stem> - Visible` (bool, default true) hides one triangle set
  // [EXE 0x697a60 registration, 0x6a1ed4 draw skip]: the QTE key icons'
  // layers (Progress atlas, pointer) are hidden this way.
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
  // swaps the texture [EXE 0x697aa7 registration, callback 0x6a4790 →
  // 0x6a0870]: the QTE arrow's success fill, water/lava flipbooks, hearts.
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

  // `<stem> - Light Color Diffuse` (Color, rgb only, default white) tints
  // that texture instance's sets [EXE 0x6980b1 registration, callback
  // 0x69e0a0 → +0xc8, multiplied into the diffuse constant 0x6a24a2]: the
  // heart outline is black (ui_heartContainer.prop) and flashes white.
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
