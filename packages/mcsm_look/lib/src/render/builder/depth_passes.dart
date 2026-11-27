import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../shader_index.dart';
import 'effect_passes.dart';
import 'frame_targets.dart';
import 'post_draws.dart';

/// The depth reduction's group size: 16 × 16 texels per group, each pass
/// reducing its input by that much (formats/s2/frame.md "Depth passes").
const _group = 16;

int _groups(int n) => (n + _group - 1) ~/ _group;

/// FX_CreateLinearDepth from the scene depth, then the depth reduction
/// down to the view's depth range for the cascade fit: CS_DepthReduction's
/// three passes, the first as two draws of our own where the slice has
/// them (formats/s2/frame.md "The pass list", "Depth passes").
void addDepthPasses(BuildFrame f) {
  final d = PostDraws(f);
  final c = f.context;
  final w = c.width, h = c.height;
  final linear = d.program('FX_CreateLinearDepth');
  d.draw(
    'linearDepth',
    linear,
    colors: [PostDraws.cleared(TargetNames.linearDepth)],
    blocks: {'BufferCamera': f.camera},
    textures: {'Sampler_sDepthBufferMap': PostDraws.tex(TargetNames.depth)},
  );
  final w1 = _groups(w), h1 = _groups(h);
  final w2 = _groups(w1), h2 = _groups(h1);
  final own = linear == null ? null : _OwnReduce.of(f.index, linear);
  final r1 = c.target(
    'depthReduce1',
    own == null ? _storage(w1, h1) : _drawn(w1, h1),
  );
  final r2 = c.target('depthReduce2', _storage(w2, h2));
  c.buffer(TargetNames.depthRange, 16);
  // Each pass binds BufferCamera filled for the size it reads.
  if (own != null) {
    own.draw(d, f.camera, w, h);
  } else {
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
  }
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

/// Our own first steps of the depth reduction for one slice
/// (effects/post/depth_reduce.frag): the view's depth by 4 x 4 texels into
/// a quarter-size target, then those by 4 x 4 into `depthReduce1`, the
/// texels CS_DepthReduction_Pass0 writes. Each a pixel stage drawn with
/// FX_CreateLinearDepth's vertex stage; what they bind is the same every
/// frame.
final class _OwnReduce {
  _OwnReduce._(this.index, Program linear)
    : _first = _with(linear, depthReduce4Shader),
      _next = _with(linear, depthReduce16Shader);
  final ShaderIndex index;
  final Program _first, _next;

  static _OwnReduce? _last;

  /// The steps for [index], or null when its slice was cut before them.
  static _OwnReduce? of(ShaderIndex index, Program linear) {
    final last = _last;
    if (last != null && identical(last.index, index)) return last;
    if (!index.shaders.containsKey(depthReduce4Shader) ||
        !index.shaders.containsKey(depthReduce16Shader)) {
      return null;
    }
    // alloc: once per slice
    return _last = _OwnReduce._(index, linear);
  }

  // alloc: once per slice
  static Program _with(Program p, String pixel) => Program(
    p.key,
    // alloc: once per slice
    [ProgramPass(p.passes[0].vertex, pixel, null, const [])],
    p.samplers,
    effectName: pixel,
  );

  static const _quarter = 'depthReduce4';
  // alloc: once per slice, as the maps below
  final _firstColors = [PostDraws.cleared(_quarter)];
  // alloc: once per slice
  final _nextColors = [PostDraws.cleared('depthReduce1')];
  // alloc: once per slice
  final _firstTextures = <String, TextureRef>{
    'Mcsm_DepthSource': PostDraws.tex(TargetNames.linearDepth),
    'Mcsm_DepthStencil': PostDraws.tex(TargetNames.depth),
  };
  // alloc: once per slice
  final _nextTextures = <String, TextureRef>{
    'Mcsm_DepthSource': PostDraws.tex(_quarter),
  };
  // alloc: once per slice
  final _blocks = <String, Uint8List>{};

  void draw(PostDraws d, Uint8List camera, int w, int h) {
    d.target(_quarter, (w + 3) >> 2, (h + 3) >> 2, 'R16G16B16A16_UNORM');
    d.draw(
      'depthReduce0',
      _first,
      colors: _firstColors,
      blocks: _blocks..['BufferCamera'] = camera,
      textures: _firstTextures,
    );
    d.draw(
      'depthReduce16',
      _next,
      colors: _nextColors,
      textures: _nextTextures,
    );
  }
}
