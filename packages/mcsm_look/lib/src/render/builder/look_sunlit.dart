part of 'look_passes.dart';

// The light of a build-time mod's look on the shown scene when its own light
// is baked into its textures (mesh/mesh_sunlit.frag). A sun in the direction
// of the scene's shadow light casts real shadows from two maps, one around
// the camera and one over the set.

/// The passes of the sun's maps and the targets of the same names.
const _sunMaps = ['sun_near', 'sun_far'];
const _sunDepths = ['sun_near_depth', 'sun_far_depth'];

/// The pass of the second layer of the near map, which holds what moves. The
/// first one holds what stands still and stays from frame to frame.
const _sunMoves = 'sun_moves';
const _nearLayers = 2;

/// The maps as textures. Their size is the same at every render scale, thus
/// their names have no tag.
const _sunTextures = [
  TargetTexture('sun_near', layers: _nearLayers),
  TargetTexture('sun_far'),
];

/// The texels across a map and half of its reach across the light in units
/// of length. A block's texel covers 2.6 texels of the near map.
const _sunTexels = 2048;
const _sunReach = [24.0, 160.0];

/// A map keeps its place while the camera moves inside of a step of this many
/// units.
const _sunSteps = [2.0, 16.0];

/// The sizes of the maps and of the depth beside each.
const _sunSpecs = [
  TargetSpec(_sunTexels, _sunTexels, 'R32_FLOAT', layers: _nearLayers),
  TargetSpec(_sunTexels, _sunTexels, 'R32_FLOAT'),
];
const _sunDepthSpec = TargetSpec(
  _sunTexels,
  _sunTexels,
  'D32_FLOAT_S8X24_UINT',
);

/// A kept map is drawn in this many frames after a change, once more in one of
/// the [_sunSpread] frames after those and then once in [_sunRests]. A plan that
/// never reached the GPU thus leaves no old map for long. A cut changes all maps
/// at once, thus their later draws are in different frames.
const _sunAgain = 2, _sunSpread = 8, _sunRests = 128;

/// Half of the reach along the light. What stands farther towards the sun,
/// such as painted mountains, casts nothing.
const _sunDepth = 160.0;

/// The light of a scene with its uniform block.
final class _Sunlit {
  _Sunlit(this.light);
  final BakedSceneLight light;
  final toward = Vector3(0, 1, 0);

  /// The pixel stage of a set with the constants [params].
  String programOf(Float32List params) => LookPrograms.sunlit(
    SunlitMembers.formOf(params),
    bounce: light.around != null,
  );

  /// The block `Sunlit` of `bodies/sunlit.glsl` and the first rows of its key
  /// light and of the shares of that light's shadow.
  final block = Float32List(4 * 21);
  static const keyRow = 16, castRow = 19;
  late final blockBytes = block.buffer.asUint8List();
  final role = FrameRole('S1 Sunlit');

  final maps = [_SunMap(_sunRests - 2), _SunMap(_sunRests - 1)];

  /// The second layer of the near map and the panes in its place.
  late final moves = _SunMap(_sunRests - 3, maps[0]);
  late final panes = _SunMap(_sunRests - 4, maps[0]);
  final casters = _SunCasters();
  final lamps = _Lamps();
  final key = _KeyShadow();

  /// The rows of the maps for the look's air ([LookLight.sunMaps]).
  final rows = Float32List(28);
}

/// The look's surfaces with the light and the sky that they gave the shown
/// scene last.
final class _SunlitState {
  /// The light whose maps the targets hold and the frame that had them last.
  static _Sunlit? drawn;
  static int drawnFrame = -2;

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

/// A scratch of three numbers.
final _three = Float64List(3);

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
    final to = lit.light.toward, side = lit.toward;
    if (to != null) side.setValues(to[0], to[1], to[2]);
    if (to == null || lit.light.sideOfScene) {
      final lights = frame.lights;
      for (var i = 0; i < lights.length; i++) {
        final l = lights[i];
        if (l.type != 3 || !l.on) continue;
        final from = l.direction;
        if (to == null) {
          side.setValues(-from.x, -from.y, -from.z);
          break;
        }
        // The way along the ground is as long as that of the mood's sun.
        final high = side.y;
        side.y = 0;
        final wide = side.length;
        side.setValues(-from.x, 0, -from.z);
        if (side.length > 1e-3) {
          side
            ..normalize()
            ..scale(wide)
            ..y = high;
        } else {
          side.setValues(to[0], to[1], to[2]);
        }
        break;
      }
    }
    side.normalize();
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
    _discGone = false;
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
        _keyMap: _keyTexture,
        _viewOpen: _sunlit!.light.occlusion > 0
            ? _tex(_viewOpen)
            : LookPasses._white,
        if (_sunlit?.light.around case final a?) ...{
          'giProbes': a.probes,
          'giIrradiance': a.irradiance,
          'giDistance': a.distance,
          'giCells': a.cells,
          'giSides': a.sides,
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
    if (over == _Over.glass) OverMembers.writeGlass(v.glass, base);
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
    _TtShadowPlan._put4(
      b,
      0,
      s.x,
      s.y,
      s.z,
      packCells(l.cells, l.lampCells, l.lampStep),
    );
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
      2 * _sunDepth + (l.unlit < 0.99 ? l.unlit : 0.99),
      l.skinShade,
      l.skinLevels,
    );
    _TtShadowPlan._put4(b, 56, l.skinTint, l.faceBlocks, l.warmth, l.lampHue);
    _TtShadowPlan._put4(b, 60, l.rig, l.mist, l.rich, l.ownHue);
    _TtShadowPlan._put4(b, 80, l.faceShade, 0, 0, 0);
    final planes = lit.lamps.planes;
    _viewPlanes(planes);
    final casters = lit.casters..gather(agents, planes, s);
    // alloc: the display steps are made each frame
    final passes = <PassPlan>[];
    // A frame without these passes may have given their targets away.
    final now = _slots.frame;
    final held =
        identical(_SunlitState.drawn, lit) &&
        now == _SunlitState.drawnFrame + 1;
    _SunlitState.drawn = lit;
    _SunlitState.drawnFrame = now;
    if (!held) lit.lamps.drawn.fillRange(0, _mostLampShadows, null);
    var nearHeld = held;
    for (var k = 0; k < _sunMaps.length; k++) {
      final map = lit.maps[k];
      final moved = _fitLight(
        lit.toward,
        map,
        _sunReach[k],
        _sunSteps[k],
        b,
        (6 + 3 * k) * 4,
        camera,
      );
      targets
        ..[_sunMaps[k]] = _sunSpecs[k]
        ..[_sunDepths[k]] = _sunDepthSpec;
      final holds = held && !moved;
      if (k == 0) nearHeld = holds;
      _listSun(map, casters, k, still: true);
      if (map.end(now, holds: holds)) {
        passes.add(_sunPass(_sunMaps[k], map, k, 0));
      }
    }
    final moves = lit.moves;
    _listSun(moves, casters, 0, still: false);
    if (moves.end(now, holds: nearHeld && moves.casters.isEmpty)) {
      passes.add(_sunPass(_sunMoves, moves, 0, 1));
    }
    _glassMapInto(passes, lit.panes, agents, targets, holds: nearHeld);
    if (_keyPass(lit, frame, camera, targets) case final key?) passes.add(key);
    _takeLamps(lit, frame, camera);
    _lampPassesInto(passes, lit, targets);
    final bytes = _slots.roleCopy(lit.role, lit.blockBytes);
    giveRole(_frameBlocks, lit.role, bytes);
    return passes;
  }

  /// Lists the sets of [from] for the map [map], which has the place of the map
  /// [k]. It holds the ones that stand [still] or the others. What rests outside
  /// of its square casts nothing into it. A pose can lie far from the sphere of
  /// its set, thus what moves is always listed as long as its shadow falls into
  /// the view. Of what moves far away only the large parts of a place and of a
  /// giant cast a shadow, as the far map is new in every frame with them.
  void _listSun(_SunMap map, _SunCasters from, int k, {required bool still}) {
    map.begin();
    final m = map.toNdc.storage, sets = from.sets, s = from.spheres;
    for (var i = 0; i < sets.length; i++) {
      final at = 4 * i, rests = from.rests[i];
      if (rests == _SunCasters.away) continue;
      final giant = rests == _SunCasters.giant;
      final slides = giant || rests == _SunCasters.slides;
      final far = still && k > 0 && slides;
      if (!far && (rests == _SunCasters.still) != still) continue;
      if (rests == 0 ||
          giant ||
          slides && !far ||
          _SunCasters.isIn(m, s, at, s[at + 3] / _sunReach[k])) {
        map.take(sets[i], moves: slides);
      }
    }
  }

  /// Places [map] of the light in the direction [s] before the camera on whole
  /// texels, which keeps the shadows still while the camera moves. The map
  /// reaches [half] to each side and moves by steps of [step] units, or by its
  /// texels with 0. Writes its rows into [b] from the float [at] on. Returns
  /// whether it moved.
  bool _fitLight(
    Vector3 s,
    _SunMap map,
    double half,
    double step,
    Float32List b,
    int at,
    MirroredCamera camera,
  ) {
    // Across the light, level first.
    final across = map.eye..setValues(s.z, 0, -s.x);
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
    if (step > 0) {
      cx = (cx / step).roundToDouble() * step;
      cy = (cy / step).roundToDouble() * step;
      cz = (cz / step).roundToDouble() * step;
    }
    final texel = 2 * half / _sunTexels;
    final cr = ((cx * rx + cz * rz) / texel).roundToDouble() * texel;
    final cu = ((cx * ux + cy * uy + cz * uz) / texel).roundToDouble() * texel;
    final cs = cx * s.x + cy * s.y + cz * s.z;
    const n = _sunTexels / 2;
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

  /// The pass [name] that draws [map] into the layer [layer] of the map [k].
  RenderPassPlan _sunPass(String name, _SunMap map, int k, int layer) {
    _drawCasters(map, map.casters, _TtShadowPlan._maxCasters + k, _sunTexels);
    if (map.colors == null) _sunTargets(map, k, layer);
    return _pass(name, map.colors!, map.depth, map.draws, onces: map.onces);
  }

  // alloc-cold: once per light and map.
  void _sunTargets(_SunMap map, int k, int layer) => map
    ..colors = [
      Attachment(_sunMaps[k], layer: layer, clear: const [1, 1, 1, 1]),
    ]
    ..depth = Attachment(_sunDepths[k], clearDepth: 1, clearStencil: 0);

  /// Gives the look the camera for its haze and its air.
  void _viewInputs(LookInputs f, MirroredCamera camera) {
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
      ..[FrameInput.glassShadow] = _sunGlassTexture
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
}

/// The forms of `mesh/mesh_sunlit.frag`, in the order of its FORM. A block, a
/// plant and a character without any more than the base texture and its light
/// have a shorter program than [any].
enum SunlitForm { any, block, plant, person }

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

  static final int _mode = _paramAt['mode']! * 4,
      _aux = _paramAt['aux']! * 4,
      _detail = _paramAt['detail_move']! * 4 + 3;

  /// The emission from which a set outshines its own shadow in the sun.
  static const _brightFrom = 2.0;

  /// Whether the set with the constants [params] glows that brightly. Lamps of
  /// blocks in a roof glow less and keep the sun out.
  static bool outshines(Float32List params) =>
      (params[second].toInt() >> 7 & 255) / 255 * SurfaceValues.mostEmissive >=
      _brightFrom - 0.02;

  /// The least light through a surface that makes it a plant.
  static const _plantFrom = 0.3;

  /// The form of the program for a set with the constants [params]. The tests
  /// are those of the program.
  static SunlitForm formOf(Float32List params) {
    final b = params[second].toInt();
    if (b >> 7 & 255 != 0 || params[_aux] > 0.5 || params[_detail] > 0.5) {
      return SunlitForm.any;
    }
    final plant = (b & 127) / 127 > _plantFrom;
    if (params[third].toInt() & 32 != 0) {
      return params[_mode] > 0.5 || plant ? SunlitForm.any : SunlitForm.person;
    }
    // Its light per pixel, which a character has at times.
    if (params[_mode + 1] > 0.5) return SunlitForm.any;
    return plant ? SunlitForm.plant : SunlitForm.block;
  }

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
