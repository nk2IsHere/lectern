// A set's blend, variant and material constants under its agent's look.
part of 'look_binding.dart';

extension _LookConstants on LookBinding {
  /// The texture a set draws: its instance's `<stem> - Texture` key when a
  /// chore set it, else the Shader* override, else its own. Both writers
  /// end in the same callback (0x6a4790 → 0x6a0870), last one wins; a set
  /// key winning covers S1's data (INFERRED).
  static String? _textureFor(AgentLook look, _Draw d) =>
      look.textureKey(d.tt.diffuseTexture) ??
      look.textureKey(d.tt.diffuseFile) ??
      d.overrideTexture;

  static final _lightMapSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );
  static final _emissiveSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
  );

  /// The environment and normal maps: point sampled and wrapping like the
  /// diffuse (every Ep101/102 one is a nearest, repeat T3Texture).
  static final _auxSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.repeat,
    heightAddressMode: gpu.SamplerAddressMode.repeat,
  );

  /// The alpha mode [tt] draws with under [look]'s keys now.
  static int _modeOf(TtMaterial tt, AgentLook look) => drawAlphaMode(
    tt,
    instanceMode: look.textureInstance(tt.diffuseTexture).alphaMode,
    forced: look.alphaForced,
  );

  static DrawBlend _blendOf(TtMaterial tt, AgentLook look) =>
      _kindOf(tt, _modeOf(tt, look), look);

  /// The draw's blend for alpha [mode]. An opaque draw goes on the alpha
  /// path (alpha 1, the one flutter_scene pass sorted by Render Layer and
  /// depth, whose blend material writes alpha 1 without VAR_ALPHA) when the
  /// exe draws it in Main_Alpha ([drawsOnAlphaPath], draw builder
  /// 0x6a2005: a mode other than 0/3 before the demotion of modes 1–3, or
  /// the agent's alpha-path flag [AgentLook.alphaPath]: Render Constant
  /// Alpha set, or Force As Alpha), or with `Render Depth Test` false (the
  /// pass that draws a material with its own depth test). Ep102's Next
  /// Time On fill (layer 1) at Constant Alpha 1 hides the layer-0 logo; the
  /// Ep103 Witherstorm (Force As Alpha, layer −2) covers the clouds
  /// (layer −5) [ORACLE 2026-10-24].
  static DrawBlend _kindOf(TtMaterial tt, int mode, AgentLook look) {
    final k = drawBlendOf(mode);
    if (k != DrawBlend.opaque) return k;
    final alphaPath =
        !look.renderDepthTest ||
        drawsOnAlphaPath(
          tt,
          instanceMode: look.textureInstance(tt.diffuseTexture).alphaMode,
          forced: look.alphaForced,
          agentAlphaPath: look.alphaPath,
        );
    return alphaPath ? DrawBlend.blend : k;
  }

  /// The TtMesh variant for [kind] (the blend path's depth write follows
  /// the agent's effDWA).
  static String _assetFor(DrawBlend kind, AgentLook look) {
    final path = ttMeshMaterialAsset(
      blend: kind != DrawBlend.opaque,
      additive: kind == DrawBlend.add,
      depthWrite: kind == DrawBlend.blend && look.blendDepthWrite,
    );
    // The blend fmat under its own blend equation (multiply, subtract) or
    // with no depth test is a variant of its own.
    return '$path${ttBlendEquation(kind) == null ? '' : '#${kind.name}'}'
        '${look.renderDepthTest || kind == DrawBlend.opaque ? '' : '#nodepth'}';
  }

  static bool _sameInputs(List<Object?>? a, List<Object?> b) {
    if (a == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// [tt]'s material constants under the agent's [look] and the [scene]'s
  /// keys this frame.
  static SpecParams _spec(TtMaterial tt, AgentLook look) => specularParams(
    materialColor: tt.specularColor,
    power: tt.specularPower,
    reflectivity: tt.reflectivity,
    agent: look,
  );

  static Map<String, Vector4> _constants(
    TtMaterial tt,
    AgentLook look,
    SceneLook scene,
    double exposure,
    SpecParams spec,
    bool specOn, [
    Vector4? colorPlane,
  ]) => _constantsFor(
    tt,
    look,
    scene,
    exposure,
    spec,
    specOn,
    colorPlane,
    mode: _modeOf(tt, look),
    instance: look.textureInstance(tt.diffuseTexture),
    emissiveKey: 1,
  );

  static Map<String, Vector4> _constantsFor(
    TtMaterial tt,
    AgentLook look,
    SceneLook scene,
    double exposure,
    SpecParams spec,
    bool specOn,
    Vector4? colorPlane, {
    required int mode,
    required TextureInstanceKeys instance,
    required double emissiveKey,
  }) {
    final m = _materialConstants(
      tt,
      look,
      scene,
      exposure,
      colorPlane,
      mode,
      instance,
      emissiveKey,
    );
    final c = spec.color;
    // A specular variant lights per pixel, skinned or not (S2 §2); so does
    // BUMP_TEXTURE (ps 295: the lights take the bumped normal).
    if (specOn || tt.normalMap != null) m['mode']!.y = 1;
    m['aux'] = surfaceMapParams(tt);
    final detail = detailParams(tt, look);
    m['detail_xform'] = detail.xform;
    m['detail_move'] = detail.move;
    m['spec'] = Vector4(spec.a, spec.b, spec.intensity, specOn ? 1 : 0);
    m['spec_color'] = Vector4(c.x, c.y, c.z, 0);
    return m;
  }

  /// [tt]'s constants for alpha [mode] (drawAlphaMode; default the set's
  /// under [look]) with its texture [instance] keys and the emissive
  /// instance's Light Intensity Emissive [emissiveKey].
  static Map<String, Vector4> _materialConstants(
    TtMaterial tt,
    AgentLook look,
    SceneLook scene,
    double exposure, [
    Vector4? colorPlane,
    int? mode,
    TextureInstanceKeys? instance,
    double emissiveKey = 1,
  ]) {
    final m = mode ?? _modeOf(tt, look);
    return materialParams(
      family: tt.family,
      alphaTest: modeAlphaTests(m),
      vertexColor: tt.vertexColor,
      lightmapScale: tt.lightmapScale,
      lightmapOnUv1: tt.lightmapUvSet == 1,
      materialDiffuse: tt.diffuseColor,
      materialAmbient: tt.ambientColor,
      agent: look,
      diffuseTexture: tt.diffuseTexture,
      sceneFog: (
        enabled: scene.fogEnabled,
        near: scene.fogNear,
        far: scene.fogFar,
        color: scene.fogColor,
      ),
      emissiveIntensity: tt.emissive == null
          ? 0
          : LookBinding.emissiveIntensity * emissiveKey,
      exposure: exposure,
      colorPlane: colorPlane,
      varAlpha: modeHasVarAlpha(m),
      instance: instance ?? look.textureInstance(tt.diffuseTexture),
    );
  }
}
