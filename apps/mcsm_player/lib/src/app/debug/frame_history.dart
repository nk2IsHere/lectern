// The frame history: the last few seconds of shown frames, each the 3D image with the UI
// scenes drawn over it, downscaled on the GPU into a ring the review (F7)
// scrubs. Nothing is read back while playing.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart' show Scene, baseShaderLibrary;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/render_pass_compat.dart'
    show bindVertexBufferCompat;
// ignore: implementation_imports
import 'package:flutter_scene/src/scene_encoder.dart' show resolvePipeline;

import 'issue.dart';

class FrameHistory {
  /// [seconds] of frames at up to 120 a second (the player draws a new
  /// frame per display refresh, 120 Hz on ProMotion screens); textures are
  /// made as the ring fills.
  FrameHistory({double seconds = 3, this.width = 640, this.height = 360})
    : capacity = (seconds * 120).ceil();

  /// How many frames the ring holds (0: off).
  final int capacity;

  /// The ring's frame size (16:9, as S1's viewport).
  final int width, height;

  bool get enabled => capacity > 0;

  late final RingIndex _ring = RingIndex(capacity > 0 ? capacity : 1);
  late final List<gpu.Texture?> _textures = List.filled(capacity, null);
  late final List<HistoryMeta?> _meta = List.filled(capacity, null);

  /// While true (the review is open) no frame is added.
  bool frozen = false;

  /// The slot the current paint writes into (its UI layers blend over it),
  /// or null between paints and for a frame that isn't kept.
  int? _open;

  /// How many frames the ring holds now.
  int get length => enabled ? _ring.length : 0;

  /// The frame [back] frames before the newest (0 = newest).
  HistoryMeta metaAt(int back) => _meta[_ring.slotAt(back)]!;

  /// The frame [back] frames before the newest as an image (a new handle:
  /// the caller disposes it).
  ui.Image imageAt(int back) => _textures[_ring.slotAt(back)]!.asImage();

  /// Called once a kept frame is whole (its UI layers blended): when the
  /// next paint starts. [seq] counts the kept frames, so two consecutive
  /// [seq]s were shown one after the other (the glitch catcher's input).
  void Function(int seq, gpu.Texture frame, HistoryMeta meta)? onFrameDone;
  int _seq = 0;

  /// After the 3D scene rendered: a new frame from its image, described by
  /// [meta]; null when the frame repeats the last one (paced, held, paused).
  /// [source]: the frame's image when another renderer drew it (S2's back
  /// buffer, UI included), else the scene's own; a flutter_gpu texture,
  /// which the shim's type is on native builds (its stub only the analyzer
  /// sees).
  void painted(Scene scene, HistoryMeta? meta, {Object? source}) {
    if (_open case final open? when onFrameDone != null) {
      onFrameDone!(_seq++, _textures[open]!, _meta[open]!);
    }
    // While the review is open the shown frames aren't kept: the next kept
    // one doesn't follow the last.
    if (frozen) _seq++;
    _open = null;
    if (!enabled || frozen || meta == null) return;
    final src =
        source as gpu.Texture? ?? scene.surface.lastSwapchainColorTexture(0);
    if (src == null) return;
    final slot = _ring.push();
    final dst = _textures[slot] ??= gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      width,
      height,
      format: src.format,
      enableShaderReadUsage: true,
      enableRenderTargetUsage: true,
    );
    _meta[slot] = meta;
    _blit(src, dst, blend: false);
    _open = slot;
  }

  /// After a UI scene rendered over the frame: its image blended over the
  /// frame [painted] opened.
  void paintedLayer(Scene scene) {
    final slot = _open;
    if (slot == null) return;
    final src = scene.surface.lastSwapchainColorTexture(0);
    if (src == null) return;
    _blit(src, _textures[slot]!, blend: true);
  }

  /// Frees the ring's textures (the player keeps one history for its life).
  void clear() {
    _ring.clear();
    _textures.fillRange(0, capacity, null);
    _meta.fillRange(0, capacity, null);
    _open = null;
  }

  static final gpu.Shader _vertex = baseShaderLibrary['FullscreenVertex']!;
  static final gpu.Shader _fragment = baseShaderLibrary['CopyFragment']!;
  static final gpu.UniformSlot _source = _fragment.getUniformSlot(
    'source_texture',
  );
  static final gpu.BufferView _quad = gpu.BufferView(
    gpu.gpuContext.createDeviceBufferWithCopy(
      ByteData.sublistView(
        Float32List.fromList(const [
          -1.0, -1.0, 1.0, -1.0, -1.0, 1.0, //
          -1.0, 1.0, 1.0, -1.0, 1.0, 1.0, //
        ]),
      ),
    ),
    offsetInBytes: 0,
    lengthInBytes: 6 * 2 * 4,
  );
  static final gpu.SamplerOptions _linear = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );

  /// [src] scaled into [dst]: replacing it, or (UI layers, premultiplied)
  /// blended over it.
  static void _blit(gpu.Texture src, gpu.Texture dst, {required bool blend}) {
    final cb = gpu.gpuContext.createCommandBuffer();
    final pass = cb.createRenderPass(
      gpu.RenderTarget.singleColor(
        gpu.ColorAttachment(
          texture: dst,
          loadAction: blend ? gpu.LoadAction.load : gpu.LoadAction.clear,
        ),
      ),
    );
    pass.bindPipeline(resolvePipeline(_vertex, _fragment));
    pass.setColorBlendEnable(blend);
    if (blend) pass.setColorBlendEquation(gpu.ColorBlendEquation());
    bindVertexBufferCompat(pass, _quad, 6);
    pass.bindTexture(_source, src, sampler: _linear);
    // Not drawCompat: the ring's blits stay out of flutter_scene's frame
    // counters (the profile's draws).
    pass.draw(6);
    cb.submit();
  }
}
