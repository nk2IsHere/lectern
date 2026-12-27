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
      _textAgentDraws(out, a, raw, camera, frameInfo, exposure);
    }
    return out;
  }

  /// Adds the draws of the text agent [a] with its text [raw] to [out].
  void _textAgentDraws(
    List<(double, DrawPlan)> out,
    SceneAgent a,
    String raw,
    MirroredCamera camera,
    Uint8List frameInfo,
    double exposure,
  ) {
    // The params and layouts while the agent's keys hold; null where the
    // source can't tell (read every frame then).
    final v = a.keysVersion;
    var memo = _textMemos[a.name];
    if (v == null ||
        memo == null ||
        memo.version != v ||
        !identical(memo.keysSet, a.keysSet)) {
      memo?.giveParts();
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
      return;
    }
    final screen = p.orientation == 0;
    if (p.orientation != 2 && !screen) return;
    final font = _fontOf(fontFile);
    if (font == null) return;
    final model = _textModel(a, p, camera, screen);
    if (model == null) return;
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
    // A kept text's vertices go by the role of their part. In the light of a
    // look the haze ends at a text in the place, such as a title over the sky.
    final ends = _sunlit != null && !screen;
    DrawPlan draw(
      String label,
      Uint8List vertices,
      int count,
      List<double> color,
      TextureRef texture, {
      bool shadow = false,
      bool depthTest = true,
      String cull = 'none',
    }) => spriteDraw(
      label: label,
      geometry: InlineGeometry(vertices, 72, meshVertexSprites, count),
      camera: frameInfo,
      object: spriteIdentityObject,
      sprite: frameSpriteBlock(
        color,
        shadow: shadow,
        premultiplied: true,
        deep: depthTest && ends,
        scale: exposure,
      ),
      texture: texture,
      sampler: _textSampler,
      state: DrawState(
        cull: cull,
        frontCounterClockwise: true,
        depthTest: depthTest,
        depthWrite: depthTest && ends,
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
    // Last frame's draws while every input but the model holds. Their
    // vertices are made again when the model moved.
    if (memo != null &&
        memo.drawsHold(frameInfo, exposure, alphaMul, width, height, ends)) {
      memo.giveVertices(this, model);
      out.addAll(memo.draws);
      return;
    }
    final drawn = memo?.startDraws(
      frameInfo,
      exposure,
      alphaMul,
      width,
      height,
      ends,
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
      final v = cached(null, () => _boxVertices(box, model));
      final bg = p.backgroundColor;
      _addText(out, drawn, (
        layer + 0.45,
        draw(
          '${a.name} box',
          _textBytes(memo, null, v, box: box),
          n,
          [bg.x, bg.y, bg.z, bg.w],
          LookPasses._white,
          depthTest: false,
        ),
      ));
    }
    final groups = <(int, bool, String?), List<TextQuad>>{};
    for (final q in layout.quads) {
      if (q.index >= limit) return;
      (groups[(q.page, q.shadow, q.image?.toLowerCase())] ??= []).add(q);
    }
    for (final MapEntry(key: (pg, shadow, image), value: quads)
        in groups.entries) {
      // A font page's slice texture (`<font>_page<n>`) or an inline image.
      final texture = FileTexture(
        image == null ? '${_stemOf(fontFile)}_page$pg' : _stemOf(image),
      );
      final key = (pg, shadow, image);
      _addText(out, drawn, (
        layer + (shadow ? 0.5 : 0.6),
        draw(
          '${a.name} ${shadow ? 'shadows' : 'glyphs'} ${image ?? 'p$pg'}',
          _textBytes(
            memo,
            key,
            cached(key, () => _quadVertices(quads, model)),
            quads: quads,
          ),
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

  /// The bytes that a draw takes for [v]. A kept text's draw takes the role
  /// of its part in [memo] with [v] as its bytes this frame.
  Uint8List _textBytes(
    _TextMemo? memo,
    Object? key,
    Float32List v, {
    ({List<double> vertices, List<int> indices})? box,
    List<TextQuad>? quads,
  }) => memo == null
      ? v.buffer.asUint8List()
      : memo.part(key, box: box, quads: quads).give(this, v);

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

  /// The background [box]'s triangles through [model] in the meshes'
  /// 72-byte layout, white.
  static Float32List _boxVertices(
    ({List<double> vertices, List<int> indices}) box,
    Matrix4 model,
  ) {
    final n = box.indices.length;
    // alloc: a kept text's box when its model moved
    final v = Float32List(n * 18);
    for (var k = 0; k < n; k++) {
      final i = box.indices[k];
      _vertex(v, k, model, box.vertices[i * 2], box.vertices[i * 2 + 1]);
      v.fillRange(k * 18 + 10, k * 18 + 14, 1);
    }
    return v;
  }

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

  /// True when [verticesFor] kept last frame's vertices, and true when it
  /// kept the layout and the quads shown whatever the model.
  bool _verticesHeld = false, _shapeHeld = false;

  /// The draws made with the vertices of [_vertices], with the frame's
  /// camera block, exposure, alpha and view size that they were made for.
  final draws = <(double, DrawPlan)>[];
  Uint8List? _frameInfo;
  double _exposure = 0, _alpha = 0;
  int _width = 0, _height = 0;
  bool _ends = false;
  bool _drawsMade = false;

  /// True when [draws] hold this frame, with the layout and the quads shown
  /// of last frame and the same other inputs.
  bool drawsHold(
    Uint8List frameInfo,
    double exposure,
    double alpha,
    int width,
    int height,
    bool ends,
  ) =>
      _drawsMade &&
      _shapeHeld &&
      identical(frameInfo, _frameInfo) &&
      exposure == _exposure &&
      alpha == _alpha &&
      width == _width &&
      height == _height &&
      ends == _ends;

  /// The parts of the draws, each one's vertices by a role, by their keys
  /// and in the order made.
  final _parts = <Object?, _TextPart>{};
  final _partList = KeptList<_TextPart>();

  /// The part of [key], with the [box] or the [quads] that its vertices are
  /// made from.
  _TextPart part(
    Object? key, {
    ({List<double> vertices, List<int> indices})? box,
    List<TextQuad>? quads,
  }) => (_parts[key] ?? _newPart(key))
    ..box = box
    ..quads = quads;

  // alloc-cold: a part of a kept text's draws
  _TextPart _newPart(Object? key) {
    final made = _parts[key] = _TextPart(_textRoles.take());
    _partList.add(made);
    return made;
  }

  /// Gives each part's vertices for this frame. They are last frame's while
  /// the model holds, else made through [model].
  void giveVertices(LookPasses b, Matrix4 model) {
    for (var i = 0; i < _partList.length; i++) {
      final p = _partList[i];
      if (_verticesHeld) {
        p.again(b);
      } else if (p.box case final box?) {
        p.give(b, _TtTextPlan._boxVertices(box, model));
      } else {
        p.give(b, _TtTextPlan._quadVertices(p.quads!, model));
      }
    }
  }

  /// Gives the parts' roles back.
  void giveParts() {
    for (var i = 0; i < _partList.length; i++) {
      _textRoles.give(_partList[i].roles);
    }
    _parts.clear();
    _partList.clear();
  }

  /// Clears [draws] for the draws made this frame with these inputs.
  List<(double, DrawPlan)> startDraws(
    Uint8List frameInfo,
    double exposure,
    double alpha,
    int width,
    int height,
    bool ends,
  ) {
    _drawsMade = true;
    giveParts();
    _frameInfo = frameInfo;
    _exposure = exposure;
    _alpha = alpha;
    _width = width;
    _height = height;
    _ends = ends;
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
    _shapeHeld = identical(layout, _layout) && limit == _limit;
    final same = _shapeHeld && LookPasses._sameBits(m, _model);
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

/// The roles of a kept text's draws, one for the vertices of each.
final _textRoles = RolePool('S1 text', const ['vertices']);

/// One draw of a kept text with its vertices by [roles], made from the
/// background [box] or the [quads].
final class _TextPart {
  _TextPart(this.roles);
  final List<FrameRole> roles;
  ({List<double> vertices, List<int> indices})? box;
  List<TextQuad>? quads;
  // alloc: once per part
  final _bytes = RoleBytes();
  Uint8List? _last;

  /// Gives [v] as the role's bytes this frame. Returns the role's block.
  Uint8List give(LookPasses b, Float32List v) {
    final bytes = _last = _bytes.copy(v.buffer.asUint8List());
    giveRole(b._frameBlocks, roles[0], bytes);
    b._slots.markRewritten(bytes);
    return roles[0].block;
  }

  /// Gives last frame's bytes again.
  void again(LookPasses b) {
    final bytes = _last!;
    giveRole(b._frameBlocks, roles[0], bytes);
    b._slots.markSteady(bytes);
  }
}
