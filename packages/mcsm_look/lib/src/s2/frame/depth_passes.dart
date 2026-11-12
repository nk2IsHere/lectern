import '../../render/frame_plan.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'post_draws.dart';

/// The depth reduction's group size: 16 × 16 texels per group, each pass
/// reducing its input by that much (formats/s2/frame.md "Depth passes").
const _group = 16;

int _groups(int n) => (n + _group - 1) ~/ _group;

/// FX_CreateLinearDepth from the scene depth, then CS_DepthReduction's
/// three passes down to the view's depth range for the cascade fit
/// (formats/s2/frame.md "The pass list", "Depth passes").
void addDepthPasses(BuildFrame f) {
  final d = PostDraws(f);
  final c = f.context;
  final w = c.width, h = c.height;
  d.draw(
    'linearDepth',
    d.program('FX_CreateLinearDepth'),
    colors: [PostDraws.cleared(TargetNames.linearDepth)],
    blocks: {'BufferCamera': f.camera},
    textures: {'Sampler_sDepthBufferMap': PostDraws.tex(TargetNames.depth)},
  );
  final w1 = _groups(w), h1 = _groups(h);
  final w2 = _groups(w1), h2 = _groups(h1);
  final r1 = c.target(
    'depthReduce1',
    TargetSpec(w1, h1, 'R16G16B16A16_UNORM', storage: true),
  );
  final r2 = c.target(
    'depthReduce2',
    TargetSpec(w2, h2, 'R16G16B16A16_UNORM', storage: true),
  );
  c.buffer(TargetNames.depthRange, 16);
  // Each pass binds BufferCamera filled for the size it reads.
  d.dispatch(
    'depthReduce0',
    d.program('CS_DepthReduction_Pass0'),
    [w1, h1, 1],
    blocks: {'BufferCamera': d.camera(w, h)},
    textures: {
      'Sampler_sPostOutput0': PostDraws.tex(TargetNames.linearDepth),
      'Sampler_sPostInput1': PostDraws.tex(TargetNames.depth),
    },
    storage: {'u0': ImageRef(r1)},
  );
  d.dispatch(
    'depthReduceN',
    d.program('CS_DepthReduction_PassN'),
    [w2, h2, 1],
    blocks: {'BufferCamera': d.camera(w1, h1)},
    textures: {'Sampler_sPostOutput0': PostDraws.tex(r1)},
    storage: {'u0': ImageRef(r2)},
  );
  d.dispatch(
    'depthReduceFinal',
    d.program('CS_DepthReduction_PassFinal'),
    [1, 1, 1],
    blocks: {'BufferCamera': d.camera(w2, h2)},
    textures: {'sBufferDepthRange': PostDraws.tex(r2)},
    storage: {
      'u0': const BufferRef(
        TargetNames.depthRange,
        size: 16,
        format: 'R32G32B32A32_FLOAT',
      ),
    },
  );
}
