import '../frame_plan.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'mesh_draws.dart';
import 'post_draws.dart';

export 'cascade_passes.dart' show s2AddCascades;
export 'local_shadow_passes.dart' show s2AddLocalShadows;

/// The clustered light grid's tile side in pixels and its depth slices
/// (formats/s2/lighting.md "Local lights: the light grid").
const _tile = 32, _slices = 16;

/// The frame buffer CS_LightDepthParameters writes: the grid's depth-slice
/// scale and bias (one R32G32B32A32_FLOAT texel), which the clustering and
/// the main pass read.
const _depthParameters = 'lightDepthParameters';

/// The clustered light grid: CS_LightDepthParameters fits the depth slices
/// to the view, then CS_LightClustering writes each 32-pixel tile and slice
/// its mask of light slots, one 4 × 4 × 4 group per 4 × 4 tiles and 4
/// slices. Both bind BufferCamera filled for the grid's size and group 0's
/// base light buffers (no key light, no slot mask: the grid holds every
/// listed light). [ORACLE2 ep201 Treasure Room Intro, eids 2269, 2274]
void s2AddLightGrid(S2Frame f) {
  final c = f.context;
  final d = S2PostDraws(f);
  final grid = c.targets[S2Targets.lightGrid]!;
  final camera = d.camera(grid.width, grid.height);
  final light = s2DrawLightBlocks(f, 0, 0);
  final blocks = {'BufferCamera': camera, ...light};
  c.buffer(_depthParameters, 16);
  const params = S2BufferRef(_depthParameters, format: 'R32G32B32A32_FLOAT');
  f.lightDepthParameters = const S2BufferTextureRef(params);
  d
    ..dispatch(
      'lightDepthParameters',
      d.program('CS_LightDepthParameters'),
      const [1, 1, 1],
      blocks: blocks,
      storage: {'u0': params},
    )
    ..dispatch(
      'lightClustering',
      d.program('CS_LightClustering'),
      [(grid.width + 3) ~/ 4, (grid.height + 3) ~/ 4, _slices ~/ 4],
      blocks: blocks,
      textures: {'sLightEnvDepthParameters': const S2BufferTextureRef(params)},
      storage: {'u0': const S2ImageRef(S2Targets.lightGrid)},
    );
  assert(grid.width == (c.width + _tile - 1) ~/ _tile);
}
