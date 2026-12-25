/// The ambient occlusion of a look's surfaces, from the linear depth of the
/// opaque scene (post/view_occlusion.frag). The main pass reads it once per
/// texel of a surface (bodies/view_open.glsl).
library;

import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import 'effect_passes.dart';
import 'frame_targets.dart';
import 'post_draws.dart';

/// The numbers of the two passes, the same for each way of drawing a scene.
abstract final class ViewOcclusion {
  static const raw = 'view_occlusion_raw';

  /// The depth of a view whose passes have half of its size.
  static const half = 'view_occlusion_depth', halving = 'post/half_depth.frag';
  static const program = 'post/view_occlusion.frag';
  static const blur = 'post/view_occlusion_blur.frag';

  /// The floats of the block `ViewOcclusion`.
  static const floats = 12;

  /// The units of length in which a thing takes light from a place, the largest
  /// reach as a share of the view's height and the steps to each side.
  static const _reach = 0.8, _most = 0.3, _steps = 4.0;

  /// The lines of a view from which on the passes have half of its size.
  static const _half = 1500;

  /// The pixels of a view of [height] lines to a side of one of the occlusion.
  static int scaleOf(int height) => height >= _half ? 2 : 1;

  // alloc-cold: a change of the view's size.
  /// The target of a view of [width] by [height] pixels.
  static TargetSpec specOf(int width, int height) =>
      _specOf(width, height, 'R8G8B8A8_UNORM');

  /// The target [half] of such a view.
  static TargetSpec halfOf(int width, int height) =>
      _specOf(width, height, 'R32_FLOAT');

  // alloc-cold: a change of the view's size.
  static TargetSpec _specOf(int width, int height, String format) =>
      TargetSpec(_sideOf(width, height), _sideOf(height, height), format);

  /// The pixels of the passes along a side of [side] pixels.
  static int _sideOf(int side, int height) {
    final scale = scaleOf(height);
    return (side + scale - 1) ~/ scale;
  }

  /// Writes the block [b] for a view with the tangents [tanX] and [tanY] of its
  /// halves. A depth of 1 is [unit] units of length.
  static void write(
    Float32List b, {
    required double tanX,
    required double tanY,
    required int width,
    required int height,
    double unit = 1,
  }) => b
    ..[0] = tanX
    ..[1] = tanY
    ..[2] = _sideOf(width, height).toDouble()
    ..[3] = _sideOf(height, height).toDouble()
    ..[4] = _reach
    ..[5] = scaleOf(height).toDouble()
    ..[6] = _most * _sideOf(height, height)
    ..[7] = _steps
    ..[8] = unit;
}

final _role = FrameRole('ViewOcclusion');
final _block = Float32List(ViewOcclusion.floats);
final _bytes = _block.buffer.asUint8List();
final _blocks = <String, Uint8List>{};
final _rawColours = [PostDraws.cleared(ViewOcclusion.raw)];
final _colours = [PostDraws.cleared(TargetNames.hbao)];
final _depth = {'depth': PostDraws.tex(TargetNames.linearDepth)};
final _half = {'depth': PostDraws.tex(ViewOcclusion.half)};
final _halfColours = [PostDraws.cleared(ViewOcclusion.half)];
final _source = {'source': PostDraws.tex(ViewOcclusion.raw)};
TargetSpec? _spec, _halfSpec;
int _width = 0, _height = 0;

/// Adds the occlusion of the look's surfaces in the place of the exe's HBAO,
/// into its target. Programs of the episode's cook read the hidden share there.
void addViewOcclusion(BuildFrame f) {
  final c = f.context, w = c.width, h = c.height;
  if (_spec == null || _width != w || _height != h) {
    _width = w;
    _height = h;
    _spec = ViewOcclusion.specOf(w, h);
    _halfSpec = ViewOcclusion.halfOf(w, h);
  }
  // alloc: a view of the frame's camera
  final s = Float32List.sublistView(f.camera), members = f.index.members[0]!;
  ViewOcclusion.write(
    _block,
    tanX: s[members['sTanCameraHFOV']!.offset],
    tanY: s[members['sTanCameraVFOV']!.offset],
    width: w,
    height: h,
    unit: s[members['sCameraFar']!.offset],
  );
  // alloc: a tool that draws one plan alone has no slots
  final bytes = c.slots?.roleCopy(_role, _bytes) ?? Uint8List.fromList(_bytes);
  _blocks['ViewOcclusion'] = c.role(_role, bytes);
  final halves = ViewOcclusion.scaleOf(h) > 1;
  if (halves) {
    c
      ..target(ViewOcclusion.half, _halfSpec!)
      ..screenOf(
        ViewOcclusion.half,
        'post/screen.vert',
        ViewOcclusion.halving,
        colors: _halfColours,
        textures: _depth,
      );
  }
  c
    ..target(ViewOcclusion.raw, _spec!)
    ..targets[TargetNames.hbao] = _spec!
    ..screenOf(
      ViewOcclusion.raw,
      'post/screen.vert',
      ViewOcclusion.program,
      colors: _rawColours,
      blocks: _blocks,
      textures: halves ? _half : _depth,
    )
    ..screenOf(
      TargetNames.hbao,
      'post/screen.vert',
      ViewOcclusion.blur,
      colors: _colours,
      textures: _source,
    );
}
