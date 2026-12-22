import 'package:prismarine_frame/prismarine_frame.dart';

import 'effect_passes.dart';
import 'frame_targets.dart';
import 'mesh_draws.dart';
import 'post_draws.dart';

export 'cascade_passes.dart' show addCascades;
export 'local_shadow_passes.dart' show addLocalShadows;

/// The clustered light grid's tile side in pixels and its depth slices
/// (formats/s2/lighting.md "Local lights: the light grid").
const _tile = 32, _slices = 16;

/// CS_LightDepthParameters and CS_LightClustering as the app's kernels, and
/// the blocks they read.
const lightDepthParametersKernel = 'compute/light_depth_parameters.comp',
    lightClusteringKernel = 'compute/light_clustering.comp',
    lightBlocks = ['BufferCamera', 'BufferLightEnv', 'BufferLightEnvData_High'];

/// The frame buffer CS_LightDepthParameters writes: the grid's depth-slice
/// scale and bias (one R32G32B32A32_FLOAT texel), which the clustering and
/// the main pass read.
const _depthParameters = 'lightDepthParameters';
const _parameters = BufferRef(_depthParameters, format: 'R32G32B32A32_FLOAT');

/// The depth slices of the light grid as the shaders read them.
const lightSlicesTexture = BufferTextureRef(_parameters);

/// The clustered light grid: CS_LightDepthParameters fits the depth slices
/// to the view, then CS_LightClustering writes each 32-pixel tile and slice
/// its mask of light slots, one 4 × 4 × 4 group per 4 × 4 tiles and 4
/// slices. Both bind BufferCamera filled for the grid's size and group 0's
/// base light buffers (no key light, no slot mask: the grid holds every
/// listed light). [ORACLE2 ep201 Treasure Room Intro, eids 2269, 2274]
void addLightGrid(BuildFrame f) {
  final c = f.context;
  final d = PostDraws(f);
  // The tiles of the size the 3D view is worked out at: the grid's own
  // size is the view's, for the UI views (EffectPasses's render scale).
  final gw = (c.width + _tile - 1) ~/ _tile;
  final gh = (c.height + _tile - 1) ~/ _tile;
  final camera = d.camera(gw, gh);
  final light = drawLightBlocks(f, 0, 0);
  final blocks = {'BufferCamera': camera, ...light};
  c.buffer(_depthParameters, 16);
  f.lightDepthParameters = lightSlicesTexture;
  d
    ..dispatchEffect(
      'lightDepthParameters',
      lightDepthParametersKernel,
      const [1, 1, 1],
      uses: lightBlocks,
      blocks: blocks,
      storage: {'u0': _parameters},
    )
    ..dispatchEffect(
      'lightClustering',
      lightClusteringKernel,
      [(gw + 3) ~/ 4, (gh + 3) ~/ 4, _slices ~/ 4],
      uses: lightBlocks,
      blocks: blocks,
      textures: {'sLightEnvDepthParameters': lightSlicesTexture},
      storage: {'u0': const ImageRef(TargetNames.lightGrid)},
    );
  assert(c.targets[TargetNames.lightGrid]!.width >= gw);
}
