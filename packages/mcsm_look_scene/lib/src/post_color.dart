// S1's FX_PostColor (research/2026-10-14/postfx): GameApp.exe's final post
// pass (effect 22) after the glow composite and before AA, on the
// display-space back buffer, while the scene has After Effects Enabled
// [EXE 0x66e040 features, 0x97dac0 BufferPost, 0x66e3fd]. mcsm_look's
// PostColor holds the traced maths and constants; this is its GPU pass.
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_look/mcsm_look.dart' show PostColor;
// The shader library loader (0.24.3 is pinned).
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;

/// The post pass (`shaders/tt_post_color.frag`), after tone mapping so it
/// runs on the display image the glow pass composited (flutter_scene runs
/// afterTonemap effects after the afterToneMapping render passes; with FXAA
/// or SMAA on it lands after them, S1 runs AA last). Disabled until [set]
/// gets a pass.
class TtPostColor extends PostEffect {
  TtPostColor(gpu.Shader shader)
    : super(
        fragmentShader: shader,
        insertion: PostInsertion.afterTonemap,
        enabled: false,
      );

  /// Whether this frame's input sits in a float display step (the glow's
  /// colour carried above 1, flutter_scene P43): the output then rounds to
  /// 8 bits itself, as the exe's RGBA8 target does. Read by [set].
  bool quantise = false;

  /// This frame's pass for the scene ([postColorFor]); null disables it.
  void set(PostColor? p) {
    enabled = p != null;
    if (p == null) return;
    final u = p.uniforms();
    u[6] = quantise ? 1 : 0; // flags2.z
    if (_last != null && _same(_last!, u)) return;
    _last = u;
    setUniformBlock('PostColorInfo', ByteData.sublistView(u));
  }

  Float32List? _last;

  /// Enables the pass for a warm-up frame (LookBinding.prewarm), with zero
  /// constants if none were set; returns whether it was enabled.
  bool warm() {
    final was = enabled;
    if (_last == null) {
      setUniformBlock(
        'PostColorInfo',
        ByteData(PostColor.uniformVec4s * 16),
      );
    }
    enabled = true;
    return was;
  }

  static bool _same(Float32List a, Float32List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
