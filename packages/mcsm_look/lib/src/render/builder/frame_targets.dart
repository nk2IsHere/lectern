import 'package:prismarine_frame/prismarine_frame.dart';

import 'frame_context.dart';

/// The targets more than one pass group of S2's frame shares, as
/// Minecraft2.exe allocates them at the oracle's settings (formats/s2/
/// frame.md "The frame's targets"); each group declares its own private
/// ones.
abstract final class TargetNames {
  /// The 3D view's depth and stencil (reversed depth; stencil 3 where the
  /// G-buffer drew).
  static const depth = 'depth';

  /// The G-buffer's colour (normals and motion), the main pass's second
  /// output (glow mask) after it.
  static const gbuffer = 'gbuffer';

  /// View-space depth from the G-buffer's depth.
  static const linearDepth = 'linearDepth';

  /// The HBAO result at half size, which the main pass reads.
  static const hbao = 'hbao';

  /// The moment shadow atlas: local lights' and the key light's cascades,
  /// sixteen layers with their mips.
  static const shadowAtlas = 'shadowAtlas';

  /// The key light's cascades side by side as one depth per texel, which only
  /// a look's frames have.
  static const cascadeDepth = 'cascadeDepth';

  /// The light of the key light that glass lets through, side by side per
  /// cascade like [cascadeDepth], with the depth of the glass in w. Only the
  /// frames of a look with such glass have it.
  static const glassShadow = 'glassShadow';

  /// The look's own 3D texture of the air (LookInputs.air).
  static const lookAir = 'look.air';

  /// The copy of the opaque scene with its air that a look's water and
  /// glass read.
  static const lookBehind = 'lookBehind';

  /// The smaller copy with mips that a look's smooth surfaces reflect.
  static const lookMirror = 'lookMirror';

  /// The lengths and the shares of the rays of those reflections.
  static const lookTrace = 'lookTrace';

  /// The rays of the other kind near a border of [lookTrace], with weights.
  static const lookTraceOther = 'lookTraceOther';

  /// The clustered light grid the main pass reads per tile and depth slice.
  static const lightGrid = 'lightGrid';

  /// The main pass's HDR colour.
  static const hdr = 'hdr';

  /// The frame buffer (16 bytes, one R32G32B32A32_FLOAT texel) the depth
  /// reduction's last pass writes: the view's depth range, which the key
  /// light's cascade fit reads as `sBufferDepthRange`.
  static const depthRange = 'depthRange';

  /// The back buffer FinalResolve presents (the window's size).
  static const backbuffer = 'backbuffer';

  /// The format of the colour targets after the grading: half floats for
  /// the [extended] range, else 8 bits.
  static String colour({required bool extended}) =>
      extended ? 'R16G16B16A16_FLOAT' : 'R8G8B8A8_UNORM';

  /// Declares the shared targets for [c] at its render size; the light
  /// grid for a view of [viewWidth] x [viewHeight] (the render size when
  /// not given), the larger of the sizes clustered into it; the back buffer
  /// in half floats for the [extendedRange].
  static void declare(
    FrameContext c, {
    int backWidth = 1280,
    int backHeight = 800,
    int? viewWidth,
    int? viewHeight,
    bool extendedRange = false,
  }) {
    final w = c.width, h = c.height;
    final gw = viewWidth ?? w, gh = viewHeight ?? h;
    c
      ..target(depth, TargetSpec(w, h, 'D32S8'))
      ..target(gbuffer, TargetSpec(w, h, 'R8G8B8A8_UNORM'))
      ..target(linearDepth, TargetSpec(w, h, 'R32_FLOAT'))
      ..target(hbao, TargetSpec(w ~/ 2, h ~/ 2, 'R8G8B8A8_UNORM'))
      ..target(
        shadowAtlas,
        const TargetSpec(
          1024,
          1024,
          'R16G16B16A16_UNORM',
          layers: 16,
          mips: 5,
          storage: true,
        ),
      )
      ..target(
        lightGrid,
        TargetSpec(
          (gw + 31) ~/ 32,
          (gh + 31) ~/ 32,
          'R32G32B32A32_UINT',
          layers: 16,
          storage: true,
          volume: true,
        ),
      )
      ..target(hdr, TargetSpec(w, h, 'R11G11B10_FLOAT'))
      ..target(
        backbuffer,
        TargetSpec(backWidth, backHeight, colour(extended: extendedRange)),
      );
  }
}
