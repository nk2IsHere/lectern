part of 'look_passes.dart';

/// S1's Text2 agents in the 3D scene on the renderer
/// (formats/telltale/visual/text.md): WorldXYZ texts (orientation 2) in the
/// world and Screen texts (0) on a plane parallel to the image plane at
/// their anchor's depth; per font page (and inline image) their shadows,
/// then their glyphs, over an optional background box, all through our
/// sprite program, at their `Text Render Layer` + 0.45 / 0.5 / 0.6 among
/// the blended meshes.
extension _TtTextPlan on LookPasses {
  /// The texts' draws with their sort keys.
  List<(double, DrawPlan)> _textDraws(
    FrameSource source,
    MirroredCamera camera,
    Uint8List frameInfo,
    double exposure,
  ) {
    final out = <(double, DrawPlan)>[];
    for (final a in source.agents) {
      final raw = a.text;
      if (raw == null || !a.visible) continue;
      // The params and layouts while the agent's keys hold; null where the
      // source can't tell (read every frame then).
      final v = a.keysVersion;
      var memo = _textMemos[a.name];
      if (v == null ||
          memo == null ||
          memo.version != v ||
          !identical(memo.keysSet, a.keysSet)) {
        memo = v == null
            ? null
            : _textMemos[a.name] = _TextMemo(
                v,
                a.keysSet,
                Text2Params.read(a.keys),
              );
      }
      final p = memo?.params ?? Text2Params.read(a.keys);
      final fontFile = p.fontFile;
      // Lua strings are bytes: the dialog text is UTF-8.
      final text = utf8.decode(latin1.encode(raw), allowMalformed: true);
      final color = p.style.color;
      final alphaMul = _num(a.keys('Text Alpha Multiply'), 1);
      // The box draws on empty text when it has a minimum size, whatever the
      // text alpha (text.md "Draw state").
      final boxOnly =
          p.background &&
          text.isEmpty &&
          (p.minWidth >= 1e-6 || p.minHeight >= 1e-6);
      if (fontFile == null ||
          !(boxOnly ||
              (text.isNotEmpty &&
                  (p.background || color.w * alphaMul >= 1e-6)))) {
        continue;
      }
      final screen = p.orientation == 0;
      if (p.orientation != 2 && !screen) continue;
      final font = _fontOf(fontFile);
      if (font == null) continue;
      final model = _textModel(a, p, camera, screen);
      if (model == null) continue;
      final line = a.textLine;
      final playback = textPlayback(
        _num(a.keys('Text Percent To Display'), 1),
        line,
      );
      (double, double)? imageSize(String name) {
        final info = _textureInfo(_stemOf(name));
        return switch (info) {
          {'width': final num w, 'height': final num h} => (
            w.toDouble(),
            h.toDouble(),
          ),
          _ => null,
        };
      }

      TextLayout layoutAt(int page) => memo == null
          ? p.layout(text, font, page: page, imageSize: imageSize)
          : memo.layout(
              text,
              page,
              () => p.layout(text, font, page: page, imageSize: imageSize),
            );
      var layout = layoutAt(0);
      final page = textPage(layout.pageQuads, playback, linked: line != null);
      if (page != layout.page) layout = layoutAt(page);
      final limit = textQuadLimit(
        layout,
        playback,
        _num(a.keys('Text Playback Speed'), 5),
      );
      final layer = _num(a.keys('Text Render Layer'), 0);
      // Back faces culled unless Double Sided (module_text2 default true).
      final cull = screen || a.keys('Text Double Sided') != false
          ? 'none'
          : 'back';
      // Each through our sprite program (sprite_draws.dart): S1's FrameInfo
      // begins with the camera transform, our camera rows; the vertices
      // are in the world already (an identity object), in the meshes'
      // 72-byte layout; the colour scaled by the exposure, premultiplied.
      DrawPlan draw(
        String label,
        Float32List vertices,
        int count,
        List<double> color,
        TextureRef texture, {
        bool shadow = false,
        bool depthTest = true,
        String cull = 'none',
      }) => spriteDraw(
        label: label,
        geometry: InlineGeometry(
          vertices.buffer.asUint8List(),
          72,
          meshVertexSprites,
          count,
        ),
        camera: frameInfo,
        object: spriteIdentityObject,
        sprite: frameSpriteBlock(
          color,
          shadow: shadow,
          premultiplied: true,
          scale: exposure,
        ),
        texture: texture,
        sampler: _textSampler,
        state: DrawState(
          cull: cull,
          frontCounterClockwise: true,
          depthTest: depthTest,
          depthWrite: false,
          blends: const [
            Blend(
              enabled: true,
              color: ['one', 'invSrcAlpha', 'add'],
              alpha: ['one', 'invSrcAlpha', 'add'],
            ),
          ],
        ),
        viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
      );
      // The vertices made last frame while the layout, the quads shown and
      // the model are the same.
      final made = memo?.verticesFor(layout, limit, model);
      // Last frame's draws while their vertices and every other input hold.
      if (memo != null &&
          memo.drawsHold(frameInfo, exposure, alphaMul, width, height)) {
        out.addAll(memo.draws);
        continue;
      }
      final drawn = memo?.startDraws(
        frameInfo,
        exposure,
        alphaMul,
        width,
        height,
      );
      Float32List cached(Object? key, Float32List Function() make) =>
          made == null ? make() : made[key] ??= make();
      if (p.background) {
        final box = textBackgroundBox(
          layout,
          minWidth: p.minWidth,
          minHeight: p.minHeight,
          extrudeX: p.extrudeX,
          extrudeY: p.extrudeY,
          hAlign: p.hAlign,
          vAlign: p.vAlign,
        );
        final n = box.indices.length;
        final v = cached(null, () {
          final v = Float32List(n * 18);
          for (var k = 0; k < n; k++) {
            final i = box.indices[k];
            _vertex(v, k, model, box.vertices[i * 2], box.vertices[i * 2 + 1]);
            v.fillRange(k * 18 + 10, k * 18 + 14, 1);
          }
          return v;
        });
        final bg = p.backgroundColor;
        _addText(out, drawn, (
          layer + 0.45,
          draw(
            '${a.name} box',
            v,
            n,
            [bg.x, bg.y, bg.z, bg.w],
            LookPasses._white,
            depthTest: false,
          ),
        ));
      }
      final groups = <(int, bool, String?), List<TextQuad>>{};
      for (final q in layout.quads) {
        if (q.index >= limit) continue;
        (groups[(q.page, q.shadow, q.image?.toLowerCase())] ??= []).add(q);
      }
      for (final MapEntry(key: (pg, shadow, image), value: quads)
          in groups.entries) {
        // A font page's slice texture (`<font>_page<n>`) or an inline image.
        final texture = FileTexture(
          image == null ? '${_stemOf(fontFile)}_page$pg' : _stemOf(image),
        );
        _addText(out, drawn, (
          layer + (shadow ? 0.5 : 0.6),
          draw(
            '${a.name} ${shadow ? 'shadows' : 'glyphs'} ${image ?? 'p$pg'}',
            cached((pg, shadow, image), () => _quadVertices(quads, model)),
            quads.length * 6,
            [1, 1, 1, alphaMul],
            texture,
            shadow: shadow,
            depthTest: !screen,
            cull: cull,
          ),
        ));
      }
    }
    return out;
  }

  static void _addText(
    List<(double, DrawPlan)> out,
    List<(double, DrawPlan)>? kept,
    (double, DrawPlan) d,
  ) {
    out.add(d);
    kept?.add(d);
  }

  /// The text's model matrix (layout pixels → the Telltale world): WorldXYZ
  /// its agent's world through Text Offset, scaled by Non-Proportional ·
  /// Text Scale / Pixels Per World Unit; Screen a plane parallel to the
  /// image plane at the anchor's view depth d, 2·d·tan(fov/2) / the
  /// reference height world units a pixel (text.md "Screen text"); null
  /// behind the camera.
  Matrix4? _textModel(
    SceneAgent a,
    Text2Params p,
    MirroredCamera camera,
    bool screen,
  ) {
    final off = p.anchorOffset(a.keys);
    final world = Matrix4.fromFloat32List(Float32List.fromList(a.world));
    final np = p.nonProportional;
    if (!screen) {
      final ppwu = p.pixelsPerWorldUnit == 0 ? 100 : p.pixelsPerWorldUnit;
      final s = p.textScale / ppwu;
      return world
        ..translateByVector3(off)
        ..scaleByVector3(Vector3(np.x * s, np.y * s, np.z * s));
    }
    Vector3 mirror(Vector3 x) => Vector3(x.x, x.y, -x.z);
    final anchor = world.transformed3(off);
    final fwd = camera.forward.normalized();
    final right = camera.up.cross(fwd)..normalize();
    final up = fwd.cross(right)..normalize();
    final d = (mirror(anchor) - camera.position).dot(fwd);
    if (d <= 1e-6) return null;
    final refH = switch (a.keys('Text Reference Screen Size')) {
      final Vector2 v => v.y,
      {'y': final num y} => y.toDouble(),
      final List<Object?> l when l.length > 1 && l[1] is num =>
        (l[1]! as num).toDouble(),
      _ => 600.0,
    };
    final k =
        2 *
        d *
        libm.tan(camera.fovDegrees * math.pi / 240 / 2) /
        (refH == 0 ? 600 : refH) *
        p.textScale;
    final r = mirror(right)..scale(k * np.x);
    final u = mirror(up)..scale(k * np.y);
    final f = mirror(fwd)..scale(k * np.z);
    return Matrix4.columns(
      Vector4(r.x, r.y, r.z, 0),
      Vector4(u.x, u.y, u.z, 0),
      Vector4(f.x, f.y, f.z, 0),
      Vector4(anchor.x, anchor.y, anchor.z, 1),
    );
  }

  TextFont? _fontOf(String file) => _textFonts.putIfAbsent('$slice|$file', () {
    final f = sliceGameFile(slice, 'fonts/${_stemOf(file)}.json');
    if (f == null) return null;
    return TextFont.fromJson(
      jsonDecode(f.readAsString()) as Map<String, Object?>,
    );
  });

  /// [quads] as triangles (corner order 0, 2, 1, 2, 0, 3) in the meshes'
  /// 72-byte layout, their colours saturated.
  static Float32List _quadVertices(List<TextQuad> quads, Matrix4 model) {
    const order = [0, 2, 1, 2, 0, 3];
    final out = Float32List(quads.length * 6 * 18);
    var k = 0;
    for (final q in quads) {
      final us = [q.u0, q.u0, q.u1, q.u1];
      final vs = [q.v0, q.v1, q.v1, q.v0];
      for (final i in order) {
        _vertex(out, k, model, q.corners[i * 2], q.corners[i * 2 + 1]);
        out
          ..[k * 18 + 6] = us[i]
          ..[k * 18 + 7] = vs[i]
          ..[k * 18 + 10] = q.color.x.clamp(0.0, 1.0)
          ..[k * 18 + 11] = q.color.y.clamp(0.0, 1.0)
          ..[k * 18 + 12] = q.color.z.clamp(0.0, 1.0)
          ..[k * 18 + 13] = q.color.w.clamp(0.0, 1.0);
        k++;
      }
    }
    return out;
  }

  /// Vertex [k]'s position (the layout point through [model], mirrored
  /// into flutter_scene's frame) and normal (0, 0, 1).
  static void _vertex(Float32List v, int k, Matrix4 model, double x, double y) {
    final p = model.transformed3(Vector3(x, y, 0));
    v
      ..[k * 18] = p.x
      ..[k * 18 + 1] = p.y
      ..[k * 18 + 2] = -p.z
      ..[k * 18 + 5] = 1;
  }

  // Sampler word 0x11: wrap, point-sampled (the noFilter font).
  static const _textSampler = SamplerState(
    minLinear: false,
    magLinear: false,
    mipLinear: false,
  );

  static double _num(Object? v, double d) => v is num ? v.toDouble() : d;

  static String _stemOf(String file) {
    final name = file.split(RegExp(r'[/\\]')).last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? name : name.substring(0, dot);
  }
}

/// One text agent's [params] while its keys hold ([version] of [keysSet]),
/// its layouts by text and page, and the vertices last made (by glyph group,
/// the box under null) with the layout, quads shown and model they were
/// made for.
final class _TextMemo {
  _TextMemo(this.version, this.keysSet, this.params);
  final int version;
  final Object? keysSet;
  final Text2Params params;
  final _layouts = <(String, int), TextLayout>{};
  TextLayout? _layout;
  int _limit = -1;
  final _model = Float32List(16);
  final _vertices = <Object?, Float32List>{};

  /// Whether [verticesFor] kept last frame's vertices.
  bool _verticesHeld = false;

  /// The draws made with the vertices of [_vertices], with the frame's
  /// camera block, exposure, alpha and view size that they were made for.
  final draws = <(double, DrawPlan)>[];
  Uint8List? _frameInfo;
  double _exposure = 0, _alpha = 0;
  int _width = 0, _height = 0;
  bool _drawsMade = false;

  /// Whether [draws] hold this frame: the vertices are last frame's and the
  /// other inputs of the draws are the same.
  bool drawsHold(
    Uint8List frameInfo,
    double exposure,
    double alpha,
    int width,
    int height,
  ) =>
      _drawsMade &&
      _verticesHeld &&
      identical(frameInfo, _frameInfo) &&
      exposure == _exposure &&
      alpha == _alpha &&
      width == _width &&
      height == _height;

  /// Clears [draws] for the draws made this frame with these inputs.
  List<(double, DrawPlan)> startDraws(
    Uint8List frameInfo,
    double exposure,
    double alpha,
    int width,
    int height,
  ) {
    _drawsMade = true;
    _frameInfo = frameInfo;
    _exposure = exposure;
    _alpha = alpha;
    _width = width;
    _height = height;
    return draws..clear();
  }

  TextLayout layout(String text, int page, TextLayout Function() make) {
    // A subtitle's lines come and go: a few texts' layouts are enough.
    if (_layouts.length > 8) _layouts.clear();
    return _layouts[(text, page)] ??= make();
  }

  /// The vertices made for [layout] up to [limit] through [model]; empty
  /// (to be filled) when any of them changed.
  Map<Object?, Float32List> verticesFor(
    TextLayout layout,
    int limit,
    Matrix4 model,
  ) {
    final m = model.storage;
    final same =
        identical(layout, _layout) &&
        limit == _limit &&
        LookPasses._sameBits(m, _model);
    _verticesHeld = same;
    if (!same) {
      _vertices.clear();
      _layout = layout;
      _limit = limit;
      _model.setAll(0, m);
    }
    return _vertices;
  }
}
