part of 'look_passes.dart';

/// S1's programs, the app's effects (mcsm_look_scene's `shaders/effects/`)
/// by their forms.
abstract final class LookPrograms {
  static final _mesh = EffectForms(effectTable['mesh/mesh_four_lights']!);
  static final _meshForms = [
    for (final skinned in [0, 1])
      for (final blend in [0, 1, 2]) _mesh.program([skinned, blend]),
  ];
  static final _outline = EffectForms(effectTable['mesh/outline_hull']!);
  static final _outlineForms = [
    for (final skinned in [0, 1]) _outline.program([skinned]),
  ];
  static final _prepare = EffectForms(effectTable['post/rgbm_glow_prepare']!);
  static final _prepareForms = [
    for (final over in [0, 1]) _prepare.program([over]).pixel,
  ];

  /// The main pass's program of a mesh with the blend [blend], 0 opaque, 1
  /// add and 2 alpha blend.
  static EffectProgram mesh(bool skinned, int blend) =>
      _meshForms[(skinned ? 3 : 0) + blend];

  /// The program of a toon outline's hull.
  static EffectProgram outline(bool skinned) => _outlineForms[skinned ? 1 : 0];

  /// GlowPrepare, with the alpha-path sets' mask when [over].
  static String glowPrepare(bool over) => _prepareForms[over ? 1 : 0];

  /// Whether the vertex stage [vertex] is a skinned form.
  static bool skinned(String vertex) => vertex.endsWith(_skinned);

  // alloc-cold: once per skinned draw object.
  /// The unskinned form of the skinned vertex stage [vertex].
  static String unskinned(String vertex) =>
      '${vertex.substring(0, vertex.length - _skinned.length)}.vert';
  static const _skinned = '.SKINNED_1.vert';

  static const screen = 'post/screen_ndc.vert';
  static const resolve = 'post/scene_resolve.frag';
  static const fxaa = 'post/fxaa.frag';
  static const viewDepth = 'depth/view_depth.frag';
  static const glowMask = 'mesh/glow_mask.frag';
  static const glowEmissiveMask = 'mesh/glow_emissive_mask.frag';
  static const glowEmissiveMax = 'mesh/glow_emissive_max.frag';
  static const rgbmEncode = 'post/rgbm_encode.frag';
  static const rgbmBlur = 'post/rgbm_blur.frag';
  static const glowComposite = 'post/rgbm_glow_composite.frag';
  static const dofHalf = 'post/dof_half_box.frag';
  static const dofBlur = 'post/dof_blur_taps.frag';
  static const dofComposite = 'post/dof_composite.frag';
  static const smaaWeights = 'post/smaa27_weights.frag';
  static const smaaBlend = 'post/smaa27_blend.frag';
  static final _sunlit = EffectForms(effectTable['mesh/mesh_sunlit']!);
  static final _sunlitForms = [
    for (final bounce in [0, 1])
      for (final f in SunlitForm.values)
        _sunlit.program([0, bounce, f.index]).pixel,
  ];

  /// The pixel stage of a set in the light of a look by its [form], with the
  /// light of the surroundings of the look when [bounce].
  static String sunlit(SunlitForm form, {required bool bounce}) =>
      _sunlitForms[(bounce ? SunlitForm.values.length : 0) + form.index];

  /// Whether the pixel stage [pixel] is one of [sunlit].
  static bool isSunlit(String? pixel) =>
      pixel != null && _sunlitForms.contains(pixel);
  static const sunGlass = 'shadow/sun_glass.frag';
  static final _over = EffectForms(effectTable['mesh/mesh_sunlit_over']!);
  static final _overForms = [
    for (final k in _Over.values) _over.program([0, k.index]).pixel,
  ];

  /// The pixel stage of a set over the opaque scene by its KIND.
  static String over(int kind) => _overForms[kind];

  /// Whether the pixel stage [pixel] is one of [over].
  static bool isOver(String? pixel) =>
      pixel?.startsWith('mesh/mesh_sunlit_over') ?? false;
  static const sky = 'mesh/mesh_sky_display.frag';
  static final _softCloud = EffectForms(effectTable['mesh/mesh_cloud_soft']!);
  static final _softCloudForms = [
    for (final look in [0, 1]) _softCloud.program([0, look]).pixel,
  ];

  /// The pixel stage of a soft cloud, in the sky of a look when [look].
  static String softCloud({required bool look}) =>
      _softCloudForms[look ? 1 : 0];

  /// The vertex stage of panes of glass without their rims.
  static const thinBox = 'mesh/mesh_thin_box.vert';

  static const caster = 'shadow/caster.frag';
  static const occlusion = 'shadow/occlusion.frag';

  /// [occlusion] for a character in the light of a look, with one value for
  /// each texel of its skin.
  static const occlusionTexels = 'shadow/occlusion.TEXELS_1.frag';
  static const occlusionDepth = 'shadow/occlusion_depth.frag';
  static const occlusionDepthSolid = 'shadow/occlusion_depth.SOLID_1.frag';
  static const occlusionFilter = 'shadow/occlusion_filter.frag';
}
