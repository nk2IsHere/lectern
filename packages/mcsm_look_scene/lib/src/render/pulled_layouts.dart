// The names by which the pulled passes read each season's plans, with the
// cooked data of an episode over them.
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_render/prismarine_render.dart';

import 'assets.dart';
import 'frame_programs.dart';

/// The names of S2's frames that the pulled passes read (the own-renderer
/// design, R0): the opaque geometry's G-buffer pass and the key light's
/// cascades, their rows culled per cascade on the GPU (R0d; the builder
/// makes them rows only with the pulled G-buffer), the main pass, the shadow
/// map of each local light, and the exe's blocks and material inputs
/// (formats/s2/shaders.md "BufferObject").
final slicePulledLayout = PulledLayout(
  objectRow: objectRow,
  instanceRow: instanceRow,
  passes: slicePulledPasses,
  passPrefixes: slicePulledPrefixes,
  unculledPrefixes: slicePulledPrefixes,
  cameraBlock: 'BufferCamera',
  objectBlock: 'BufferObject',
  instanceBlock: 'BufferInstance',
  materialBaseBlock: 'BufferMaterialBase',
  materialMainBlock: 'BufferMaterialMain',
  materialTexturePrefix: 'Sampler_sMaterialInput',
  uvTransforms: const [
    'sTexCoordTransform0',
    'sTexCoordTransform1',
    'sTexCoordTransform2',
    'sTexCoordTransform3',
  ],
  cascadesBuffer: 'shadowCascades',
  frustumPlanes: frustumPlanes,
);

/// The pulled passes over the cooked cache in [root], the episode's library
/// forms from `<root>/shaders` and the app's programs in their pulled forms
/// ([FramePrograms.pulled]). [replaced] holds the textures that draw from the
/// episode's files in place of the cooked ones, those of texture packs.
Pulled pulledFrom(
  FileSource root, {
  Map<String, TextureForm> replaced = const {},
}) => Pulled(
  root,
  Assets(
    root.label,
    ShaderIndex.loadFrom(root) ??
        (throw StateError('no cooked shaders in ${root.label}')),
    own: FramePrograms.loaded?.pulled,
    pulledLibrary: true,
  ),
  slicePulledLayout,
  replaced: replaced,
);

/// The cooked programs of [slice] that hold its library forms of
/// mesh_clustered, for the passes that draw them unpulled, or null for a
/// slice without a cooked cache.
ShaderIndex? sliceLibraryShaders(String slice) =>
    switch (slicePulledSource(slice)) {
      final cooked? => ShaderIndex.loadFrom(cooked),
      null => null,
    };

/// The names of S1's draws that its pulled passes read (the spec of S1's
/// cook, "Step 3 in detail"): the main pass of the shown scene, the
/// `S1Object` block as the object row, `MaterialParams` as the material and
/// the material textures by name. S1 has no instance block of the exe's; the
/// instance row is S2's, so the two share the culling stage. Its batches
/// have no sphere, so the frustum planes and the object row's matrix go
/// unread.
final ttPulledLayout = PulledLayout(
  objectRow: ttObjectRow,
  instanceRow: instanceRow,
  // The passes that draw meshes: the shown scene's, each UI scene's own
  // main pass (`main <scene>`), each render texture's view (`rtt
  // <agent>|<stem>`) and the depth of field's linear depth, each culled
  // with its own camera. The shadow maps draw a camera per tile, which one
  // view's cull cannot take, so their clusters are all drawn. A view beside
  // the shown scene's has its name behind that of its shadow passes.
  passes: const {
    'main',
    'occlusion',
    'shadow_maps',
    'glow_mask',
    'glow_over',
    'linear_depth',
    'sun_near',
    'sun_moves',
    'sun_far',
    'sun_glass',
    'key_shadow',
    'over_panes',
    'main_over',
  },
  passPrefixes: const ['main ', 'rtt ', 'lamps ', 'shadow_maps ', 'occlusion '],
  unculled: const {'shadow_maps'},
  unculledPrefixes: const ['shadow_maps '],
  cameraBlock: 'FrameInfo',
  objectBlock: 'S1Object',
  instanceBlock: 'S1Instance',
  materialBaseBlock: 'MaterialParams',
  materialMainBlock: 'S1MaterialMain',
  materialTexturePrefix: 'S1MaterialInput',
  materialTextures: ttMaterialTextures,
  tablePrefix: 'pulledTable',
  // S1's opaque draws test depth less-or-equal with no prepass: a tie goes to
  // the last draw, so the buckets keep the plan's order.
  keepOrder: true,
  uvTransforms: const [
    'sTexCoordTransform0',
    'sTexCoordTransform1',
    'sTexCoordTransform2',
    'sTexCoordTransform3',
  ],
  cascadesBuffer: 'shadowCascades',
  frustumPlanes: frustumPlanes,
);

/// S1's pulled passes over its cooked cache [root] (`pulledSource`), with
/// the app's programs and [pulledFrom]'s [replaced].
Pulled ttPulledFrom(
  FileSource root, {
  Map<String, TextureForm> replaced = const {},
}) => Pulled(
  root,
  Assets(root.label, ShaderIndex.empty(root.at('shaders'))),
  ttPulledLayout,
  replaced: replaced.map((stem, f) => MapEntry(stem, _asStored(f))),
);

/// S1 samples every texture as stored, thus a replaced one also loads ahead of
/// its first draw in the form without the sRGB view, as the cooked ones do.
TextureForm _asStored(TextureForm f) => (
  width: f.width,
  height: f.height,
  vkFormat:
      const {50: 44, 43: 37}[f.vkFormat] ??
      switch (f.vkFormat) {
        132 || 134 || 136 || 138 || 146 => f.vkFormat - 1,
        final other => other,
      },
  levels: f.levels,
);
