import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../shader_index.dart';
import 'post_draws.dart';

/// Our own scaling passes for one slice (effects/post/upscale.frag): the 3D
/// view's anti-aliased picture, worked out at a render scale under 100 %,
/// scaled up along its rows, then along its columns into a target of the
/// view's size, which the UI scenes then draw over and FinalResolve
/// presents. Pixel stages drawn with FX_FinalResolve's vertex stage; what
/// they bind is the same every frame.
final class OwnUpscale {
  OwnUpscale._(this.index, Program resolve)
    : _rows = _with(resolve, upscaleRowsShader),
      _columns = _with(resolve, upscaleColumnsShader);
  final ShaderIndex index;
  final Program _rows, _columns;

  static OwnUpscale? _last;

  /// The passes for [index] with FX_FinalResolve's program [resolve]; null
  /// when the slice was cut before them (FrameBuilder.workSize then keeps
  /// the view's size).
  static OwnUpscale? of(ShaderIndex index, Program? resolve) {
    final last = _last;
    if (last != null && identical(last.index, index)) return last;
    if (resolve == null ||
        !index.shaders.containsKey(upscaleRowsShader) ||
        !index.shaders.containsKey(upscaleColumnsShader)) {
      return null;
    }
    // alloc: once per slice
    return _last = OwnUpscale._(index, resolve);
  }

  // alloc: once per slice
  static Program _with(Program p, String pixel) => Program(
    p.key,
    // alloc: once per slice
    [ProgramPass(p.passes[0].vertex, pixel, null, const [])],
    p.samplers,
    effectName: pixel,
  );

  /// The scaled picture's target, of the view's size.
  static const target = 'viewOut';

  /// The UI views' depth over [target]: the 3D view's is of another size.
  static const depth = 'viewDepth';

  /// The picture scaled along its rows only: the view's width, the work
  /// size's height.
  static const _wide = 'viewOutRows';

  // alloc: once per slice, as the maps below
  final _wideColors = [PostDraws.cleared(_wide)];
  // alloc: once per slice
  final _colors = [PostDraws.cleared(target)];
  // alloc: once per slice
  final _rowsTextures = <String, TextureRef>{};
  // alloc: once per slice
  final _columnsTextures = <String, TextureRef>{
    'Mcsm_UpscaleSource': PostDraws.tex(_wide),
  };
  // alloc: once per slice
  final _rowsBlocks = <String, Uint8List>{};
  // alloc: once per slice
  final _columnsBlocks = <String, Uint8List>{};

  /// Scales [source] ([sourceHeight] high) up into [target] at [width] x
  /// [height] and declares [depth] beside it. Every target is read and
  /// written as stored: the filter works on the encoded values, and at no
  /// scale is a texel re-encoded.
  void draw(
    PostDraws d,
    String source,
    int sourceHeight,
    int width,
    int height,
  ) {
    const format = 'R8G8B8A8_UNORM';
    d
      ..target(_wide, width, sourceHeight, format)
      ..target(target, width, height, format)
      ..target(depth, width, height, 'D32S8')
      ..draw(
        'upscaleRows',
        _rows,
        colors: _wideColors,
        blocks: _rowsBlocks..['BufferCamera'] = d.camera(width, sourceHeight),
        textures: _rowsTextures..['Mcsm_UpscaleSource'] = PostDraws.tex(source),
      )
      ..draw(
        'upscaleColumns',
        _columns,
        colors: _colors,
        blocks: _columnsBlocks..['BufferCamera'] = d.camera(width, height),
        textures: _columnsTextures,
      );
  }
}
