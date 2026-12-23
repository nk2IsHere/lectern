part of 'look_passes.dart';

// The light of a build-time mod's look on the shown scene when its own light
// is baked into its textures (mesh/mesh_sunlit.frag). A sun in the direction
// of the scene's shadow light casts real shadows from two maps, one around
// the camera and one over the set.

/// The passes of the sun's maps and the targets of the same names.
const _sunMaps = ['sun_near', 'sun_far'];
const _sunDepths = ['sun_near_depth', 'sun_far_depth'];

/// The maps as textures. Their size is the same at every render scale, thus
/// their names have no tag.
const _sunTextures = [TargetTexture('sun_near'), TargetTexture('sun_far')];

/// The texels across a map and half of its reach across the light in units
/// of length. A block's texel covers 2.6 texels of the near map.
const _sunTexels = 2048;
const _sunReach = [24.0, 160.0];

/// The far map keeps its place while the camera moves inside of a step of this
/// many units.
const _sunStep = 16.0;

/// A kept map is drawn in this many frames after a change and again after so
/// many others. A plan that never reached the GPU thus leaves no old map for
/// long.
const _sunAgain = 3, _sunRests = 30;

/// Half of the reach along the light. What stands farther towards the sun,
/// such as painted mountains, casts nothing.
const _sunDepth = 160.0;

/// The light of a scene with its uniform block.
final class _Sunlit {
  _Sunlit(this.light);
  final BakedSceneLight light;
  final toward = Vector3(0, 1, 0);

  /// The pixel stage of the scene's sets.
  String get program =>
      light.around == null ? LookPrograms.sunlit : LookPrograms.sunlitBounce;

  /// The block `Sunlit` of `bodies/sunlit.glsl`.
  final block = Float32List(4 * 16);
  late final blockBytes = block.buffer.asUint8List();
  final role = FrameRole('S1 Sunlit');

  final maps = [for (final _ in _sunMaps) _SunMap()];
  final lamps = _Lamps();

  /// The rows of the maps for the look's air ([LookLight.sunMaps]).
  final rows = Float32List(28);
}

/// One map of the sun with its draws, kept from frame to frame.
final class _SunMap {
  final toNdc = Matrix4.zero();
  final eye = Vector3.zero();
  final draws = KeptList<DrawPlan>();
  final onces = KeptList<_DrawOnce>();

  /// The draws of the sets that the map holds, and the frames since they or
  /// its place changed.
  final sets = <DrawPlan>[];
  int age = 0;
  List<Attachment>? colors;
  Attachment? depth;
}

/// The look's surfaces with the light and the sky that they gave the shown
/// scene last.
final class _SunlitState {
  /// The far map that the target holds.
  static _SunMap? drawn;

  SurfaceLook? surfaces;
  String? scene;
  _Sunlit? light;
  SkyPaint? sky;
  Expando<Map<String, TextureRef>> textures = Expando('sunlit textures');
  final samplers = Expando<Map<int, SamplerState>>('sunlit samplers');
  final ranges = <String, BrightnessRange?>{};

  /// The lamps of a primitive that glows by its name.
  final places = <(String, double?), Float32List>{};

  /// The seconds since the last frame and the camera of this one.
  double step = 0;
  CameraState? camera;
}

/// The colour targets and the textures of the pass that turns the scene into
/// linear light, and a scratch of three numbers.
final _linearColors = <String, List<Attachment>>{};
final _linearTextures = <String, TextureRef>{};
final _three = Float64List(3);
const _linearState = DrawState(
  cull: 'none',
  depthTest: false,
  depthWrite: false,
  depthFunc: 'always',
  topology: 'triangleStrip',
  blends: [Blend(), Blend()],
);

Float64List _telltale(double x, double y, double z) => _three
  ..[0] = x
  ..[1] = y
  ..[2] = z;

extension _TtSunlit on LookPasses {
  /// The look's light on the shown scene, or null when the look has none for
  /// it. Other surfaces or another light than the last frame's make every
  /// draw anew.
  _Sunlit? _takeSunlit(LookFrame frame) {
    final s = _sunlitState, surfaces = look?.passes.surfaces;
    if (!identical(surfaces, s.surfaces) || shown != s.scene) {
      _newSunlit(surfaces);
    }
    final lit = s.light;
    if (lit == null) return null;
    if (lit.light.toward case final t?) {
      lit.toward.setValues(t[0], t[1], t[2]);
    } else {
      final lights = frame.lights;
      var found = false;
      for (var i = 0; i < lights.length && !found; i++) {
        final l = lights[i];
        if (l.type != 3 || !l.on) continue;
        lit.toward.setValues(-l.direction.x, -l.direction.y, -l.direction.z);
        found = true;
      }
    }
    lit.toward.normalize();
    return lit;
  }

  // alloc-cold: a change of the look's surfaces or of the shown scene.
  void _newSunlit(SurfaceLook? surfaces) {
    final s = _sunlitState;
    final name = LookInputs.nameOf(shown);
    final light = surfaces?.bakedLightOf(name);
    final sky = surfaces?.skyOf(name, displayValues: true);
    if (!identical(surfaces, s.surfaces) ||
        light != null ||
        s.light != null ||
        sky != null ||
        s.sky != null) {
      _agentMemos.clear();
      _constants.clear();
    }
    s
      ..surfaces = surfaces
      ..scene = shown
      ..textures = Expando('sunlit textures')
      ..light = light == null ? null : _Sunlit(light)
      ..sky = sky;
    _domeParams.clear();
    _skyLeft = false;
  }

  /// Whether the look lights an opaque set with the base texture [diffuse] in
  /// the view being built.
  bool _drawsSunlit(TextureRef diffuse) {
    if (_sunlit == null || diffuse is! FileTexture) return false;
    final v = _sunlitState.surfaces!.valuesOfTexture(diffuse.stem);
    return v != null && !v.shipped;
  }

  // alloc-cold: once per set and target tag.
  /// [shipped], a set's textures, with the sun's maps.
  Map<String, TextureRef> _sunlitTextures(Map<String, TextureRef> shipped) =>
      _sunlitState.textures[shipped] ??= {
        ...shipped,
        for (var k = 0; k < _sunMaps.length; k++) _sunMaps[k]: _sunTextures[k],
        _lampShadows: _lampTexture,
        _sunGlass: _sunGlassTexture,
        if (_sunlit?.light.around case final a?) ...{
          'giProbes': a.probes,
          'giIrradiance': a.irradiance,
          'giDistance': a.distance,
          'giCells': a.cells,
          'giSides': a.sides,
          'giSidesLamps': a.sidesLamps,
        },
      };

  // alloc-cold: once per set and light.
  /// [own], a set's samplers, with that of the light of the surroundings.
  Map<int, SamplerState> _sunlitSamplers(Map<int, SamplerState> own) =>
      _sunlit?.light.around == null
      ? own
      : _sunlitState.samplers[own] ??= {...own, 13: linearClamp};

  /// Gives the look the sun of [lit] in the list of lamps, before the main pass
  /// draws. The glowing blocks light the cells by themselves.
  void _sunlitSources(_Sunlit lit, LookInputs f) {
    final l = f.light, to = l.sources, s = lit.toward, c = lit.light.sun;
    for (var i = 0; i < LookLight.lampFloats; i++) {
      to[i] = 0;
    }
    to
      ..[4] = c[0]
      ..[5] = c[1]
      ..[6] = c[2]
      ..[8] = -s.x
      ..[9] = -s.y
      ..[10] = -s.z
      ..[11] = LookLamp.sun.toDouble();
    l.lampCount = 1;
  }

  // alloc-cold: a set's constants made anew.
  /// Gives the fog the colour of the look's sky. Writes the values that the
  /// look's table gives the base texture [diffuse] into the members of [base]
  /// that the shipped programs leave out, as whole numbers below 2^24.
  void _putSurface(
    Float32List base,
    TextureRef diffuse,
    String mesh,
    _Over? over,
  ) {
    if (_sunlitState.sky case final sky?) {
      sky.tintFog(Float32List.sublistView(base, _fogAt, _fogAt + 3));
    }
    if (_sunlitState.light case final l?) {
      base[_fogAt + 3] *= l.light.mistShare;
    }
    if (diffuse is! FileTexture) return;
    final name = diffuse.stem;
    final v = _sunlitState.surfaces?.valuesOfTexture(name);
    if (v == null) return;
    if (_sunlitState.sky != null) {
      final part = _skyPart(name, mesh);
      if (part != SkyPart.none) {
        base[_skyPartAt] = part.index.toDouble();
        return;
      }
    }
    if (_sunlitState.light == null) return;
    final range = v.mixed
        ? null
        : _sunlitState.ranges.putIfAbsent(name, () {
            final f = sliceGameFile(slice, 'textures/$name.ktx2');
            return f == null ? null : brightnessRange(f.bytes());
          });
    SunlitMembers.write(
      v,
      base,
      range: range,
      character: name.startsWith('sk'),
    );
    if (over == _Over.water) OverMembers.writeWater(v.water!, base);
    if (over == _Over.glass) OverMembers.writeGlass(v.glass!, base);
  }

  /// The passes of the sun's maps, which hold every opaque set of [agents],
  /// also those out of the view. Writes the frame's block of the light.
  List<PassPlan> _sunPasses(
    List<_ShadowAgent> agents,
    LookFrame frame,
    MirroredCamera camera,
    Map<String, TargetSpec> targets,
  ) {
    final lit = _sunlit;
    if (lit == null) return const [];
    final b = lit.block, l = lit.light, s = lit.toward;
    _TtShadowPlan._put4(b, 0, s.x, s.y, s.z, l.cells);
    _TtShadowPlan._put4(b, 4, l.sun[0], l.sun[1], l.sun[2], l.highlights);
    _TtShadowPlan._put4(b, 8, l.zenith[0], l.zenith[1], l.zenith[2], l.sky);
    _TtShadowPlan._put4(
      b,
      12,
      l.horizon[0],
      l.horizon[1],
      l.horizon[2],
      l.relief,
    );
    _TtShadowPlan._put4(
      b,
      16,
      l.ground[0],
      l.ground[1],
      l.ground[2],
      l.through,
    );
    _TtShadowPlan._put4(b, 20, l.shade, l.bounce, l.lamps, l.faces);
    _TtShadowPlan._put4(
      b,
      48,
      _sunTexels.toDouble(),
      2 * _sunReach[0] / _sunTexels,
      2 * _sunReach[1] / _sunTexels,
      l.most,
    );
    _TtShadowPlan._put4(
      b,
      52,
      l.leafDepth,
      2 * _sunDepth,
      l.skinShade,
      l.skinLevels,
    );
    _TtShadowPlan._put4(b, 56, l.skinTint, l.faceBlocks, l.warmth, l.lampHue);
    _TtShadowPlan._put4(b, 60, l.rig, l.mist, l.rich, l.ownHue);
    // alloc: the display steps are made each frame
    final passes = <PassPlan>[];
    for (var k = 0; k < _sunMaps.length; k++) {
      final moved = _fitSun(lit, k, camera);
      targets
        ..[_sunMaps[k]] = _spec(_sunTexels, _sunTexels, 'R32_FLOAT')
        ..[_sunDepths[k]] = _spec(
          _sunTexels,
          _sunTexels,
          'D32_FLOAT_S8X24_UINT',
        );
      if (k == 1 && _holdsSun(lit.maps[k], agents, moved)) continue;
      passes.add(_sunPass(lit, k, agents));
    }
    _glassMapInto(passes, lit, agents, targets);
    _takeLamps(lit, frame, camera);
    _lampPassesInto(passes, lit, agents, targets);
    final bytes = _slots.roleCopy(lit.role, lit.blockBytes);
    giveRole(_frameBlocks, lit.role, bytes);
    return passes;
  }

  /// Whether the target still holds [map], the far one, whose place [moved].
  /// It holds what stands still. What moves far away casts nothing, as the
  /// map would be new in every frame.
  bool _holdsSun(_SunMap map, List<_ShadowAgent> agents, bool moved) {
    final sets = map.sets;
    var n = 0, same = !moved && identical(_SunlitState.drawn, map);
    for (var ai = 0; ai < agents.length; ai++) {
      final a = agents[ai];
      if (!a.rests) continue;
      for (var si = 0; si < a.sets.length; si++) {
        final set = a.sets[si];
        if (set.hull || !_castsSun(set)) continue;
        if (n == sets.length) {
          // alloc: a set more than before
          sets.add(set.draw);
          same = false;
        } else if (!identical(sets[n], set.draw)) {
          if (!_sameShape(sets[n], set.draw)) same = false;
          sets[n] = set.draw;
        }
        n++;
      }
    }
    if (n != sets.length) {
      sets.length = n;
      same = false;
    }
    _SunlitState.drawn = map;
    map.age = same && map.age < _sunRests ? map.age + 1 : 0;
    return map.age >= _sunAgain && !LookPasses.wholePlans;
  }

  /// Whether [a] and [b] draw the same triangles of the same thing. Water has
  /// a new draw for each step of its texture.
  static bool _sameShape(DrawPlan a, DrawPlan b) {
    final g = a.geometry, h = b.geometry;
    return a.label == b.label &&
        g is DrawMeshGeometry &&
        h is DrawMeshGeometry &&
        g.mesh == h.mesh &&
        g.firstIndex == h.firstIndex &&
        g.indexCount == h.indexCount;
  }

  /// Places map [k] before the camera on whole texels, which keeps the
  /// shadows still while the camera moves, and writes its rows. Returns
  /// whether it moved.
  bool _fitSun(_Sunlit lit, int k, MirroredCamera camera) {
    final s = lit.toward, half = _sunReach[k];
    // Across the light, level first.
    final map = lit.maps[k], across = map.eye..setValues(s.z, 0, -s.x);
    if (across.length2 < 1e-8) {
      across.setValues(1, 0, 0);
    } else {
      across.normalize();
    }
    final rx = across.x, rz = across.z;
    final ux = s.y * rz, uy = s.z * rx - s.x * rz, uz = -s.y * rx;
    // The camera is in the mirrored frame.
    final p = camera.position, f = camera.forward, ahead = half * 0.7;
    var cx = p.x + f.x * ahead,
        cy = p.y + f.y * ahead,
        cz = -(p.z + f.z * ahead);
    if (k == 1) {
      cx = (cx / _sunStep).roundToDouble() * _sunStep;
      cy = (cy / _sunStep).roundToDouble() * _sunStep;
      cz = (cz / _sunStep).roundToDouble() * _sunStep;
    }
    final texel = 2 * half / _sunTexels;
    final cr = ((cx * rx + cz * rz) / texel).roundToDouble() * texel;
    final cu = ((cx * ux + cy * uy + cz * uz) / texel).roundToDouble() * texel;
    final cs = cx * s.x + cy * s.y + cz * s.z;
    const n = _sunTexels / 2;
    final b = lit.block, at = (6 + 3 * k) * 4;
    final g = n / half;
    _TtShadowPlan._put4(b, at, rx * g, 0, rz * g, n - cr * g);
    _TtShadowPlan._put4(b, at + 4, -ux * g, -uy * g, -uz * g, n + cu * g);
    const d = 1 / (2 * _sunDepth);
    _TtShadowPlan._put4(
      b,
      at + 8,
      -s.x * d,
      -s.y * d,
      -s.z * d,
      (cs + _sunDepth) * d,
    );
    map.eye.setValues(cx, cy, -cz);
    final m = map.toNdc.storage, x = m[12], y = m[13], z = m[14], r = m[0];
    // The clip space of a mirrored place, by columns.
    map.toNdc.setValues(
      rx / half,
      ux / half,
      -s.x * d,
      0, //
      0,
      uy / half,
      -s.y * d,
      0,
      -rz / half,
      -uz / half,
      s.z * d,
      0,
      -cr / half,
      -cu / half,
      (cs + _sunDepth) * d,
      1,
    );
    return x != m[12] || y != m[13] || z != m[14] || r != m[0];
  }

  RenderPassPlan _sunPass(_Sunlit lit, int k, List<_ShadowAgent> agents) {
    final name = _sunMaps[k], map = lit.maps[k];
    map.draws.clear();
    map.onces.clear();
    for (var ai = 0; ai < agents.length; ai++) {
      final sets = agents[ai].sets;
      if (k == 1 && !agents[ai].rests) continue;
      for (var si = 0; si < sets.length; si++) {
        final set = sets[si];
        if (set.hull || !_castsSun(set)) continue;
        final m = _casterDraw(
          set,
          _TtShadowPlan._maxCasters + k,
          0,
          0,
          map.toNdc,
          map.eye,
          size: _sunTexels,
        );
        map.draws.add(m.draw!);
        map.onces.add(m.once = _onceKept(m.draw!, m.once));
      }
    }
    if (map.colors == null) _sunTargets(map, k);
    return _pass(name, map.colors!, map.depth, map.draws, onces: map.onces);
  }

  // alloc-cold: once per light and map.
  void _sunTargets(_SunMap map, int k) => map
    ..colors = [
      Attachment(_sunMaps[k], clear: const [1, 1, 1, 1]),
    ]
    ..depth = Attachment(_sunDepths[k], clearDepth: 1, clearStencil: 0);

  /// Gives the look the scene in linear light with its depth and the camera, for
  /// its haze and its air.
  void _linearInputs(LookInputs f, MirroredCamera camera, bool prepass) {
    final linear = _n('scene_linear'), depth = _n('scene_reversed');
    _context
      ..target(linear, _spec(width, height, 'R16G16B16A16_FLOAT'))
      ..target(depth, _spec(width, height, 'R32_FLOAT'))
      ..screenOf(
        linear,
        'post/screen.vert',
        LookPrograms.sceneLinear,
        colors: _linearColors[linear] ?? _linearColorsOf(linear, depth),
        textures: _linearTextures
          ..['source'] = _tex('hdr')
          ..['depth'] = _tex(prepass ? 'depth' : 'scene_depth'),
        samplers: const {},
        state: _linearState,
      );
    f
      ..displayValues = false
      // The camera's exposure is a factor of the display values.
      ..exposureStops *= 2.2
      ..[FrameInput.sceneColour] = _tex('scene_linear')
      ..[FrameInput.depth] = _tex('scene_reversed');
    final c = _screenCamera(camera.transform), v = f.view;
    final r = camera.forward;
    v
      ..position.setAll(
        0,
        _telltale(camera.position.x, camera.position.y, -camera.position.z),
      )
      ..right.setAll(0, _telltale(c.right.x, c.right.y, -c.right.z))
      ..forward.setAll(0, _telltale(r.x, r.y, -r.z))
      ..tanX = 1 / c.p00
      ..tanY = 1 / c.p11
      ..near = c.near
      ..far = c.far;
    final u = camera.up;
    v.up.setAll(0, _telltale(u.x, u.y, -u.z));
  }

  /// Gives the look the light of [lit] with its maps.
  void _sunlitInputs(_Sunlit lit, LookInputs f) {
    f
      ..[FrameInput.sunNear] = _sunTextures[0]
      ..[FrameInput.sunFar] = _sunTextures[1]
      ..[FrameInput.lampShadows] = _lampTexture;
    final l = f.light, b = lit.light, rows = lit.rows;
    rows.setRange(0, 24, lit.block, 24);
    rows.setRange(24, 28, lit.block, 48);
    l
      ..sunMaps = rows
      ..lamps = lit.lamps.role.block
      ..cascades = _sunMaps.length;
    final s = lit.toward;
    l.keyDirection.setAll(0, _telltale(s.x, s.y, s.z));
    l.disc.setAll(0, l.keyDirection);
    for (var i = 0; i < 3; i++) {
      l.keyColour[i] = b.sun[i];
      l.ambient[i] = 0.5 * (b.zenith[i] + b.horizon[i]);
    }
  }

  // alloc-cold: once per target tag.
  List<Attachment> _linearColorsOf(String linear, String depth) =>
      _linearColors[linear] = [
        PostDraws.cleared(linear),
        PostDraws.cleared(depth),
      ];

  /// A set that keeps its shipped light, such as the sky, casts nothing.
  bool _castsSun(_ShadowSet set) =>
      set.draw.pixel == LookPrograms.sunlit ||
      set.draw.pixel == LookPrograms.sunlitBounce;
}

/// The members of a set's MaterialParams that hold the values of a look, as
/// `bodies/sunlit.glsl` reads them. The shipped programs leave them out and
/// the lighting of an object, whose rows are written later, does too. A
/// number packs its values from the lowest bit up and stays below 2^24, which
/// a float holds exactly.
abstract final class SunlitMembers {
  /// The floats of the block for the two numbers, the range of the texture's
  /// brightness and the relief with the mark of a character and the share of
  /// the lamps' light.
  static final int first = _paramAt['fog_params']! * 4 + 2,
      second = first + 1,
      dark = _paramAt['aux']! * 4 + 3,
      bright = _paramAt['spec_color']! * 4 + 3,
      third = _paramAt['diffuse_color']! * 4 + 3;

  /// Writes [v] and the texture's [range] into [params].
  static void write(
    SurfaceValues v,
    Float32List params, {
    BrightnessRange? range,
    bool character = false,
  }) {
    int bits(double value, int count) {
      final most = (1 << count) - 1;
      return (value.clamp(0, 1) * most).round();
    }

    params
      ..[first] =
          (bits(v.brightRoughness, 8) |
                  bits(v.darkRoughness, 8) << 8 |
                  bits(v.metalness, 7) << 16)
              .toDouble()
      ..[second] =
          (bits(v.subsurface, 7) |
                  bits(v.emissive / SurfaceValues.mostEmissive, 8) << 7 |
                  bits(v.emissiveFrom, 5) << 15)
              .toDouble()
      ..[dark] = range?.dark ?? 0
      ..[bright] = range?.bright ?? 0
      ..[third] =
          (bits(v.relief, 5) | (character ? 32 : 0) | bits(v.lamplight, 4) << 6)
              .toDouble();
  }
}
