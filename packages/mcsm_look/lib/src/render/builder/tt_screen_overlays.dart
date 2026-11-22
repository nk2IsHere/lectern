part of 'tt_frame_builder.dart';

/// The screen overlays over every scene of S1's frame: the quads the
/// session's overlay manager draws this frame (the save indicator after a
/// save), placed by the rules GameApp.exe shares with Minecraft2.exe
/// (formats/s2/overlays.md "Drawing", "S1").
///
/// Each quad draws through S1's screen-text program over the plain
/// unskinned stage, its vertices in the back buffer's pixels through an
/// orthographic FrameInfo: the texture times the quad's colour, in the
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
    final frameInfo = Float32List(28)
      ..[0] = 2 / w
      ..[5] = -2 / h
      ..[12] = -1
      ..[13] = 1
      ..[14] = 0.5
      ..[15] = 1;
    final object = TtFrameBuilder._objectBlock(Matrix4.identity());
    final params = Float32List.fromList([1, 1, 0, 0]).buffer.asUint8List();
    for (final (i, q) in quads.indexed) {
      final stem = q.texture;
      if (stem != null && _textureInfo(stem) == null) {
        warnings.add('screen overlay $stem: not in the slice');
        continue;
      }
      draws.add(
        DrawPlan(
          label: 'overlay $i ${stem ?? 'fill'}',
          vertex: 'S1/UnskinnedVertex.vert',
          pixel: 'S1/TtTextScreen.frag',
          geometry: InlineGeometry(
            _overlayVertices(q, w, h),
            72,
            _TtParticlePlan._registers,
            6,
          ),
          state: q.blend == 0 ? _overlayOpaque : _overlayOver,
          viewport: _viewport,
          vertexResources: StageResources(
            blocks: {
              'S1Object': object,
              'FrameInfo': frameInfo.buffer.asUint8List(),
            },
          ),
          pixelResources: StageResources(
            blocks: {'ViewInfo': _overlayViewInfo, 'MaterialParams': params},
            textures: {
              'diffuse_map': stem == null
                  ? TtFrameBuilder._white
                  : TtFrameBuilder._file(stem),
            },
            samplers: {0: _atlasSampler(stem)},
          ),
        ),
      );
    }
    if (draws.isEmpty) return null;
    return RenderPassPlan(
      'screenOverlays',
      [const Attachment('backbuffer')],
      null,
      draws,
    );
  }

  /// [q]'s two triangles in the meshes' 72-byte layout: its rectangle in
  /// the back buffer's pixels ([w] × [h]), its UV rectangle and colour.
  static Uint8List _overlayVertices(ScreenQuad q, double w, double h) {
    final r = q.rect, uv = q.uv;
    final x0 = r[0] * w, y0 = r[1] * h;
    final x1 = x0 + r[2] * w, y1 = y0 + r[3] * h;
    final corners = [
      (x0, y0, uv[0], uv[1]),
      (x1, y0, uv[2], uv[1]),
      (x1, y1, uv[2], uv[3]),
      (x0, y1, uv[0], uv[3]),
    ];
    final out = Float32List(6 * 18);
    for (final (k, c) in const [0, 1, 2, 0, 2, 3].indexed) {
      final (x, y, u, v) = corners[c];
      out
        ..[k * 18] = x
        ..[k * 18 + 1] = y
        ..[k * 18 + 5] = 1
        ..[k * 18 + 6] = u
        ..[k * 18 + 7] = v
        ..setRange(k * 18 + 10, k * 18 + 14, q.color);
    }
    return out.buffer.asUint8List();
  }

  static final _overlayViewInfo = Float32List(4).buffer.asUint8List();

  static const _overlayOver = DrawState(
    cull: 'none',
    depthTest: false,
    depthWrite: false,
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
    blends: [Blend()],
  );
}
