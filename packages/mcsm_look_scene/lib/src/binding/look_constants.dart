// A set's blend, variant and material constants under its agent's look.
part of 'look_binding.dart';

extension _LookConstants on LookBinding {
  /// The texture a set draws: its instance's `<stem> - Texture` key when a
  /// chore set it, else the Shader* override, else its own. Both writers
  /// end in the same callback, so the last one wins; a set key winning
  /// covers S1's data [INF] (formats/telltale/visual/materials.md "Visible,
  /// Texture and Light Color Diffuse keys").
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

  // The draw's alpha mode and blend (mcsm_look's draw_constants.dart,
  // shared with the renderer's S1 frames).
  static int _modeOf(TtMaterial tt, AgentLook look) => ttDrawMode(tt, look);

  static DrawBlend _blendOf(TtMaterial tt, AgentLook look) =>
      ttDrawBlend(tt, ttDrawMode(tt, look), look);

  static DrawBlend _kindOf(TtMaterial tt, int mode, AgentLook look) =>
      ttDrawBlend(tt, mode, look);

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

  static SpecParams _spec(TtMaterial tt, AgentLook look) => ttSpec(tt, look);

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
  }) => ttDrawConstants(
    tt,
    look,
    scene,
    exposure,
    spec,
    specOn,
    colorPlane,
    mode: mode,
    instance: instance,
    emissiveKey: emissiveKey,
  );

  static Map<String, Vector4> _materialConstants(
    TtMaterial tt,
    AgentLook look,
    SceneLook scene,
    double exposure, [
    Vector4? colorPlane,
  ]) => ttMaterialParams(tt, look, scene, exposure, colorPlane);
}
