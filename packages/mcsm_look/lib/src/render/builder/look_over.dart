part of 'look_passes.dart';

// What a build-time mod's look draws over the opaque sets of a scene that it
// lights anew: the water, the panes of glass and the reflections of the smooth
// sets (mesh/mesh_sunlit_over.frag). The main pass ends after the opaque sets
// then. Copies of its colour and its depth follow, which these draws read, and
// a pass with them, the other blended sets and the particles.

/// What a set draws over the opaque scene, in the order of the program's KIND.
/// [behind] is the glass behind the nearest pane of a pixel.
enum _Over { water, glass, mirror, behind }

/// The copies of the frame's colour, with smaller mips for rough reflections,
/// and of its depth.
const _overBehind = 'over_behind', _overGround = 'over_ground';
const _overMips = 5;

/// The depth of the nearest pane of each pixel. The panes of a mesh draw in the
/// order of its file, which puts the inner panes of a booth over its front. Each
/// set of glass thus draws twice, the panes behind the nearest one and then that.
const _overPanes = 'over_panes', _overPanesDepth = 'over_panes_depth';

/// The light behind the glass in the sun's near map.
const _sunGlass = 'sun_glass', _sunGlassDepth = 'sun_glass_depth';
const _sunGlassTexture = TargetTexture(_sunGlass);

/// The metalness from which a see-through set is the front of a gem.
const _gemFrom = 0.25;

/// The opacity from which a set without alpha counts as solid.
const _solidFrom = 0.8;

/// The steps of a ray by [SurfaceLook.reflections].
const _overSteps = [0, 24, 48];

/// The block and the draws of a view with such sets.
final class _OverState {
  /// The block `SunlitView` of `bodies/sunlit_over.glsl`.
  final block = Float32List(4 * 7);
  late final bytes = block.buffer.asUint8List();
  static final role = FrameRole('S1 SunlitView');

  /// The textures of the sets whose opaque draws mirror.
  final mirrors = Expando<Map<String, TextureRef>>('mirrors');
  final draws = <DrawPlan>[];

  final sets = Expando<Map<String, TextureRef>>('over textures');
  final samplers = Expando<Map<int, SamplerState>>('over samplers');
  final twins = Expando<DrawPlan>('mirror twin');
  final depths = Expando<DrawPlan>('over depth');

  /// The panes of the frame for the pass of their depth, that draw of a set of
  /// glass and the one of its panes behind others.
  final panes = <DrawPlan>[];
  final paneDepths = Expando<DrawPlan>('pane depth');
  final behinds = Expando<DrawPlan>('panes behind');
  final glassSets = Expando<Map<String, TextureRef>>('glass textures');

  /// The blended draws that stand for the surface of the frame, water and sets
  /// of blocks that the game draws a little see-through. The haze and the air of
  /// the look end at them.
  final solid = Expando<bool>('solid');

  /// The sprite block of smoke and dust, with the light and the exposure that
  /// it was made for.
  Uint8List? dust;
  BakedSceneLight? dustOf;
  double dustExposure = 0, dustBright = 1;
  final glowing = Expando<bool>('glowing smoke');
  final dusts = HashMap<String, bool>();
  // alloc: as above
  final moved = HashMap<String, SurfaceValues?>();

  /// The seconds that the scene has run, for the waves.
  double time = 0;

  String tag = '';
  List<Attachment> colour = const [], ground = const [];
  List<List<Attachment>> behind = const [];
  List<Map<String, TextureRef>> from = const [];
  Map<String, TextureRef> ofDepth = const {};
  Attachment? depth;
  bool prepass = false;
  int width = 0, height = 0;
  TargetSpec? copy;
}

const _mirrorState = DrawState(
  cull: 'back',
  frontCounterClockwise: true,
  depthWrite: false,
  depthFunc: 'equal',
  blends: [Blend()],
);
const _mirrorStateDouble = DrawState(
  cull: 'none',
  frontCounterClockwise: true,
  depthWrite: false,
  depthFunc: 'equal',
  blends: [Blend()],
);

/// The solid ones among the blended sets write their depth after all of them, as
/// those behind may draw later.
const _depthState = DrawState(
  cull: 'none',
  frontCounterClockwise: true,
  depthFunc: 'lessEqual',
  blends: [Blend(writeMask: 0)],
);

/// The state in which the panes of a set with the cull mode [cull] write their
/// depth.
DrawState _paneState(String cull) => cull == 'none' ? _panesDouble : _panes;
const _panes = DrawState(
  cull: 'back',
  frontCounterClockwise: true,
  depthFunc: 'lessEqual',
  blends: [Blend()],
);
const _panesDouble = DrawState(
  cull: 'none',
  frontCounterClockwise: true,
  depthFunc: 'lessEqual',
  blends: [Blend()],
);
const _paneColours = [
  Attachment(_overPanes, clear: [1, 1, 1, 1]),
];
const _paneDepth = Attachment(_overPanesDepth, clearDepth: 1, clearStencil: 0);
const _glassMapColours = [
  Attachment(_sunGlass, clear: [1, 1, 1, 1]),
];
const _glassMapDepth = Attachment(
  _sunGlassDepth,
  clearDepth: 1,
  clearStencil: 0,
);

extension _TtOver on LookPasses {
  /// Starts a frame [step] seconds after the last one.
  void _beginOver(double step) {
    // A float holds the seconds of an hour finely enough for the waves.
    _over.time = (_over.time + step) % 3600;
  }

  /// What the look draws for a set with the base texture [diffuse] and the
  /// shipped blend [kind], or null for a set that it leaves in its shipped form.
  /// The table must name the water or the glass. Opaque water counts too, as
  /// most of it in these scenes is. The see-through front of a gem, which has a
  /// texture of a room in the material [tt], is a pane too.
  _Over? _overOf(TextureRef diffuse, DrawBlend kind, TtMaterial tt) {
    if (_sunlit == null || diffuse is! FileTexture) return null;
    if (kind != DrawBlend.opaque && kind != DrawBlend.blend) return null;
    final v = _sunlitState.surfaces!.valuesOfTexture(diffuse.stem);
    if (v == null || !v.listed || v.shipped || v.hidden) return null;
    if (v.water != null) return _Over.water;
    if (kind != DrawBlend.blend) return null;
    final gem = tt.environment != null && v.metalness >= _gemFrom;
    return v.glass != null || gem ? _Over.glass : null;
  }

  /// Whether a set of blocks that the game draws through the blended path is as
  /// good as solid. Its texture has no alpha and its agent hides nearly all that
  /// is behind it, such as the ground of the temple hub. The look then lights it
  /// with the blocks beside it.
  bool _isSolid(
    TextureRef diffuse,
    DrawBlend kind,
    TtMaterial tt,
    AgentLook look,
  ) =>
      _sunlit != null &&
      kind == DrawBlend.blend &&
      tt.alphaMode <= 0 &&
      look.renderDepthTest &&
      look.vertexAlpha >= _solidFrom &&
      _drawsSunlit(diffuse);

  /// Whether the particles of the atlas [texture] have no light of their own.
  bool _isDust(String? texture) =>
      texture != null &&
      (_over.dusts[texture] ??=
          _sunlitState.surfaces
              // alloc: once per atlas
              ?.valuesOfTexture(texture.split('.').first)
              ?.dust ??
          false);

  /// The surface of the particles of the atlas [texture] when the look moves
  /// them ([SurfaceValues.nearer]), else null.
  SurfaceValues? _movedParticles(String? texture) {
    if (texture == null || _sunlit == null) return null;
    final had = _over.moved[texture];
    if (had != null || _over.moved.containsKey(texture)) return had;
    // alloc: once per atlas
    final stem = texture.split('.').first;
    final v = _sunlitState.surfaces?.valuesOfTexture(stem);
    return _over.moved[texture] = v != null && v.nearer > 0 ? v : null;
  }

  /// Whether the puffs of [b] have a light of their own, as those that are nearly
  /// white in a dark scene. The game makes fire of smoke that way. In a bright
  /// scene such smoke is lit. The emitter keeps the answer of its first puffs.
  bool _glows(ParticleBucket b) {
    if (_over.dustBright >= 0.75 || b.count == 0) return false;
    // alloc: once per emitter
    return _over.glowing[b.key] ??= _brightest(b.vertices) >= 0.6;
  }

  // alloc-cold: once per emitter.
  static double _brightest(Uint8List vertices) {
    final d = ByteData.sublistView(vertices);
    var most = 0.0;
    for (var at = _colourAt; at + 12 <= d.lengthInBytes; at += _quadBytes) {
      for (var i = 0; i < 3; i++) {
        most = math.max(most, d.getFloat32(at + i * 4, Endian.little));
      }
    }
    return most;
  }

  /// The bytes of a puff's six vertices and the colour's place in the first.
  static const _quadBytes = 6 * 72, _colourAt = 40;

  /// The sprite block of smoke and dust in the light of the scene.
  Uint8List _dustSprite(double exposure) {
    final o = _over, light = _sunlit!.light;
    final had = o.dust;
    if (had != null &&
        identical(o.dustOf, light) &&
        o.dustExposure == exposure) {
      return had;
    }
    return _newDust(light, exposure);
  }

  // alloc-cold: a change of the scene's light or of the exposure.
  Uint8List _newDust(BakedSceneLight l, double exposure) {
    // The air around a puff has the light of the sky and a part of the sun's.
    final c = [
      for (var i = 0; i < 3; i++)
        0.4 * l.zenith[i] + 0.4 * l.horizon[i] + 0.2 * l.sun[i],
    ];
    final most = math.max(c[0], math.max(c[1], math.max(c[2], 1e-4)));
    final bright = math.pow(most, 1 / 2.2).clamp(0.3, 1).toDouble();
    _over
      ..dustOf = l
      ..dustBright = bright
      ..dustExposure = exposure;
    return _over.dust = frameSpriteBlock(
      [for (final v in c) bright * math.pow(v / most, 1 / 2.2), 1],
      premultiplied: true,
      scale: exposure,
    );
  }

  /// Whether the smooth texels of an opaque set with the base texture
  /// [diffuse] and the constants [params] mirror the scene. The mirror image
  /// takes the place of the plain sky, which a set without a light map, such as
  /// a sword in a hand, does not show. A metal door has a room of its own there.
  bool _mirrorsOver(TextureRef diffuse, Float32List params) {
    final room = params[SunlitMembers._aux] > 0.5;
    if (params[SunlitMembers._mode] <= 0.5 && !room) return false;
    final surfaces = _sunlitState.surfaces;
    if (surfaces == null || surfaces.reflections <= 0) return false;
    if (diffuse is! FileTexture || diffuse.stem.startsWith('sk')) return false;
    final v = surfaces.valuesOfTexture(diffuse.stem);
    if (v == null || v.shipped || v.emissive > 0) return false;
    final smooth = v.brightRoughness < v.darkRoughness
        ? v.brightRoughness
        : v.darkRoughness;
    // Stone is rougher. It has a sheen of the sky alone.
    return smooth < (v.metalness > 0.3 ? 0.7 : 0.4);
  }

  /// Whether the glass of the base texture [diffuse] colours the sunlight. A
  /// character's glass does not.
  bool _isPane(TextureRef diffuse, Object? palette) =>
      palette == null &&
      diffuse is FileTexture &&
      (_sunlitState.surfaces!.valuesOfTexture(diffuse.stem)?.glass?.shadow ??
              0) >
          0;

  /// Notes whether the blended [draw] stands for the surface of the frame. [mode]
  /// is the alpha mode of its material and [alpha] the opacity that the game
  /// gives its agent.
  void _noteSolid(DrawPlan draw, _Over? over, int mode, double alpha) {
    if (_sunlit == null) return;
    _over.solid[draw] = over == _Over.water || mode == 0 && alpha >= 0.5;
  }

  /// Adds the pane [draw] to [caster] for the map of the sun's glass.
  void _addPane(
    _ShadowAgent caster,
    AgentLook look,
    TtMaterial tt,
    _Prim prim,
    DrawPlan draw,
    Float32List params,
  ) => caster.panes.add(
    // alloc: as the sets of the shadow maps
    _ShadowSet(
      look,
      tt,
      '',
      prim.doubleSided,
      draw,
      params,
      caster: LookPrograms.sunGlass,
    ),
  );

  // alloc-cold: once per set and light.
  /// [shipped], a set's textures, with the ones of the program.
  Map<String, TextureRef> _overTextures(Map<String, TextureRef> shipped) =>
      _over.sets[shipped] ??= {
        ...shipped,
        for (var k = 0; k < _sunMaps.length; k++) _sunMaps[k]: _sunTextures[k],
        _lampShadows: _lampTexture,
        _overBehind: const TargetTexture(_overBehind, mips: _overMips),
        _overGround: const TargetTexture(_overGround),
      };

  // alloc-cold: once per set and light.
  /// The same with the depth of the nearest panes.
  Map<String, TextureRef> _glassTextures(Map<String, TextureRef> shipped) =>
      _over.glassSets[shipped] ??= {
        ..._overTextures(shipped),
        _overPanes: const TargetTexture(_overPanes),
      };

  // alloc-cold: once per set.
  Map<int, SamplerState> _overSamplers(Map<int, SamplerState> own) =>
      _over.samplers[own] ??= {...own, 5: linearClamp};

  // alloc-cold: a set draw's first frame with a reflection.
  /// The draw of the reflection over [d].
  DrawPlan _mirrorTwin(DrawPlan d, Map<String, TextureRef> shipped) => DrawPlan(
    label: '${d.label} mirror',
    vertex: d.vertex,
    pixel: LookPrograms.over(_Over.mirror.index),
    geometry: d.geometry,
    state: d.state.cull == 'none' ? _mirrorStateDouble : _mirrorState,
    viewport: d.viewport,
    vertexResources: d.vertexResources,
    pixelResources: StageResources(
      blocks: {...d.pixelResources.blocks, 'SunlitView': _OverState.role.block},
      textures: _overTextures(shipped),
      samplers: _overSamplers(d.pixelResources.samplers),
    ),
    stencilRef: d.stencilRef,
    constants: d.constants,
  );

  // alloc-cold: a set draw's first frame with glass.
  /// The draw of the panes of [d] that are behind others.
  DrawPlan _behindTwin(DrawPlan d) => DrawPlan(
    label: '${d.label} behind',
    vertex: d.vertex,
    pixel: LookPrograms.over(_Over.behind.index),
    geometry: d.geometry,
    state: d.state,
    viewport: d.viewport,
    vertexResources: d.vertexResources,
    pixelResources: d.pixelResources,
    stencilRef: d.stencilRef,
    constants: d.constants,
  );

  // alloc-cold: the first frame of a solid set or of a set of glass.
  /// The draw of the depth of [d] in the state [state].
  DrawPlan _depthTwin(DrawPlan d, [DrawState state = _depthState]) => DrawPlan(
    label: '${d.label} depth',
    vertex: d.vertex,
    pixel: LookPrograms.caster,
    geometry: d.geometry,
    state: state,
    viewport: d.viewport,
    vertexResources: d.vertexResources,
    pixelResources: StageResources(
      blocks: {'MaterialParams': d.pixelResources.blocks['MaterialParams']!},
      textures: {'diffuse_map': d.pixelResources.textures['diffuse_map']!},
      samplers: {0: d.pixelResources.samplers[0]!},
    ),
    stencilRef: d.stencilRef,
    constants: d.constants,
  );

  /// Adds the pass that draws the frame's panes into the map of the sun's glass
  /// for the near map of [lit].
  void _glassMapInto(
    List<PassPlan> passes,
    _SunMap map,
    List<_ShadowAgent> agents,
    Map<String, TargetSpec> targets, {
    required bool holds,
  }) {
    targets
      ..[_sunGlass] = _spec(_sunTexels, _sunTexels, 'R16G16B16A16_FLOAT')
      ..[_sunGlassDepth] = _spec(
        _sunTexels,
        _sunTexels,
        'D32_FLOAT_S8X24_UINT',
      );
    map.begin();
    var rests = holds;
    for (var ai = 0; ai < agents.length; ai++) {
      final panes = agents[ai].panes;
      for (var i = 0; i < panes.length; i++) {
        map.take(panes[i]);
        if (!agents[ai].rests) rests = false;
      }
    }
    if (!map.end(_slots.frame, holds: rests)) return;
    _drawCasters(map, map.casters, _TtShadowPlan._maxCasters, _sunTexels);
    passes.add(
      _pass(
        _sunGlass,
        _glassMapColours,
        _glassMapDepth,
        map.draws,
        onces: map.onces,
      ),
    );
  }

  /// The passes after the opaque ones of the main pass, or null when the frame
  /// shows no water, no glass and no set of [opaque] that mirrors. They draw the
  /// reflections, the blended sets [blended] and the particles [particles] over
  /// the scene's depth, that of the prepass with [prepass].
  List<PassPlan>? _overPasses(
    List<DrawPlan> opaque,
    List<(double, DrawPlan)> blended,
    List<DrawPlan> particles,
    MirroredCamera camera,
    bool prepass,
  ) {
    if (_sunlit == null) return null;
    final o = _over, draws = o.draws..clear();
    for (var i = 0; i < opaque.length; i++) {
      final d = opaque[i], textures = o.mirrors[d];
      if (textures != null) draws.add(o.twins[d] ??= _mirrorTwin(d, textures));
    }
    var any = draws.isNotEmpty;
    final glass = LookPrograms.over(_Over.glass.index);
    final panes = o.panes..clear();
    for (var i = 0; i < blended.length; i++) {
      final d = blended[i].$2;
      any = any || LookPrograms.isOver(d.pixel) || (o.solid[d] ?? false);
      if (d.pixel == glass) {
        panes.add(o.paneDepths[d] ??= _depthTwin(d, _paneState(d.state.cull)));
        draws.add(o.behinds[d] ??= _behindTwin(d));
      }
      draws.add(d);
    }
    if (!any) return null;
    draws.addAll(particles);
    for (var i = 0; i < blended.length; i++) {
      final d = blended[i].$2;
      if (o.solid[d] ?? false) draws.add(o.depths[d] ??= _depthTwin(d));
    }
    _fillOver(camera);
    if (o.tag != _tag || o.prepass != prepass || o.behind.isEmpty) {
      _nameOver(prepass);
    }
    if (o.width != width || o.height != height) _sizeOver();
    final all = _context.passes, at = all.length;
    _context
      ..target(_overBehind, o.copy!)
      ..target(_overGround, _spec(width, height, 'R32_FLOAT'));
    for (var mip = 0; mip < _overMips; mip++) {
      _context.screenOf(
        _overNames[mip],
        'post/screen.vert',
        'post/scene_copy.frag',
        colors: o.behind[mip],
        textures: o.from[mip],
        samplers: _overLinear,
      );
    }
    _context.screenOf(
      _overGround,
      'post/screen.vert',
      'post/scene_depth.frag',
      colors: o.ground,
      textures: o.ofDepth,
      samplers: const {},
    );
    // alloc: the display steps are made each frame
    final passes = all.sublist(at);
    all.length = at;
    if (panes.isNotEmpty) {
      _context
        ..target(_overPanes, _spec(width, height, 'R32_FLOAT'))
        ..target(_overPanesDepth, _spec(width, height, 'D32_FLOAT_S8X24_UINT'));
      passes.add(_pass(_overPanes, _paneColours, _paneDepth, panes));
    }
    return passes..add(_pass(_overPass, o.colour, o.depth, draws));
  }

  // alloc-cold: once per target tag.
  void _nameOver(bool prepass) {
    final hdr = _tex('hdr');
    final depth = _on(Attachment(prepass ? 'depth' : 'scene_depth'));
    _over
      ..tag = _tag
      ..prepass = prepass
      ..depth = depth
      ..colour = [Attachment(_n('hdr'))]
      ..ground = [
        const Attachment(_overGround, clear: [1, 1, 1, 1]),
      ]
      ..ofDepth = {'source': TargetTexture(depth.target)}
      ..behind = [
        for (var mip = 0; mip < _overMips; mip++)
          [
            Attachment(_overBehind, mip: mip, clear: const [0, 0, 0, 0]),
          ],
      ]
      ..from = [
        {'source': hdr},
        for (var mip = 1; mip < _overMips; mip++)
          {'source': TargetTexture(_overBehind, mip: mip - 1)},
      ];
  }

  // alloc-cold: a change of the view's size.
  void _sizeOver() => _over
    ..width = width
    ..height = height
    ..copy = TargetSpec(width, height, 'R11G11B10_FLOAT', mips: _overMips);

  /// Writes the block of the view.
  void _fillOver(MirroredCamera camera) {
    final o = _over, b = o.block, l = _sunlit!.light;
    final c = _screenCamera(camera.transform);
    final p = camera.position, f = camera.forward, u = camera.up;
    final x = 1 / c.p00, y = 1 / c.p11;
    _TtShadowPlan._put4(b, 0, p.x, p.y, -p.z, o.time);
    _TtShadowPlan._put4(
      b,
      4,
      c.right.x * x,
      c.right.y * x,
      -c.right.z * x,
      width.toDouble(),
    );
    _TtShadowPlan._put4(b, 8, u.x * y, u.y * y, -u.z * y, height.toDouble());
    final steps =
        _overSteps[(_sunlitState.surfaces?.reflections ?? 0).clamp(0, 2)];
    _TtShadowPlan._put4(b, 12, f.x, f.y, -f.z, steps.toDouble());
    _TtShadowPlan._put4(b, 16, c.near, c.far, l.waterDepth, l.causticSpeed);
    final w = l.water;
    _TtShadowPlan._put4(b, 20, w[0], w[1], w[2], l.caustics);
    _TtShadowPlan._put4(b, 24, l.causticCells, l.waterGlow, 0, 0);
    giveRole(
      _frameBlocks,
      _OverState.role,
      _slots.roleCopy(_OverState.role, o.bytes),
    );
  }
}

/// The float of a set's MaterialParams with the opacity of its agent.
final _opacityAt = _paramAt['lm']! * 4 + 2;

const _overPass = 'main_over';
const _overLinear = {0: linearClamp};
// alloc: once
final _overNames = [
  for (var mip = 0; mip < _overMips; mip++) '$_overBehind $mip',
];

/// The members of a set's MaterialParams that hold the values of its water or
/// its glass, in the places of [SunlitMembers], as `bodies/sunlit_over.glsl`
/// reads them.
abstract final class OverMembers {
  static int _bits(double value, int count) {
    final most = (1 << count) - 1;
    return (value.clamp(0, 1) * most).round();
  }

  /// Writes the water [v] into [params].
  static void writeWater(WaterValues v, Float32List params) => params
    ..[SunlitMembers.first] =
        (_bits(v.depth / 32, 8) |
                _bits(v.waves / 4, 8) << 8 |
                _bits(v.scale / 4, 7) << 16)
            .toDouble()
    ..[SunlitMembers.second] =
        (_bits(v.refraction, 8) |
                _bits(v.glitter / 16, 7) << 8 |
                _bits(v.roughness, 8) << 15)
            .toDouble()
    ..[SunlitMembers.third] =
        (_bits(v.texture, 8) |
                _bits(v.deep, 8) << 8 |
                (v.streams ? 1 << 16 : 0))
            .toDouble();

  /// Writes the reflectance of the pane [v] into [params]. A relit pane does
  /// not shift the scene behind it. Without [v] the set is the front of a gem,
  /// which a brightest texel below zero marks.
  static void writeGlass(GlassValues? v, Float32List params) => params
    ..[SunlitMembers.dark] = v?.reflectance ?? _gemReflectance
    ..[SunlitMembers.bright] = v == null ? -1 : 0;
  static const _gemReflectance = 0.12;
}
