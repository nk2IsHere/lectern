part of 'tt_frame_builder.dart';

/// The screen overlays over every scene of S1's frame: the quads the
/// session's overlay manager draws this frame (the save indicator after a
/// save), placed by the rules GameApp.exe shares with Minecraft2.exe
/// (formats/s2/overlays.md "Drawing", "S1").
///
/// Each quad draws through our own screen quad (screen_quads.dart), in the
/// back buffer's pixels: the texture times the quad's colour, in the
/// frame's display space as S1's other layers, premultiplied; a sprite
/// (blend 1) laid over the frame, a background (blend 0) opaque.
extension _TtScreenOverlays on TtFrameBuilder {
  /// The overlays' pass into the back buffer, null while none shows.
  PassPlan? _screenOverlayPass(FrameSource source) {
    if (source is! UiViews) return null;
    final quads = (source as UiViews).screenQuads;
    if (quads.isEmpty) return null;
    // alloc: only while an overlay shows (a save's indicator, 1.5 s).
    final draws = <DrawPlan>[];
    final w = width.toDouble(), h = height.toDouble();
    for (final (i, q) in quads.indexed) {
      final stem = q.texture;
      if (stem != null && _textureInfo(stem) == null) {
        warnings.add('screen overlay $stem: not in the slice');
        continue;
      }
      final r = q.rect;
      draws.add(
        screenQuadDraw(
          label: 'overlay $i ${stem ?? 'fill'}',
          rect: [r[0] * w, r[1] * h, r[2] * w, r[3] * h],
          targetWidth: w,
          targetHeight: h,
          // GameApp.exe's layers are premultiplied.
          premultiplied: true,
          state: q.blend == 0 ? _overlayOpaque : _overlayOver,
          texture: stem == null ? null : TtFrameBuilder._file(stem),
          sampler: _atlasSampler(stem),
          uv: q.uv,
          color: q.color,
        ),
      );
    }
    if (draws.isEmpty) return null;
    return _pass(
      'screenOverlays',
      [const Attachment('backbuffer')],
      null,
      draws,
    );
  }

  /// The cursor's pass into the back buffer after the overlays, as
  /// GameApp.exe draws it (an engine overlay over the frame); null while
  /// the source shows none.
  PassPlan? _cursorPass(FrameSource source) {
    if (source is! UiViews) return null;
    final cursor = (source as UiViews).cursor;
    if (cursor == null) return null;
    if (_textureInfo(cursor.texture) == null) {
      // alloc: a cursor texture the slice lacks
      warnings.add('cursor ${cursor.texture}: not in the slice');
      return null;
    }
    return _pass(
      'cursor',
      [const Attachment('backbuffer')],
      null,
      [
        screenQuadDraw(
          label: 'cursor',
          rect: cursorRect(cursor, width, height),
          targetWidth: width.toDouble(),
          targetHeight: height.toDouble(),
          premultiplied: true,
          state: _overlayOver,
          texture: TtFrameBuilder._file(cursor.texture),
          sampler: _atlasSampler(cursor.texture),
          color: cursor.color,
        ),
      ],
    );
  }

  static const _overlayOver = DrawState(
    cull: 'none',
    depthTest: false,
    depthWrite: false,
    topology: 'triangleStrip',
    blends: [
      Blend(
        enabled: true,
        color: ['one', 'invSrcAlpha', 'add'],
        alpha: ['one', 'invSrcAlpha', 'add'],
      ),
    ],
  );

  static const _overlayOpaque = DrawState(
    cull: 'none',
    depthTest: false,
    depthWrite: false,
    topology: 'triangleStrip',
    blends: [Blend()],
  );
}
