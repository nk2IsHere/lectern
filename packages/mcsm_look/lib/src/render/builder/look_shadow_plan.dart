part of 'look_passes.dart';

/// One opaque TtMesh set of the frame as S1's shadows take it: the main
/// pass's draw and its MaterialParams (one buffer for both stages, so the
/// receivers' shadow constants written here reach the main draw).
class _ShadowSet {
  _ShadowSet(
    this.look,
    this.tt,
    this.group,
    this.doubleSided,
    this.draw,
    this.params, {
    this.shadowAt = _TtShadowPlan._shadow,
    this.occlusionSampler = 4,
    this.hull = false,
  });
  final AgentLook look;
  final TtMaterial tt;
  final String group;
  final bool doubleSided;
  final DrawPlan draw;
  final Float32List params;

  /// Its block's `shadow` member (vec4 index; `shadow_light`,
  /// `shadow_screen` and `shadow_color` follow), and the sampler slot of
  /// its `tt_occlusion`.
  final int shadowAt, occlusionSampler;

  /// An outline hull: it receives like its mesh but is no TtMesh surface,
  /// so it neither casts nor draws into the occlusion buffer.
  final bool hull;

  /// CastShadows (mFlags 0x100): a set without it stays out of every map
  /// (formats/telltale/visual/materials.md "TriangleSet mFlags").
  bool get casts => !hull && tt.flags & 0x100 != 0;

  /// Its draw's FrameInfo block.
  late final Uint8List frameInfo = draw.vertexResources.blocks['FrameInfo']!;

  /// Its caster memos by view and its FrameInfo's caster blocks of the view
  /// [infosView], as [_TtShadowKeep._casterDraw] last found them.
  Map<String, List<_CasterMemo?>>? memos;
  String? infosView;
  List<_CasterInfo?>? infos;
}

/// A visible agent with opaque TtMesh sets: its box corners this frame
/// (Telltale frame, [exeCorners]' order; null for a degenerate transform or
/// no mesh bounds), the light groups of all its sets (the cast-group test's)
/// and its opaque sets in draw order.
class _ShadowAgent {
  _ShadowAgent(this.look, this.corners, this.groups);
  final AgentLook look;

  /// Its box corners this frame: a skinned agent's kept caster takes its
  /// pose's each frame.
  List<Vector3>? corners;
  final Set<String> groups;
  final sets = <_ShadowSet>[];

  /// Out of the view, it only casts: no occlusion draw (its sets are in no
  /// main pass either).
  bool inView = true;
}

/// S1's shadows on the renderer, as TtShadows draws them on flutter_scene
/// (formats/telltale/visual/shadows.md): a 1024² map per type-3 caster in a
/// tile of an R32F atlas, the occlusion pass over every opaque TtMesh set
/// into the occlusion buffer (packed depth and occlusion, plus the centre
/// depth), FX_OcclusionFilter horizontally then vertically, and the
/// receivers' shadow constants reading the filtered buffer. A type-9 light
/// draws its cascades instead, each holding every caster; a type-5 projector
/// (Gobo Shadows) its texture into the same buffer. Not yet: the screen
/// tiles (the maps then apply wherever they reach, as
/// `MCSM_SHADOW_TILES=off`).
extension _TtShadowPlan on LookPasses {
  static const _tile = 1024;
  static const _maxCasters = 64, _maxLights = 12, _maxGobos = 8;
  static const _cameraRow = _maxCasters, _goboRow = _cameraRow + 1;
  static const _lightRow = _goboRow + 2 * _maxGobos;

  // The shadow member of TtMesh's MaterialParams (_params' indices).
  static const _shadow = 40;

  /// The passes before the main pass; writes the receivers' constants and
  /// occlusion texture into their main draws and the targets into [targets].
  /// What it fills is kept from frame to frame (look_shadow_keep.dart); the
  /// list it returns holds until its next call.
  List<PassPlan> _shadowPasses(
    List<_ShadowAgent> agents,
    LookFrame frame,
    MirroredCamera camera,
    Map<String, TargetSpec> targets,
  ) {
    final keep = _shadowScratch;
    final all = frame.lights;
    // Every type-3 and type-9 light draws into the one occlusion buffer; the
    // first type-3 light that is on leads (LookBinding's order): the type-3
    // lights that are on, then the other map lights in the scene's order.
    final lights = keep.lights..clear();
    for (var i = 0; i < all.length && lights.length < _maxLights; i++) {
      final l = all[i];
      if (l.type == 3 && l.on) lights.add(l);
    }
    for (var i = 0; i < all.length && lights.length < _maxLights; i++) {
      final l = all[i];
      if ((l.type == 3 || l.type == 9) && !(l.type == 3 && l.on)) {
        lights.add(l);
      }
    }
    if (lights.isEmpty) return const [];
    final lead = lights[0];
    final view = _shadowView(4 * 4 * (_lightRow + _maxLights));
    final rows = view.rows..fillRange(0, view.rows.length, 0);
    final sc = _screenCamera(camera.transform);
    // Each map: its light, cascade (−1: a type-3 caster's), fit, casters
    // and eye (flutter_scene frame). The type-3 maps first, then the
    // cascades, as TtShadows lays them out.
    var count = 0;
    final casters = keep.casters;
    for (var k = 0; k < lights.length; k++) {
      final l = lights[k];
      if (l.type != 3 || !l.on) continue;
      _castersOf(agents, l, casters);
      for (var ci = 0; ci < casters.length; ci++) {
        if (count == _maxCasters) break;
        final c = casters[ci];
        final corners = c.corners!;
        final mid = keep.mid
          ..setFrom(corners[0])
          ..add(corners[7])
          ..scale(0.5);
        final m = keep.map(count++)
          ..k = k
          ..cascade = -1;
        m.fit = fitCasterInto(corners, l.direction, l.shadowBias, m.casterFit);
        m.casters
          ..clear()
          ..add(c);
        m.eye.setValues(mid.x, mid.y, -mid.z);
      }
    }
    for (var k = 0; k < lights.length; k++) {
      final l = lights[k];
      if (l.type != 9 || !l.on) continue;
      _castersOf(agents, l, casters);
      if (casters.isEmpty || !(sc.near > 0) || !(sc.far > sc.near)) continue;
      final mn = keep.mn..setFrom(casters[0].corners![0]);
      final mx = keep.mx..setFrom(mn);
      for (var ci = 0; ci < casters.length; ci++) {
        final corners = casters[ci].corners!;
        for (var pi = 0; pi < corners.length; pi++) {
          Vector3.min(mn, corners[pi], mn);
          Vector3.max(mx, corners[pi], mx);
        }
      }
      final splits = cascadeSplits(
        sc.near,
        sc.far,
        l.shadowMaxDistance,
        l.shadowCascades,
      );
      // From the last cascade to the first, as the exe walks them.
      for (var j = splits.length - 1; j >= 0; j--) {
        final (a, b) = splits[j];
        // alloc: a cascade's corners (type-9 lights only)
        final slice = [
          for (final p in sc.sliceCorners(a, b)) Vector3(p.x, p.y, -p.z),
        ];
        final fit = fitCascade(slice, mn, mx, l.direction, l.shadowBias);
        if (fit == null || count == _maxCasters) continue;
        final m = keep.map(count++)
          ..k = k
          ..cascade = j
          ..fit = fit;
        m.casters
          ..clear()
          ..addAll(casters);
        m.eye.setZero();
      }
    }
    // The projectors whose spot texture is in the slice, in the scene's
    // light order: at most 8, all of one texture (TtShadows.addGobo).
    final gobos = keep.gobos..clear();
    final after = keep.goboAfter..clear();
    String? goboTexture;
    final shadowAt = all.indexOf(lead);
    var goboOn = false;
    for (var i = 0; i < all.length; i++) {
      final g = all[i];
      final tex = g.spotTexture;
      if (g.type != 5 || tex == null || gobos.length == _maxGobos) continue;
      final stem = _goboStem(tex);
      if (stem == null) continue;
      if (goboTexture != null &&
          goboTexture.toLowerCase() != stem.toLowerCase()) {
        continue;
      }
      goboTexture = stem;
      gobos.add(g);
      after.add(i > shadowAt);
      if (goboDrawn(g)) goboOn = true;
    }
    final drawn = count > 0 || goboOn;
    // The receivers: Receive Shadows (or Decal) and the light in the set's
    // group or the receive group (receivesFor), bit k for light k; bit i of
    // the projectors' mask for projector i the same way.
    final w = width.toDouble(), h = height.toDouble();
    final shadowColor = frame.scene.shadowColor;
    final receiving = keep.receiving..clear();
    final towardX = -lead.direction.x,
        towardY = -lead.direction.y,
        towardZ = -lead.direction.z;
    final occTexture = drawn ? _tex('occ_c') : null;
    for (var ai = 0; ai < agents.length; ai++) {
      final c = agents[ai];
      if (!c.inView) continue;
      for (var si = 0; si < c.sets.length; si++) {
        final s = c.sets[si];
        var mask = 0;
        for (var k = 0; k < lights.length; k++) {
          if (receivesFor(s.look, lights[k], s.group)) mask |= 1 << k;
        }
        var goboMask = 0;
        for (var i = 0; i < gobos.length; i++) {
          if (receivesFor(s.look, gobos[i], s.group)) goboMask |= 1 << i;
        }
        final p = s.params;
        final colorMoved = _TtSteady._put4Moved(
          p,
          (s.shadowAt + 3) * 4,
          shadowColor.x,
          shadowColor.y,
          shadowColor.z,
          0,
        );
        if (mask == 0 && goboMask == 0) {
          if (colorMoved) _steady.changed.add(p);
          continue;
        }
        receiving.add(s);
        final intensity = s.tt.receiveShadowIntensity >= 0
            ? s.tt.receiveShadowIntensity
            : s.look.receiveShadowIntensity;
        final shadowMoved = _TtSteady._put4Moved(
          p,
          s.shadowAt * 4,
          drawn ? 1 : 0,
          mask != 0 ? 1 : 2,
          lead.intensity,
          s.look.receiveShadowsDoublesided ? 1 : 0,
        );
        final lightMoved = _TtSteady._put4Moved(
          p,
          (s.shadowAt + 1) * 4,
          towardX,
          towardY,
          towardZ,
          intensity,
        );
        final screenMoved = _TtSteady._put4Moved(
          p,
          (s.shadowAt + 2) * 4,
          20 / w,
          20 / h,
          1024,
          goboMask + 256.0 * mask,
        );
        if (colorMoved || shadowMoved || lightMoved || screenMoved) {
          _steady.changed.add(p);
        }
        if (occTexture != null) {
          final r = s.draw.pixelResources;
          if (!identical(r.textures['tt_occlusion'], occTexture)) {
            r.textures['tt_occlusion'] = occTexture;
          }
          if (!identical(r.samplers[s.occlusionSampler], _nearestClamp)) {
            r.samplers[s.occlusionSampler] = _nearestClamp;
          }
        }
      }
    }
    if (!drawn) return const [];
    // The projectors' rows (formats/telltale/visual/shadows.md "Projection").
    for (var i = 0; i < gobos.length; i++) {
      final g = gobos[i];
      final r = (_goboRow + 2 * i) * 4;
      final on = goboDrawn(g);
      if (on) {
        // alloc: a projector's rows (type-5 lights only)
        final clip = goboClipRows(g);
        for (var k = 0; k < 3 && k < clip.length; k++) {
          rows.setRange((r + k) * 4, (r + k) * 4 + 4, clip[k].storage);
        }
        final m = goboTextureMatrix(g.spotTextureKeys);
        _put4(rows, (r + 4) * 4, m[0], m[1], m[2], m[3]);
        _put4(rows, (r + 5) * 4, m[4], m[5], 0, 0);
      }
      _put4(rows, (r + 3) * 4, g.intensity, on ? 1 : 0, after[i] ? 1 : 0, 0);
    }
    // The atlas: 3 × 3 tiles up to 9 maps, else ⌈√n⌉ columns (none when
    // only projectors draw).
    var cols = 3;
    while (cols * cols < count) {
      cols++;
    }
    final atlasRows = count <= 9 ? 3 : (count + cols - 1) ~/ cols;
    final (atlasName, atlasDepth) = _atlasNames(cols, atlasRows);
    if (count > 0) {
      targets
        ..[atlasName] = _spec(cols * _tile, atlasRows * _tile, 'R32_FLOAT')
        ..[atlasDepth] = _spec(
          cols * _tile,
          atlasRows * _tile,
          'D32_FLOAT_S8X24_UINT',
        );
    }
    targets
      ..[_n('occ_a')] = _spec(width, height, 'R8G8B8A8_UNORM')
      ..[_n('occ_centre')] = _spec(width, height, 'R32_FLOAT')
      ..[_n('occ_b')] = _spec(width, height, 'R8G8B8A8_UNORM')
      ..[_n('occ_c')] = _spec(width, height, 'R8G8B8A8_UNORM');
    // B = Scale(s, s, 1) of the sample matrix: the map fills texels
    // [1, 1023)², sampled over [0, s] (shadows.md "Map viewport, sampling
    // offset and bias").
    const s = 1022 / 1024;
    final casterDraws = keep.casterDraws..clear();
    final casterOnces = keep.casterOnces..clear();
    final sample = keep.sample, m = keep.toSample, row = keep.row;
    for (var i = 0; i < count; i++) {
      final map = keep.maps[i];
      final toNdc = lightNdcInto(map.fit, keep.toNdc);
      sample
        ..setIdentity()
        ..setRow(0, row..setValues(0.5 * s, 0, 0, 0.5 * s))
        ..setRow(1, row..setValues(0, -0.5 * s, 0, 0.5 * s))
        ..setRow(2, row..setValues(0, 0, 1, -map.fit.biasDepth));
      m
        ..setFrom(sample)
        ..multiply(toNdc);
      for (var r = 0; r < 3; r++) {
        final o = (i * 4 + r) * 4;
        _put4(
          rows,
          o,
          m.entry(r, 0),
          m.entry(r, 1),
          m.entry(r, 2),
          m.entry(r, 3),
        );
      }
      final tx = i % cols, ty = i ~/ cols;
      _put4(
        rows,
        (i * 4 + 3) * 4,
        tx.toDouble(),
        ty.toDouble(),
        cols.toDouble(),
        atlasRows + 16.0 * map.k + 256.0 * (map.cascade + 1),
      );
      for (var ci = 0; ci < map.casters.length; ci++) {
        final sets = map.casters[ci].sets;
        for (var si = 0; si < sets.length; si++) {
          final set = sets[si];
          if (!set.casts) continue;
          final m = _casterDraw(set, i, tx, ty, toNdc, map.eye);
          final draw = m.draw!;
          casterDraws.add(draw);
          casterOnces.add(m.once = _onceKept(draw, m.once));
        }
      }
    }
    // The shadow lights' rows: toward the light and its intensity, a
    // type-9 light's Max Distance, the edge filter (1 for the exe's and 0
    // for the smooth one) and the number of the light's maps. The cells
    // below write the rows of the light's grid.
    final exeTaps = prefs.shadowEdges == RenderPrefs.shadowEdgesExe ? 1 : 0;
    for (var k = 0; k < lights.length; k++) {
      final l = lights[k];
      final r = (_lightRow + k) * 4;
      var maps = 0;
      for (var i = 0; i < count; i++) {
        if (keep.maps[i].k == k) maps++;
      }
      _put4(
        rows,
        r * 4,
        -l.direction.x,
        -l.direction.y,
        -l.direction.z,
        l.intensity,
      );
      _put4(
        rows,
        (r + 1) * 4,
        l.type == 9 ? 1 : 0,
        l.shadowMaxDistance,
        exeTaps.toDouble(),
        maps.toDouble(),
      );
    }
    // The render camera's row: screen right, the planar view depth, 1/far
    // and the map count (no screen tiles: z, w 0), screen up.
    final up = camera.transform.getRow(1);
    final u = Vector3(up.x, up.y, up.z)..normalize();
    final d = sc.depthRow;
    _put4(
      rows,
      _cameraRow * 16,
      sc.right.x,
      sc.right.y,
      sc.right.z,
      -sc.right.dot(sc.eye),
    );
    _put4(rows, _cameraRow * 16 + 4, d.x, d.y, d.z, d.w);
    _put4(rows, _cameraRow * 16 + 8, 1 / sc.far, count.toDouble(), 0, 0);
    _put4(rows, _cameraRow * 16 + 12, u.x, u.y, u.z, -u.dot(sc.eye));
    // Each light's maps listed per cell of its plane. Every visible point
    // lies within far · (1 + 1 / P00 + 1 / P11) of the eye, no nearer than
    // the far plane's corners.
    final corner = sc.far * (1 + 1 / sc.p00.abs() + 1 / sc.p11.abs());
    final lit = view.cells.build(
      rows,
      count,
      _lightRow,
      2 / _tile,
      sc.eye,
      corner > 0 ? 1.01 * corner : double.infinity,
    );
    _cellTarget(view, targets, lit);
    // By role (one a view), its bytes written in place: a set's occlusion
    // draw holds while the rows change.
    final info = _viewRole(_shadowInfoRoles, 'S1 ShadowInfo', view.rowsBytes);
    // A set that receives none of them reads zero rows of the same size
    // (info is the role's block, empty: its bytes are the view's rows).
    final size = view.rowsBytes.length;
    // alloc: once per row count
    final zeroInfo = _zeroInfos[size] ??= Uint8List(size);
    // The occlusion pass: every opaque TtMesh set; receivers read the maps
    // and the projector's texture.
    final atlas = count > 0
        // alloc: once per atlas
        ? _texes[atlasName] ??= TargetTexture(atlasName)
        : LookPasses._white;
    final gobo = goboTexture == null
        ? LookPasses._white
        // alloc: once per projector texture
        : _goboTextures[goboTexture] ??= FileTexture(goboTexture);
    // The pass is also the frame's opaque depth prepass: it writes the
    // linear depth the depth of field reads, and the glow mask draws over
    // its depth (TtShadows' merged pass, the look's default on macOS).
    targets[_n('linear_depth')] = _spec(width, height, 'R32_FLOAT');
    final f = camera.forward;
    view.prepass
      ..[0] = f.x
      ..[1] = f.y
      ..[2] = f.z
      ..[3] = 0;
    final prepass = _viewRole(
      _prepassRoles,
      'S1 PrepassInfo',
      view.prepassBytes,
    );
    // Every set's depth first, then the surfaces, which test equal: the
    // caster loop runs once a pixel (occlusion_depth.frag).
    final occlusion = keep.occlusion..clear();
    final surfaces = keep.occlusionSurfaces..clear();
    for (var ai = 0; ai < agents.length; ai++) {
      final c = agents[ai];
      if (!c.inView) continue;
      for (var si = 0; si < c.sets.length; si++) {
        final set = c.sets[si];
        if (set.hull) continue;
        final m = receiving.contains(set)
            ? _occlusionDraw(set, info, atlas, gobo, prepass, view.cellTexture)
            : _occlusionDraw(set, zeroInfo, null, null, prepass, null);
        occlusion.add(m.depth);
        surfaces.add(m.draw);
      }
    }
    for (var i = 0; i < surfaces.length; i++) {
      occlusion.add(surfaces[i]);
    }
    final passes = keep.passes..clear();
    if (count > 0) {
      final (colors, depth) = view.atlas[atlasName] ??= _atlasAttachments(
        atlasName,
        atlasDepth,
      );
      passes.add(
        _pass('shadow_maps', colors, depth, casterDraws, onces: casterOnces),
      );
    }
    // The smooth filter's reach along an edge grows with the view's height
    // over 720 lines, the size of the exe's captures. The exe's taps reach
    // 6 pixels at every size.
    final reach = exeTaps == 1 ? 0.0 : math.max(1.0, h / 720);
    passes
      ..add(
        _pass(
          'occlusion',
          _occlusionColors(view, camera.far),
          view.depth!,
          occlusion,
        ),
      )
      ..add(
        _filterPass(
          view,
          'occlusion_filter_h',
          'occ_a',
          'occ_b',
          1,
          0,
          occlusionFilterScale(w, sc.p00, sc.far),
          reach,
        ),
      )
      ..add(
        _filterPass(
          view,
          'occlusion_filter_v',
          'occ_b',
          'occ_c',
          0,
          1,
          occlusionFilterScale(h, sc.p11, sc.far),
          reach,
        ),
      );
    return passes;
  }

  /// [v[o..o+3]] = a, b, c, d (each stored as the list's float).
  static void _put4(
    Float32List v,
    int o,
    double a,
    double b,
    double c,
    double d,
  ) {
    v[o] = a;
    v[o + 1] = b;
    v[o + 2] = c;
    v[o + 3] = d;
  }

  /// [agents] that cast into [l]'s maps, into [out] in order: placed, in
  /// its cast group, with a set that casts.
  static void _castersOf(
    List<_ShadowAgent> agents,
    TtLight l,
    KeptList<_ShadowAgent> out,
  ) {
    out.clear();
    for (var i = 0; i < agents.length; i++) {
      final c = agents[i];
      if (c.corners == null || !castsFor(c.look, l, c.groups)) continue;
      for (var si = 0; si < c.sets.length; si++) {
        if (c.sets[si].casts) {
          out.add(c);
          break;
        }
      }
    }
  }

  // alloc-cold: once per view and atlas grid.
  (List<Attachment>, Attachment) _atlasAttachments(String name, String depth) =>
      (
        [
          Attachment(name, clear: const [1, 1, 1, 1]),
        ],
        Attachment(depth, clearDepth: 1, clearStencil: 0),
      );

  /// The occlusion pass's colour attachments: last frame's while their
  /// targets and the camera's far plane hold (and its depth with them).
  List<Attachment> _occlusionColors(_ShadowView v, double far) {
    final a = _n('occ_a'), l = _n('linear_depth'), c = _n('occ_centre');
    final dn = _n('depth');
    if (v.colors == null ||
        v.far != far ||
        v.occA != a ||
        v.linearDepth != l ||
        v.occCentre != c ||
        v.depthName != dn) {
      v
        ..far = far
        ..occA = a
        ..linearDepth = l
        ..occCentre = c
        ..depthName = dn
        ..colors = _occlusionColorsOf(far)
        ..depth = _on(
          const Attachment('depth', clearDepth: 1, clearStencil: 0),
        );
    }
    return v.colors!;
  }

  // alloc-cold: a view whose targets or far plane changed.
  List<Attachment> _occlusionColorsOf(double far) => [
    _on(const Attachment('occ_a', clear: [0, 0, 0, 0])),
    Attachment(_n('linear_depth'), clear: [far, 0, 0, 1]),
    _on(const Attachment('occ_centre', clear: [0, 0, 0, 0])),
  ];

  /// The view's role in [roles] (named [prefix] and the view), with
  /// [bytes] as its bytes this frame.
  Uint8List _viewRole(
    Map<String, FrameRole> roles,
    String prefix,
    Uint8List bytes,
  ) {
    // alloc: once per view
    final role = roles[_view] ??= FrameRole('$prefix $_view');
    _frameBlocks[role.block] = bytes;
    return role.block;
  }

  /// [set]'s occlusion draw: a receiver's reads [info], [atlas], the
  /// projector map [gobo] and the maps' [cells]; another's (null maps) zero
  /// rows and placeholders.
  /// Its pixel stage reads the members of the set's MaterialParams that it
  /// needs from the material rows of the pulled pass. Last frame's draw of
  /// [set] while its inputs are the same objects, with its depth draw.
  _OcclusionMemo _occlusionDraw(
    _ShadowSet set,
    Uint8List info,
    TextureRef? atlas,
    TextureRef? gobo,
    Uint8List prepass,
    TextureRef? cells,
  ) {
    final m = _occlusionMemos[set.draw];
    if (m != null &&
        identical(m.info, info) &&
        identical(m.atlas, atlas) &&
        identical(m.gobo, gobo) &&
        identical(m.prepass, prepass) &&
        identical(m.cells, cells) &&
        m.width == width &&
        m.height == height) {
      return m;
    }
    // alloc: a set whose occlusion draw changed
    final memo = _OcclusionMemo(
      _occlusionDrawOf(set, info, atlas, gobo, prepass, cells),
      _occlusionDepthOf(set),
      info,
      atlas,
      gobo,
      prepass,
      cells,
      width,
      height,
    );
    _occlusionMemos[set.draw] = memo;
    return memo;
  }

  // alloc-cold: a set whose occlusion draw changed.
  DrawPlan _occlusionDrawOf(
    _ShadowSet set,
    Uint8List info,
    TextureRef? atlas,
    TextureRef? gobo,
    Uint8List prepass,
    TextureRef? cells,
  ) => DrawPlan(
    label: 'occlusion ${set.draw.label}',
    vertex: set.draw.vertex,
    pixel: LookPrograms.occlusion,
    geometry: set.draw.geometry,
    state: DrawState(
      cull: set.doubleSided ? 'none' : 'back',
      frontCounterClockwise: true,
      depthWrite: false,
      depthFunc: 'equal',
      blends: const [Blend(), Blend(), Blend()],
    ),
    viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
    vertexResources: set.draw.vertexResources,
    pixelResources: StageResources(
      blocks: {
        'MaterialParams': set.draw.pixelResources.blocks['MaterialParams']!,
        'TtShadowInfo': info,
        'TtPrepassInfo': prepass,
      },
      textures: {
        'diffuse_map': set.draw.pixelResources.textures['diffuse_map']!,
        'tt_shadow_atlas': atlas ?? LookPasses._white,
        'random_lookup': atlas != null
            ? const FileTexture('random_lookup')
            : LookPasses._black,
        'tt_gobo_map': gobo ?? LookPasses._white,
        'tt_shadow_tiles': LookPasses._black,
        'tt_occlusion_cells': ?cells,
      },
      samplers: {
        0: set.draw.pixelResources.samplers[0]!,
        1: _nearestClamp,
        2: const SamplerState(
          minLinear: false,
          magLinear: false,
          mipLinear: false,
        ),
        3: const SamplerState(mipLinear: false),
        4: const SamplerState(
          minLinear: false,
          magLinear: false,
          mipLinear: false,
        ),
      },
    ),
  );

  // alloc-cold: a set whose occlusion draw changed.
  /// [set]'s depth in the occlusion pass: its alpha test, no colour.
  DrawPlan _occlusionDepthOf(_ShadowSet set) => DrawPlan(
    label: 'occlusion depth ${set.draw.label}',
    vertex: set.draw.vertex,
    pixel: LookPrograms.occlusionDepth,
    geometry: set.draw.geometry,
    state: DrawState(
      cull: set.doubleSided ? 'none' : 'back',
      frontCounterClockwise: true,
      blends: const [
        Blend(writeMask: 0),
        Blend(writeMask: 0),
        Blend(writeMask: 0),
      ],
    ),
    viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
    vertexResources: set.draw.vertexResources,
    pixelResources: StageResources(
      blocks: {
        'MaterialParams': set.draw.pixelResources.blocks['MaterialParams']!,
      },
      textures: {
        'diffuse_map': set.draw.pixelResources.textures['diffuse_map']!,
      },
      samplers: {0: set.draw.pixelResources.samplers[0]!},
    ),
  );

  static const _nearestClamp = SamplerState(
    minLinear: false,
    magLinear: false,
    mipLinear: false,
    address: ['clamp', 'clamp', 'clamp'],
  );
}

final _casterPalettes = <String, List<String>>{};

/// An agent's caster skin as last set up: its meshes and binds, the bones
/// with vertices that the binds know, their palette list, the palette
/// entries, and by bone index its bind and a kept skinning matrix. Each
/// entry has its bone's kept matrix, or null for a bone that is not one of
/// [bones].
final class _CasterSkin {
  // alloc-cold: an agent whose meshes or rig changed
  _CasterSkin(this.meshes, this.binds, this.bones, this.palette)
    : bindOf = [for (final b in bones) binds[b]!],
      skins = [for (final _ in bones) Matrix4.zero()],
      entries = [for (final m in meshes) ...m.palettes] {
    final byBone = {for (final (i, b) in bones.indexed) b: skins[i]};
    entrySkins = [for (final e in entries) byBone[e.bone]];
  }
  final List<MeshBounds> meshes;
  final Map<String, Matrix4> binds;
  final List<String> bones, palette;
  final List<Matrix4> bindOf, skins;
  final List<PaletteSphere> entries;
  late final List<Matrix4?> entrySkins;

  /// The box of the joints of [table] at [tableAt] in their version
  /// [tableVersion], with [skins] as they made it. It is [corners] or null.
  (Vector3, Vector3)? box;
  Float32List? table;
  int tableAt = 0, tableVersion = -1;
  final mn = Vector3.zero(), mx = Vector3.zero();
  late final corners = (mn, mx);
}

final _casterSkins = <String, _CasterSkin>{};
final _casterWorld = Matrix4.zero();

/// [agent]'s caster skin for [meshes] and [binds]: last frame's while they
/// are the same objects.
_CasterSkin _casterSkinFor(
  String agent,
  List<MeshBounds> meshes,
  Map<String, Matrix4> binds,
) {
  final had = _casterSkins[agent];
  if (had != null &&
      identical(had.binds, binds) &&
      had.meshes.length == meshes.length) {
    var same = true;
    for (var i = 0; i < meshes.length && same; i++) {
      same = identical(had.meshes[i], meshes[i]);
    }
    if (same) return had;
  }
  // alloc: an agent whose meshes or rig changed
  final bones = <String>{
    for (final m in meshes)
      for (final e in m.palettes)
        if (e.verts > 0 && binds.containsKey(e.bone)) e.bone,
  }.toList();
  // One list per joint set: the frame source keeps rows and joint
  // indices per palette list, by identity (a new list grew its tables
  // by an entry per call).
  final palette = _casterPalettes[bones.join(' ')] ??= bones;
  // alloc: an agent whose meshes or rig changed
  return _casterSkins[agent] = _CasterSkin(
    List.of(meshes),
    binds,
    bones,
    palette,
  );
}

/// [a]'s box corners this frame as the look's AgentBounds takes them: for a
/// skinned agent its posed box ([_posedBox]); else (or with no sphere
/// resolving) the union of its meshes' stored boxes; then the 8 corners
/// through the agent's world × render scale
/// (formats/telltale/visual/shadows.md "View culling").
List<Vector3>? _casterCorners(
  SceneAgent a,
  Vector3 scale,
  List<MeshBounds> meshes,
  Map<String, Matrix4>? binds, [
  List<Vector3>? into,
]) {
  final world = _scaledWorld(a, scale);
  if (world.determinant().abs() < 1e-12) return null;
  var box = binds == null ? null : _posedBox(a, meshes, binds);
  if (box == null) {
    Vector3? mn, mx;
    for (final m in meshes) {
      if (mn == null || mx == null) {
        mn = m.min.clone();
        mx = m.max.clone();
      } else {
        Vector3.min(mn, m.min, mn);
        Vector3.max(mx, m.max, mx);
      }
    }
    if (mn == null || mx == null) return null;
    box = (mn, mx);
  }
  return into != null && into.length == 8
      ? exeCornersInto(box.$1, box.$2, world, into)
      : exeCorners(box.$1, box.$2, world);
}

/// [a]'s world × render [scale] in a kept matrix that the next call
/// overwrites.
Matrix4 _scaledWorld(SceneAgent a, Vector3 scale) => _casterWorld
  ..storage.setAll(0, a.world)
  ..scaleByVector3(scale);

/// [a]'s posed box in its root space: every bone-palette sphere with
/// vertices through its bone's skinning (posed root-space joint × inverse
/// bind), hidden meshes included; null when no sphere resolves. Kept while
/// the agent's joint table holds the same joints.
(Vector3, Vector3)? _posedBox(
  SceneAgent a,
  List<MeshBounds> meshes,
  Map<String, Matrix4> binds,
) {
  final c = _casterSkinFor(a.name, meshes, binds);
  final bones = c.bones;
  final t = bones.isEmpty ? null : a.jointTable;
  if (t == null) return null;
  final idx = t.poseJoints(c.palette);
  // Without a pose every joint is the identity.
  final table = idx == null ? null : t.joints;
  final at = idx == null ? 0 : t.jointsAt;
  final version = idx == null ? -1 : t.jointsVersion;
  if (c.tableVersion >= 0 &&
      identical(table, c.table) &&
      at == c.tableAt &&
      version == c.tableVersion) {
    return c.box;
  }
  final skins = c.skins, bindOf = c.bindOf;
  for (var k = 0; k < bones.length; k++) {
    // The posed joint's first three rows over the identity's last row
    // (setEntry's places), then p * bind, as Matrix4's `*` multiplies a
    // copy of p.
    final m = skins[k], e = m.storage;
    final i = idx == null ? -1 : idx[k];
    if (i < 0) {
      m.setIdentity();
    } else {
      final o = at + i * 16;
      for (var col = 0; col < 4; col++) {
        for (var r = 0; r < 3; r++) {
          e[col * 4 + r] = table![o + col * 4 + r];
        }
      }
      e[3] = 0;
      e[7] = 0;
      e[11] = 0;
      e[15] = 1;
    }
    m.multiply(bindOf[k]);
  }
  c
    ..table = table
    ..tableAt = at
    ..tableVersion = version;
  return c.box = paletteBoxInto(c.entries, c.entrySkins, c.mn, c.mx)
      ? c.corners
      : null;
}

/// A set's occlusion draw as last made, with what made it.
final class _OcclusionMemo {
  _OcclusionMemo(
    this.draw,
    this.depth,
    this.info,
    this.atlas,
    this.gobo,
    this.prepass,
    this.cells,
    this.width,
    this.height,
  );
  final DrawPlan draw, depth;
  final Uint8List info, prepass;
  final TextureRef? atlas, gobo, cells;
  final int width, height;
}
