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
  static const program = 'post/view_occlusion.frag';
  static const blur = 'post/view_occlusion_blur.frag';

  /// The floats of the block `ViewOcclusion`.
  static const floats = 12;

  /// The units of length in which a thing takes light from a place, the largest
  /// reach as a share of the view's height and the steps to each side.
  static const _reach = 1.25, _most = 0.3, _steps = 4.0;

  /// The lines of a view from which on the passes have half of its size.
  static const _half = 1500;

  /// The pixels of a view of [height] lines to a side of one of the occlusion.
  static int scaleOf(int height) => height >= _half ? 2 : 1;

  // alloc-cold: a change of the view's size.
  /// The target of a view of [width] by [height] pixels.
  static TargetSpec specOf(int width, int height) {
    final scale = scaleOf(height);
    return TargetSpec(
      (width + scale - 1) ~/ scale,
      (height + scale - 1) ~/ scale,
      'R8G8B8A8_UNORM',
    );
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
    ..[2] = width.toDouble()
    ..[3] = height.toDouble()
    ..[4] = _reach
    ..[5] = scaleOf(height).toDouble()
    ..[6] = _most * height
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
final _source = {'source': PostDraws.tex(ViewOcclusion.raw)};
TargetSpec? _spec;
int _width = 0, _height = 0;

/// Adds the occlusion of the look's surfaces in the place of the exe's HBAO,
/// into its target. Programs of the episode's cook read the hidden share there.
void addViewOcclusion(BuildFrame f) {
  final c = f.context, w = c.width, h = c.height;
  if (_spec == null || _width != w || _height != h) {
    _width = w;
    _height = h;
    _spec = ViewOcclusion.specOf(w, h);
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
  c
    ..target(ViewOcclusion.raw, _spec!)
    ..targets[TargetNames.hbao] = _spec!
    ..screenOf(
      ViewOcclusion.raw,
      'post/screen.vert',
      ViewOcclusion.program,
      colors: _rawColours,
      blocks: _blocks,
      textures: _depth,
    )
    ..screenOf(
      TargetNames.hbao,
      'post/screen.vert',
      ViewOcclusion.blur,
      colors: _colours,
      textures: _source,
    );
}
