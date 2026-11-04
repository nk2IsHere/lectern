import '../frame_plan.dart';
import 'frame_context.dart';

/// The targets more than one pass group of S2's frame shares, as
/// Minecraft2.exe allocates them at the oracle's settings (formats/s2/
/// frame.md "The frame's targets"); each group declares its own private
/// ones.
abstract final class S2Targets {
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

  /// Declares the shared targets for [c] at its render size.
  static void declare(
    S2FrameContext c, {
    int backWidth = 1280,
    int backHeight = 800,
  }) {
    final w = c.width, h = c.height;
    c
      ..target(depth, S2TargetSpec(w, h, 'D32S8'))
      ..target(gbuffer, S2TargetSpec(w, h, 'R8G8B8A8_UNORM'))
      ..target(linearDepth, S2TargetSpec(w, h, 'R32_FLOAT'))
      ..target(hbao, S2TargetSpec(w ~/ 2, h ~/ 2, 'R8G8B8A8_UNORM'))
      ..target(
        shadowAtlas,
        const S2TargetSpec(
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
        S2TargetSpec(
          (w + 31) ~/ 32,
          (h + 31) ~/ 32,
          'R32G32B32A32_UINT',
          layers: 16,
          storage: true,
          volume: true,
        ),
      )
      ..target(hdr, S2TargetSpec(w, h, 'R11G11B10_FLOAT'))
      ..target(
        backbuffer,
        S2TargetSpec(backWidth, backHeight, 'R8G8B8A8_UNORM'),
      );
  }
}
