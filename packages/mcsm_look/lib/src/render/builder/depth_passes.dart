import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../tables/effect_table.g.dart';
import 'effect_passes.dart';
import 'effect_programs.dart';
import 'frame_targets.dart';
import 'post_draws.dart';

/// The depth reduction's group size: 16 × 16 texels per group, each pass
/// reducing its input by that much (formats/s2/frame.md "Depth passes").
const _group = 16;

int _groups(int n) => (n + _group - 1) ~/ _group;

/// FX_CreateLinearDepth from the scene depth, then the depth reduction
/// down to the view's depth range for the cascade fit: CS_DepthReduction's
/// three passes, the first as two draws of our own (formats/s2/frame.md
/// "The pass list", "Depth passes").
void addDepthPasses(BuildFrame f) {
  final d = PostDraws(f);
  final c = f.context;
  final w = c.width, h = c.height;
  d.effect(
    'linearDepth',
    _linearDepth,
    'FX_CreateLinearDepth',
    colors: [PostDraws.cleared(TargetNames.linearDepth)],
    blocks: {'BufferCamera': f.camera},
    textures: {'Sampler_sDepthBufferMap': PostDraws.tex(TargetNames.depth)},
  );
  final w1 = _groups(w), h1 = _groups(h);
  final w2 = _groups(w1), h2 = _groups(h1);
  final r1 = c.target('depthReduce1', _drawn(w1, h1));
  final r2 = c.target('depthReduce2', _storage(w2, h2));
  c.buffer(TargetNames.depthRange, 16);
  // Each pass binds BufferCamera filled for the size it reads.
  _OwnReduce.draw(d, f.camera, w, h);
  d.dispatchEffect(
    'depthReduceN',
    _reduceKernel,
    [w2, h2, 1],
    uses: _camera,
    blocks: {'BufferCamera': d.camera(w1, h1)},
    textures: {'Sampler_sPostOutput0': PostDraws.tex(r1)},
    storage: {'u0': ImageRef(r2)},
  );
  d.dispatchEffect(
    'depthReduceFinal',
    _reduceLastKernel,
    [1, 1, 1],
    uses: _camera,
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

/// A reduction target's spec, one object per size (specs are immutable):
/// written by a dispatch, or by a draw.
TargetSpec _storage(int w, int h) => _spec(_storageSpecs, w, h, true);
TargetSpec _drawn(int w, int h) => _spec(_drawnSpecs, w, h, false);

final _storageSpecs = <int, TargetSpec>{}, _drawnSpecs = <int, TargetSpec>{};

TargetSpec _spec(Map<int, TargetSpec> of, int w, int h, bool storage) =>
    // alloc: once per size
    of[w << 16 | h] ??= TargetSpec(
      w,
      h,
      'R16G16B16A16_UNORM',
      storage: storage,
    );

/// Our own first steps of the depth reduction (post/depth_reduce.frag):
/// the view's depth by 4 x 4 texels into a quarter-size target, then those
/// by 4 x 4 into `depthReduce1`, the texels CS_DepthReduction_Pass0
/// writes. What they bind is the same every frame.
abstract final class _OwnReduce {
  static final _forms = EffectForms(effectTable['post/depth_reduce']!);
  static final _first = _forms.program(), _next = _forms.program(const [1]);

  static const _quarter = 'depthReduce4';
  // alloc: once, as the maps below
  static final _firstColors = [PostDraws.cleared(_quarter)];
  // alloc: once
  static final _nextColors = [PostDraws.cleared('depthReduce1')];
  // alloc: once
  static final _firstTextures = <String, TextureRef>{
    'Mcsm_DepthSource': PostDraws.tex(TargetNames.linearDepth),
    'Mcsm_DepthStencil': PostDraws.tex(TargetNames.depth),
  };
  // alloc: once
  static final _nextTextures = <String, TextureRef>{
    'Mcsm_DepthSource': PostDraws.tex(_quarter),
  };
  // alloc: once
  static final _blocks = <String, Uint8List>{};

  static void draw(PostDraws d, Uint8List camera, int w, int h) {
    d.target(_quarter, (w + 3) >> 2, (h + 3) >> 2, 'R16G16B16A16_UNORM');
    d.effect(
      'depthReduce0',
      _first,
      'FX_CreateLinearDepth',
      colors: _firstColors,
      blocks: _blocks..['BufferCamera'] = camera,
      textures: _firstTextures,
    );
    d.effect(
      'depthReduce16',
      _next,
      'FX_CreateLinearDepth',
      colors: _nextColors,
      textures: _nextTextures,
    );
  }
}

/// CS_DepthReduction_PassN and PassFinal as the app's kernels.
final _reduceKernel = programFormId('compute/depth_reduction.comp', const []),
    _reduceLastKernel = programFormId('compute/depth_reduction.comp', const [
      ('LAST', 1),
    ]);
const _camera = ['BufferCamera'];

final _linearDepth = EffectForms(effectTable['post/linear_depth']!).program();
