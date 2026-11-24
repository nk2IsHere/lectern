part of 'tt_frame_builder.dart';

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
}

/// A visible agent with opaque TtMesh sets: its box corners this frame
/// (Telltale frame, [exeCorners]' order; null for a degenerate transform or
/// no mesh bounds), the light groups of all its sets (the cast-group test's)
/// and its opaque sets in draw order.
class _ShadowAgent {
  _ShadowAgent(this.look, this.corners, this.groups);
  final AgentLook look;
  final List<Vector3>? corners;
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
extension _TtShadowPlan on TtFrameBuilder {
  static const _tile = 1024;
  static const _maxCasters = 64, _maxLights = 12, _maxGobos = 8;
  static const _cameraRow = _maxCasters, _goboRow = _cameraRow + 1;
  static const _lightRow = _goboRow + 2 * _maxGobos;

  // Members of TtMesh's MaterialParams (_params' indices).
  static const _mode = 0, _lm = 1, _uvXform = 7;
  static const _shadow = 40, _shadowLight = 41, _shadowScreen = 42;

  /// The passes before the main pass; writes the receivers' constants and
  /// occlusion texture into their main draws and the targets into [targets].
  List<PassPlan> _shadowPasses(
    List<_ShadowAgent> agents,
    LookFrame frame,
    TtCamera camera,
    Map<String, TargetSpec> targets,
  ) {
    // Every type-3 and type-9 light draws into the one occlusion buffer; the
    // first type-3 light that is on leads (LookBinding's order).
    final lights = [
      ...shadowLights(frame.lights),
      for (final l in mapShadowLights(frame.lights))
        if (!(l.type == 3 && l.on)) l,
    ].take(_maxLights).toList();
    if (lights.isEmpty) return const [];
    final lead = lights.first;
    final rows = Float32List(4 * 4 * (_lightRow + _maxLights));
    final sc = ScreenCamera.fromViewProjection(camera.transform);
    // Each map: its light, cascade (−1: a type-3 caster's), fit, casters
    // and eye (flutter_scene frame). The type-3 maps first, then the
    // cascades, as TtShadows lays them out.
    final maps = <(int, int, ShadowFit, List<_ShadowAgent>, Vector3)>[];
    List<_ShadowAgent> castersOf(TtLight l) => [
      for (final c in agents)
        if (c.corners != null &&
            castsFor(c.look, l, c.groups) &&
            c.sets.any((s) => s.casts))
          c,
    ];
    for (final (k, l) in lights.indexed) {
      if (l.type != 3 || !l.on) continue;
      for (final c in castersOf(l)) {
        if (maps.length == _maxCasters) break;
        final corners = c.corners!;
        final mid = (corners[0] + corners[7]) * 0.5;
        maps.add((
          k,
          -1,
          fitCaster(corners, l.direction, l.shadowBias),
          [c],
          Vector3(mid.x, mid.y, -mid.z),
        ));
      }
    }
    for (final (k, l) in lights.indexed) {
      if (l.type != 9 || !l.on) continue;
      final casters = castersOf(l);
      if (casters.isEmpty || !(sc.near > 0) || !(sc.far > sc.near)) continue;
      final mn = casters.first.corners!.first.clone();
      final mx = mn.clone();
      for (final c in casters) {
        for (final p in c.corners!) {
          Vector3.min(mn, p, mn);
          Vector3.max(mx, p, mx);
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
        final slice = [
          for (final p in sc.sliceCorners(a, b)) Vector3(p.x, p.y, -p.z),
        ];
        final fit = fitCascade(slice, mn, mx, l.direction, l.shadowBias);
        if (fit == null || maps.length == _maxCasters) continue;
        maps.add((k, j, fit, casters, Vector3.zero()));
      }
    }
    final count = maps.length;
    // The projectors whose spot texture is in the slice, in the scene's
    // light order: at most 8, all of one texture (TtShadows.addGobo).
    final gobos = <(TtLight, bool)>[];
    String? goboTexture;
    final shadowAt = frame.lights.indexOf(lead);
    for (final (i, g) in frame.lights.indexed) {
      final tex = g.spotTexture;
      if (g.type != 5 || tex == null || gobos.length == _maxGobos) continue;
      final stem = tex.replaceAll(
        RegExp(r'\.d3dtx$', caseSensitive: false),
        '',
      );
      if (!File('$slice/textures/$stem.png').existsSync()) continue;
      if (goboTexture != null &&
          goboTexture.toLowerCase() != stem.toLowerCase()) {
        continue;
      }
      goboTexture = stem;
      gobos.add((g, i > shadowAt));
    }
    final drawn = count > 0 || gobos.any((g) => goboDrawn(g.$1));
    // The receivers: Receive Shadows (or Decal) and the light in the set's
    // group or the receive group (receivesFor), bit k for light k; bit i of
    // the projectors' mask for projector i the same way.
    final w = width.toDouble(), h = height.toDouble();
    final shadowColor = frame.scene.shadowColor;
    final receiving = Set<_ShadowSet>.identity();
    for (final c in agents) {
      if (!c.inView) continue;
      for (final s in c.sets) {
        var mask = 0;
        for (final (k, l) in lights.indexed) {
          if (receivesFor(s.look, l, s.group)) mask |= 1 << k;
        }
        var goboMask = 0;
        for (final (i, (g, _)) in gobos.indexed) {
          if (receivesFor(s.look, g, s.group)) goboMask |= 1 << i;
        }
        s.params.setAll((s.shadowAt + 3) * 4, [
          shadowColor.x,
          shadowColor.y,
          shadowColor.z,
          0,
        ]);
        if (mask == 0 && goboMask == 0) continue;
        receiving.add(s);
        final intensity = s.tt.receiveShadowIntensity >= 0
            ? s.tt.receiveShadowIntensity
            : s.look.receiveShadowIntensity;
        final toward = -lead.direction;
        s.params
          ..setAll(s.shadowAt * 4, [
            drawn ? 1 : 0,
            mask != 0 ? 1 : 2,
            lead.intensity,
            s.look.receiveShadowsDoublesided ? 1 : 0,
          ])
          ..setAll((s.shadowAt + 1) * 4, [
            toward.x,
            toward.y,
            toward.z,
            intensity,
          ])
          ..setAll((s.shadowAt + 2) * 4, [
            20 / w,
            20 / h,
            1024,
            goboMask + 256.0 * mask,
          ]);
        if (drawn) {
          s.draw.pixelResources.textures['tt_occlusion'] = _tex('occ_c');
          s.draw.pixelResources.samplers[s.occlusionSampler] = _nearestClamp;
        }
      }
    }
    if (!drawn) return const [];
    // The projectors' rows (formats/telltale/visual/shadows.md "Projection").
    for (final (i, (g, after)) in gobos.indexed) {
      final r = (_goboRow + 2 * i) * 4;
      final on = goboDrawn(g);
      if (on) {
        for (final (k, v) in goboClipRows(g).take(3).indexed) {
          rows.setAll((r + k) * 4, v.storage);
        }
        final m = goboTextureMatrix(g.spotTextureKeys);
        rows
          ..setAll((r + 4) * 4, [m[0], m[1], m[2], m[3]])
          ..setAll((r + 5) * 4, [m[4], m[5], 0, 0]);
      }
      rows.setAll((r + 3) * 4, [g.intensity, on ? 1 : 0, after ? 1 : 0, 0]);
    }
    // The atlas: 3 × 3 tiles up to 9 maps, else ⌈√n⌉ columns (none when
    // only projectors draw).
    var cols = 3;
    while (cols * cols < count) {
      cols++;
    }
    final atlasRows = count <= 9 ? 3 : (count + cols - 1) ~/ cols;
    // Named by its grid, whatever the view's size: a scene drawn after this
    // one in the frame (S1's views, its render textures' views) reuses it
    // only at the same grid.
    final atlasName = 'shadow_atlas_${cols}x$atlasRows';
    if (count > 0) {
      targets
        ..[atlasName] = TargetSpec(cols * _tile, atlasRows * _tile, 'R32_FLOAT')
        ..['${atlasName}_depth'] = TargetSpec(
          cols * _tile,
          atlasRows * _tile,
          'D32_FLOAT_S8X24_UINT',
        );
    }
    targets
      ..[_n('occ_a')] = TargetSpec(width, height, 'R8G8B8A8_UNORM')
      ..[_n('occ_centre')] = TargetSpec(width, height, 'R32_FLOAT')
      ..[_n('occ_b')] = TargetSpec(width, height, 'R8G8B8A8_UNORM')
      ..[_n('occ_c')] = TargetSpec(width, height, 'R8G8B8A8_UNORM');
    // B = Scale(s, s, 1) of the sample matrix: the map fills texels
    // [1, 1023)², sampled over [0, s] (shadows.md "Map viewport, sampling
    // offset and bias").
    const s = 1022 / 1024;
    final casterDraws = <DrawPlan>[];
    for (final (i, (k, cascade, fit, casters, eye)) in maps.indexed) {
      final toNdc = lightNdc(fit);
      final sample = Matrix4.identity()
        ..setRow(0, Vector4(0.5 * s, 0, 0, 0.5 * s))
        ..setRow(1, Vector4(0, -0.5 * s, 0, 0.5 * s))
        ..setRow(2, Vector4(0, 0, 1, -fit.biasDepth));
      final m = sample * toNdc;
      for (var r = 0; r < 3; r++) {
        rows.setAll((i * 4 + r) * 4, m.getRow(r).storage);
      }
      final tx = i % cols, ty = i ~/ cols;
      rows.setAll((i * 4 + 3) * 4, [
        tx.toDouble(),
        ty.toDouble(),
        cols.toDouble(),
        atlasRows + 16.0 * k + 256.0 * (cascade + 1),
      ]);
      for (final set in [for (final c in casters) ...c.sets]) {
        if (!set.casts) continue;
        casterDraws.add(
          DrawPlan(
            label: 'caster ${set.draw.label}',
            vertex: set.draw.vertex,
            pixel: 'S1/TtShadowCasterFragment.frag',
            geometry: set.draw.geometry,
            state: DrawState(
              cull: set.doubleSided ? 'none' : 'back',
              frontCounterClockwise: true,
              blends: const [Blend()],
            ),
            viewport: [
              tx * _tile + 1.0,
              ty * _tile + 1.0,
              _tile - 2.0,
              _tile - 2.0,
              0,
              1,
            ],
            vertexResources: _withCamera(set.draw.vertexResources, toNdc, eye),
            pixelResources: StageResources(
              blocks: {'TtDepthParams': _depthParams(set.params)},
              textures: {
                'diffuse_map': set.draw.pixelResources.textures['diffuse_map']!,
              },
              samplers: {0: set.draw.pixelResources.samplers[0]!},
            ),
          ),
        );
      }
    }
    // The shadow lights' rows: toward the light and its intensity, and a
    // type-9 light's Max Distance.
    for (final (k, l) in lights.indexed) {
      final r = (_lightRow + k) * 4;
      final toward = -l.direction;
      rows
        ..setAll(r * 4, [toward.x, toward.y, toward.z, l.intensity])
        ..setAll((r + 1) * 4, [l.type == 9 ? 1 : 0, l.shadowMaxDistance, 0, 0]);
    }
    // The render camera's row: screen right, the planar view depth, 1/far
    // and the map count (no screen tiles: z, w 0), screen up.
    final up = camera.transform.getRow(1);
    final u = Vector3(up.x, up.y, up.z)..normalize();
    final d = sc.depthRow;
    rows
      ..setAll(_cameraRow * 16, [
        sc.right.x,
        sc.right.y,
        sc.right.z,
        -sc.right.dot(sc.eye),
      ])
      ..setAll(_cameraRow * 16 + 4, [d.x, d.y, d.z, d.w])
      ..setAll(_cameraRow * 16 + 8, [1 / sc.far, count.toDouble(), 0, 0])
      ..setAll(_cameraRow * 16 + 12, [u.x, u.y, u.z, -u.dot(sc.eye)]);
    // Last frame's blocks while the same bytes, so the occlusion draws of
    // still sets are last frame's (_occlusionDraw).
    // By role (one a view), so a set's occlusion draw holds while the rows
    // change.
    final info = _viewRole(
      _shadowInfoRoles,
      'S1 ShadowInfo',
      rows.buffer.asUint8List(),
    );
    // alloc: once per row count
    final zeroInfo = _zeroInfos[info.length] ??= Uint8List(info.length);
    // The occlusion pass: every opaque TtMesh set; receivers read the maps
    // and the projector's texture.
    final atlas = count > 0
        ? _texes[atlasName] ??= TargetTexture(atlasName)
        : TtFrameBuilder._white;
    final gobo = goboTexture == null
        ? TtFrameBuilder._white
        // alloc: once per projector texture
        : _goboTextures[goboTexture] ??= FileTexture(goboTexture);
    // The pass is also the frame's opaque depth prepass: it writes the
    // linear depth the depth of field reads, and the glow mask draws over
    // its depth (TtShadows' merged pass, the look's default on macOS).
    targets[_n('linear_depth')] = TargetSpec(width, height, 'R32_FLOAT');
    final f = camera.forward;
    final prepass = _viewRole(
      _prepassRoles,
      'S1 PrepassInfo',
      Float32List.fromList([f.x, f.y, f.z, 0]).buffer.asUint8List(),
    );
    final occlusion = <DrawPlan>[
      for (final c in agents)
        if (c.inView)
          for (final set in c.sets)
            if (!set.hull)
              receiving.contains(set)
                  ? _occlusionDraw(set, info, atlas, gobo, prepass)
                  : _occlusionDraw(set, zeroInfo, null, null, prepass),
    ];
    return [
      if (count > 0)
        RenderPassPlan(
          'shadow_maps',
          [
            Attachment(atlasName, clear: const [1, 1, 1, 1]),
          ],
          Attachment('${atlasName}_depth', clearDepth: 1, clearStencil: 0),
          casterDraws,
        ),
      RenderPassPlan(
        'occlusion',
        [
          _on(const Attachment('occ_a', clear: [0, 0, 0, 0])),
          Attachment(_n('linear_depth'), clear: [camera.far, 0, 0, 1]),
          _on(const Attachment('occ_centre', clear: [0, 0, 0, 0])),
        ],
        _on(const Attachment('depth', clearDepth: 1, clearStencil: 0)),
        occlusion,
      ),
      _filterPass(
        'occlusion_filter_h',
        'occ_a',
        'occ_b',
        1,
        0,
        occlusionFilterScale(w, sc.p00, sc.far),
      ),
      _filterPass(
        'occlusion_filter_v',
        'occ_b',
        'occ_c',
        0,
        1,
        occlusionFilterScale(h, sc.p11, sc.far),
      ),
    ];
  }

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

  /// [set]'s occlusion draw: a receiver's reads [info], [atlas] and the
  /// projector map [gobo]; another's (null maps) zero rows and placeholders.
  /// Last frame's draw of [set] while its inputs are the same objects and
  /// its depth parameters the same values.
  DrawPlan _occlusionDraw(
    _ShadowSet set,
    Uint8List info,
    TextureRef? atlas,
    TextureRef? gobo,
    Uint8List prepass,
  ) {
    final m = _occlusionMemos[set.draw];
    if (m != null &&
        identical(m.info, info) &&
        identical(m.atlas, atlas) &&
        identical(m.gobo, gobo) &&
        identical(m.prepass, prepass) &&
        m.width == width &&
        m.height == height) {
      // Its depth parameters this frame, by its role.
      _depthParamsInto(set.params, m.depth);
      _frameBlocks[m.role.block] = m.depthBytes;
      return m.draw;
    }
    // alloc: a set whose occlusion draw changed
    final depth = _depthParamsInto(set.params, Float32List(24));
    // alloc: a set whose occlusion draw changed
    final role = FrameRole('S1 TtDepthParams ${_occlusionRoles++}');
    final memo = _OcclusionMemo(
      _occlusionDrawOf(set, role.block, info, atlas, gobo, prepass),
      depth,
      role,
      info,
      atlas,
      gobo,
      prepass,
      width,
      height,
    );
    _occlusionMemos[set.draw] = memo;
    _frameBlocks[role.block] = memo.depthBytes;
    return memo.draw;
  }

  // alloc-cold: a set whose occlusion draw changed.
  DrawPlan _occlusionDrawOf(
    _ShadowSet set,
    Uint8List depth,
    Uint8List info,
    TextureRef? atlas,
    TextureRef? gobo,
    Uint8List prepass,
  ) => DrawPlan(
    label: 'occlusion ${set.draw.label}',
    vertex: set.draw.vertex,
    pixel: 'S1/TtShadowOcclusion8DepthFragment.frag',
    geometry: set.draw.geometry,
    state: DrawState(
      cull: set.doubleSided ? 'none' : 'back',
      frontCounterClockwise: true,
      blends: const [Blend(), Blend(), Blend()],
    ),
    viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
    vertexResources: set.draw.vertexResources,
    pixelResources: StageResources(
      blocks: {
        'TtDepthParams': depth,
        'TtShadowInfo': info,
        'TtPrepassInfo': prepass,
      },
      textures: {
        'diffuse_map': set.draw.pixelResources.textures['diffuse_map']!,
        'tt_shadow_atlas': atlas ?? TtFrameBuilder._white,
        'random_lookup': atlas != null
            ? const FileTexture('random_lookup')
            : TtFrameBuilder._black,
        'tt_gobo_map': gobo ?? TtFrameBuilder._white,
        'tt_shadow_tiles': TtFrameBuilder._black,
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

  /// One FX_OcclusionFilter pass from [source] into [target] along
  /// ([ax], [ay]), with the centre depth.
  RenderPassPlan _filterPass(
    String name,
    String source,
    String target,
    double ax,
    double ay,
    double scale,
  ) => RenderPassPlan(
    name,
    [Attachment(_n(target))],
    null,
    [
      DrawPlan(
        label: name,
        vertex: 'S1/FullscreenVertex.vert',
        pixel: 'S1/TtShadowFilter8Fragment.frag',
        geometry: InlineGeometry(TtFrameBuilder._quad, 8, const {
          0: ('R32G32_FLOAT', 0),
        }, 6),
        state: const DrawState(
          cull: 'none',
          depthTest: false,
          depthWrite: false,
          blends: [Blend()],
        ),
        viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
        vertexResources: StageResources(),
        pixelResources: StageResources(
          blocks: {
            'OcclusionFilterInfo': Float32List.fromList([
              ax,
              ay,
              scale,
              0,
              width.toDouble(),
              height.toDouble(),
              1 / width,
              1 / height,
            ]).buffer.asUint8List(),
          },
          textures: {
            'occlusion_in': _tex(source),
            'centre_depth': _tex('occ_centre'),
          },
          samplers: {0: _nearestClamp, 1: _nearestClamp},
        ),
      ),
    ],
  );

  static const _nearestClamp = SamplerState(
    minLinear: false,
    magLinear: false,
    mipLinear: false,
    address: ['clamp', 'clamp', 'clamp'],
  );

  /// TtDepthParams: mode, lm, uv_xform, shadow, shadow_light, shadow_screen
  /// of the set's MaterialParams.
  static Uint8List _depthParams(Float32List p) => Float32List.fromList(
    _depthParamsInto(p, _depthScratch),
  ).buffer.asUint8List();

  /// [_depthParams]' floats written into [out] (24 floats).
  static Float32List _depthParamsInto(Float32List p, Float32List out) {
    for (var i = 0; i < _depthMembers.length; i++) {
      final m = _depthMembers[i];
      out.setRange(i * 4, i * 4 + 4, p, m * 4);
    }
    return out;
  }

  static const _depthMembers = [
    _mode,
    _lm,
    _uvXform,
    _shadow,
    _shadowLight,
    _shadowScreen,
  ];
  static final _depthScratch = Float32List(24);

  /// [r]'s vertex stage drawn from another camera ([vp], [eye]; the
  /// flutter_scene frame): its FrameInfo's camera members replaced
  /// (unskinned: from float 0, skinned: after the model matrix).
  /// A frame role's block reads its bytes for this frame.
  StageResources _withCamera(StageResources r, Matrix4 vp, Vector3 eye) {
    final block = r.blocks['FrameInfo']!;
    final info = Float32List.fromList(
      (_frameBlocks[block] ?? block).buffer.asFloat32List(),
    );
    final at = info.length == 44 ? 16 : 0;
    info
      ..setAll(at, vp.storage)
      ..setAll(at + 16, [eye.x, eye.y, eye.z]);
    return StageResources(
      blocks: {...r.blocks, 'FrameInfo': info.buffer.asUint8List()},
      textures: r.textures,
      samplers: r.samplers,
    );
  }
}

final _casterPalettes = <String, List<String>>{};

/// An agent's caster skin as last set up: its meshes and binds, the bones
/// with vertices that the binds know, their palette list, a kept matrix per
/// bone and the palette entries.
final class _CasterSkin {
  _CasterSkin(this.meshes, this.binds, this.bones, this.palette)
    : skin = {for (final b in bones) b: Matrix4.zero()},
      entries = [for (final m in meshes) ...m.palettes];
  final List<MeshBounds> meshes;
  final Map<String, Matrix4> binds;
  final List<String> bones, palette;
  final Map<String, Matrix4> skin;
  final List<PaletteSphere> entries;
  Matrix4? _lookup(String bone) => skin[bone];

  /// [_lookup] torn off once, for paletteBox each frame.
  late final Matrix4? Function(String) lookup = _lookup;
}

final _casterSkins = <String, _CasterSkin>{};
final _casterPosed = Matrix4.zero();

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
/// skinned agent every bone-palette sphere with vertices through its bone's
/// skinning (posed root-space joint × inverse bind), hidden meshes
/// included; else (or with no sphere resolving) the union of its meshes'
/// stored boxes; then the 8 corners through the agent's world × render
/// scale (formats/telltale/visual/shadows.md "View culling").
List<Vector3>? _casterCorners(
  SceneAgent a,
  Vector3 scale,
  List<MeshBounds> meshes,
  Map<String, Matrix4>? binds,
) {
  final world = Matrix4.fromFloat32List(a.world)..scaleByVector3(scale);
  if (world.determinant().abs() < 1e-12) return null;
  (Vector3, Vector3)? box;
  if (binds != null) {
    final c = _casterSkinFor(a.name, meshes, binds);
    final bones = c.bones;
    final posed = bones.isEmpty ? null : a.joints?.call(c.palette);
    if (posed != null) {
      final skin = c.skin;
      final p = _casterPosed;
      for (var k = 0; k < bones.length; k++) {
        p.setIdentity();
        for (var r = 0; r < 3; r++) {
          for (var col = 0; col < 4; col++) {
            p.setEntry(r, col, posed[k * 12 + r * 4 + col]);
          }
        }
        // p * bind, as Matrix4's `*` multiplies a copy of p.
        skin[bones[k]]!
          ..setFrom(p)
          ..multiply(binds[bones[k]]!);
      }
      box = paletteBox(c.entries, c.lookup);
    }
  }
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
  return exeCorners(box.$1, box.$2, world);
}

/// A set's occlusion draw as last made, with what made it.
final class _OcclusionMemo {
  _OcclusionMemo(
    this.draw,
    this.depth,
    this.role,
    this.info,
    this.atlas,
    this.gobo,
    this.prepass,
    this.width,
    this.height,
  );
  final DrawPlan draw;

  /// Its TtDepthParams, rewritten each frame and bound by [role].
  final Float32List depth;
  // alloc: once per memo
  late final Uint8List depthBytes = depth.buffer.asUint8List();
  final FrameRole role;
  final Uint8List info, prepass;
  final TextureRef? atlas, gobo;
  final int width, height;
}
