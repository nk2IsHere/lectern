import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import 'effect_passes.dart';
import 'frame_context.dart';
import 'frame_targets.dart';
import 'post_draws.dart';
import 'screen_quads.dart';

/// The upscale programs of our own programs (the one-builder plan, B3:
/// `shaders/frame/Frame/upscale_rows.frag` and `upscale_columns.frag` of
/// mcsm_look_scene over the screen quad's vertex stage): a render scale's
/// scaling in both seasons.
abstract final class UpscaleProgram {
  static const rows = 'Frame/upscale_rows.frag';
  static const columns = 'Frame/upscale_columns.frag';
}

/// The two draws that scale [source] (a picture of [sourceHeight] rows)
/// up to [width] × [height]: along the rows into [rows] (the view's width,
/// the source's height), then along the columns from [rows] into the
/// target the caller gives the second draw. Every texel is read and
/// written as stored: the filter works on the encoded values, and at no
/// scale is a texel re-encoded.
(DrawPlan, DrawPlan) upscaleDraws(
  TextureRef source,
  TextureRef rows,
  int sourceHeight,
  int width,
  int height,
  // alloc: a pair of draws while the sizes hold (the callers keep them)
) => (
  _draw('upscale rows', UpscaleProgram.rows, source, width, sourceHeight),
  _draw('upscale columns', UpscaleProgram.columns, rows, width, height),
);

DrawPlan _draw(
  String label,
  String pixel,
  TextureRef source,
  int width,
  int height,
) {
  final w = width.toDouble(), h = height.toDouble();
  // alloc: a scaling draw's blocks while the sizes hold
  final quad = Float32List.fromList([
    0, 0, w, h, //
    0, 0, 1, 1,
    1, 1, 1, 1,
    w, h, 0, 0,
  ]).buffer.asUint8List();
  // alloc: as above
  final upscale = Float32List.fromList([w, h, 0, 0]).buffer.asUint8List();
  // alloc: the draw itself, as above
  return DrawPlan(
    label: label,
    vertex: ScreenQuadProgram.vertex,
    pixel: pixel,
    geometry: const ScreenGeometry(4),
    state: screenState,
    // alloc: as above
    viewport: [0, 0, w, h, 0, 1],
    // alloc: as above
    vertexResources: StageResources(blocks: {'FrameQuad': quad}),
    // alloc: as above
    pixelResources: StageResources(
      // alloc: as above
      blocks: {'FrameUpscale': upscale},
      // alloc: as above
      textures: {'source': source},
    ),
  );
}

/// S2's scaling passes: the 3D view's anti-aliased picture, worked out at
/// a render scale under 100 %, scaled up into a target of the view's size,
/// which the UI scenes then draw over and FinalResolve presents.
abstract final class OwnUpscale {
  /// The scaled picture's target, of the view's size.
  static const target = 'viewOut';

  /// The UI views' depth over [target]: the 3D view's is of another size.
  static const depth = 'viewDepth';

  /// The picture scaled along its rows only: the view's width, the work
  /// size's height.
  static const _wide = 'viewOutRows';

  /// Scales [source] ([sourceHeight] high) up into [target] at [width] x
  /// [height] and declares [depth] beside it; the draws kept while the
  /// source and sizes hold (perf: two draws and their blocks a frame). The
  /// targets hold half floats for the [extended] range.
  static void draw(
    BuildFrame f,
    PostDraws d,
    String source,
    int sourceHeight,
    int width,
    int height, {
    required bool extended,
  }) {
    final format = TargetNames.colour(extended: extended);
    d
      ..target(_wide, width, sourceHeight, format)
      ..target(target, width, height, format)
      ..target(depth, width, height, 'D32S8');
    var rows = _rows, columns = _columns;
    if (rows == null ||
        columns == null ||
        _source != source ||
        _sourceHeight != sourceHeight ||
        _width != width ||
        _height != height) {
      (rows, columns) = upscaleDraws(
        PostDraws.tex(source),
        PostDraws.tex(_wide),
        sourceHeight,
        width,
        height,
      );
      _rows = rows;
      _columns = columns;
      _source = source;
      _sourceHeight = sourceHeight;
      _width = width;
      _height = height;
    }
    f.context.renderPass('upscaleRows', _wideColors).draws.add(rows);
    f.context.renderPass('upscaleColumns', _colors).draws.add(columns);
  }

  static DrawPlan? _rows, _columns;
  static String? _source;
  static int _sourceHeight = -1, _width = -1, _height = -1;
  // alloc: once
  static final _wideColors = [PostDraws.cleared(_wide)];
  // alloc: once
  static final _colors = [PostDraws.cleared(target)];
}
