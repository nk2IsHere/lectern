part of 'look_passes.dart';

// The light of glowing blocks on a scene that a build-time mod's look lights
// anew (bodies/sunlit_lamps.glsl). These scenes have no light list of the
// exe. A tile of the screen names the lamps that reach it.

/// The most lamps of a frame, one bit each in a tile's word, and the tiles.
const _mostLamps = 32, _lampColumns = 16, _lampRows = 9;

/// The most lamps with a shadow, the faces of the cube around each and the
/// texels across a face. Each face has a map for what stands still and one for
/// what moves, whose layers come after all of the first ones.
const _mostLampShadows = 8, _lampFaces = 6, _lampTexels = 512;
const _stillLayers = _mostLampShadows * _lampFaces;
const _lampLayers = 2 * _stillLayers;
const _lampShadows = 'lamp_shadows', _lampDepth = 'lamp_shadows_depth';
const _lampTexture = TargetTexture(_lampShadows, layers: _lampLayers);

/// The passes of the faces, which the pulled layout knows by their prefix.
final _lampPasses = [for (var k = 0; k < _lampLayers; k++) 'lamps $k'];

/// The distance from a light that the scene places within which a glowing
/// block does not light characters. The scene's light stands for it there.
const _lampPlaced = 2.5;

/// The largest reach of a placed light that stands for a lamp.
const _lampPlacedReach = 40.0;

/// Two lamps closer than this are one, such as a lamp and the card of its
/// glow.
const _lampApart = 0.5;

/// Lamps of one kind over each other within this distance are one, such as the
/// parts of a beam.
const _lampStack = 3.2;

/// A glowing block of an agent's set.
final class _Lamp with LampShare {
  // alloc-cold: once per lamp of a set.
  _Lamp(
    this.values,
    Float32List places,
    int i, {
    this.texture = '',
    this.follows = false,
  }) : at = Float32List.sublistView(places, i, i + 3),
       facing = Float32List.sublistView(places, i + 3, i + 6),
       near = math.max(0.2, places[i + 6] + 0.05),
       power = math.sqrt(math.min(places[i + 7], 6)),
       // One in a wall must not light the room behind the wall.
       wall =
           !values.beam &&
           places[i + 3] * places[i + 3] +
                   places[i + 4] * places[i + 4] +
                   places[i + 5] * places[i + 5] >
               0.36;
  final LampValues values;

  /// The base texture of its set. A beam, a portal and other things with joints
  /// have a grey one, and the lamp follows the colour that their agent gives it.
  final String texture;
  final bool follows;

  /// The place and the direction of its faces in the mesh's own space, or the
  /// lower end of a beam and the way to its upper one.
  final Float32List at, facing;
  final double near, power;
  final bool wall;

  /// The place and the direction in the scene.
  final place = Float64List(3), toward = Float64List(3);
  bool placed = false;

  /// The radius of a beam at its lower end.
  double wide = 0;

  /// Whether another lamp stands here, and whether the scene has a light for
  /// characters here.
  bool twin = false, beside = false;

  /// The cube of shadow maps that it has, or -1.
  int slot = -1;

  /// The factors of its strength and of its colour that follow the game, and
  /// the look of the agent that gave the colour.
  double glow = 1;
  final hue = Float64List(3)..fillRange(0, 3, 1);
  AgentLook? hueOf;

  /// A thing that glows in a hand would hide its light behind the fingers.
  @override
  bool get open => values.beam || values.glow;

  /// Places the lamp by the matrix [w] of its agent with its render scale.
  void put(Float32List w, Vector3 scale) {
    final x = at[0] * scale.x, y = at[1] * scale.y, z = at[2] * scale.z;
    if (values.beam) {
      final fx = facing[0] * scale.x, fy = facing[1] * scale.y;
      final fz = facing[2] * scale.z;
      for (var k = 0; k < 3; k++) {
        place[k] = x * w[k] + y * w[4 + k] + z * w[8 + k] + w[12 + k];
        toward[k] = fx * w[k] + fy * w[4 + k] + fz * w[8 + k];
      }
      // The half of its width at the lower end, across the longest axis.
      wide = near * (facing[1] == 0 ? scale.y : scale.x);
      placed = true;
      return;
    }
    var length = 0.0;
    for (var k = 0; k < 3; k++) {
      place[k] = x * w[k] + y * w[4 + k] + z * w[8 + k] + w[12 + k];
      final t = facing[0] * w[k] + facing[1] * w[4 + k] + facing[2] * w[8 + k];
      toward[k] = t;
      length += t * t;
    }
    if (length > 1e-12) {
      // alloc: an agent with a lamp that moved
      final by = 1 / math.sqrt(length);
      for (var k = 0; k < 3; k++) {
        toward[k] *= by;
      }
    }
    placed = true;
  }
}

/// The lamps of a scene's light, with their block and their shadow maps.
final class _Lamps {
  final all = KeptList<_Lamp>();
  final halos = _Halos();

  /// The lamps of the last frame, to tell a change of them.
  int last = -1;

  /// The block `Lamps` of `bodies/sunlit_lamps.glsl`. The words of its tiles
  /// are after the rows of the lamps.
  static const _at = 4, _colour = _at + 4 * _mostLamps;
  static const _facing = _colour + 4 * _mostLamps;
  static const _tiles = _facing + 4 * _mostLamps;
  final block = Float32List(_tiles + _lampColumns * _lampRows);
  late final words = block.buffer.asUint32List();
  late final bytes = block.buffer.asUint8List();
  final role = FrameRole('S1 Lamps');
  int count = 0;

  /// The lamp of each cube of shadow maps, the one that its faces were drawn
  /// for, and the faces.
  final slots = List<_Lamp?>.filled(_mostLampShadows, null);
  final drawn = List<_Lamp?>.filled(_mostLampShadows, null);
  final faces = [for (var k = 0; k < _lampLayers; k++) _SunMap()];

  final cut = CameraCut();
  final people = LampPeople();
  final eye = Float64List(3);
  int frame = -2, sinceCheck = 0;

  /// The first and the last column and row of the tiles of a lamp.
  final reached = Int32List(4);

  /// The planes of the view for the beams.
  final planes = Float64List(24);

  /// The scratch of [_TtLamps._checkLamps].
  var places = Float64List(3 * 64);

  /// The factor of the reach of every lamp.
  double wide = 1;

  /// The factors of the colour of every lamp.
  List<double> tint = const [1, 1, 1];
}

final _lampSphere = Sphere();

extension _TtLamps on LookPasses {
  /// The lamps of the sets [kept] of [a] in the look [surfaces], found the
  /// first time.
  List<_Lamp> _lampsOf(
    SceneAgent a,
    AgentLook look,
    _AgentSets kept,
    SurfaceLook surfaces,
  ) {
    if (identical(kept.lampsFrom, surfaces) &&
        kept.lampsEpoch == look.textureEpoch) {
      return kept.lamps;
    }
    return _findLamps(a, look, kept, surfaces);
  }

  // alloc-cold: an agent whose sets changed.
  List<_Lamp> _findLamps(
    SceneAgent a,
    AgentLook look,
    _AgentSets kept,
    SurfaceLook surfaces,
  ) {
    kept
      ..lampsFrom = surfaces
      ..lampsEpoch = look.textureEpoch;
    final lamps = <_Lamp>[];
    for (final (mesh, tt, _, _, _) in kept.sets) {
      final diffuse = _diffuseOf(a, look, tt);
      if (diffuse is! FileTexture) continue;
      final cut = mesh.lastIndexOf('#');
      final lamp =
          surfaces.lampOfMesh(cut < 0 ? mesh : mesh.substring(0, cut)) ??
          surfaces.lampOf(diffuse.stem);
      // The halo of a thing that the story makes glow has the light.
      if (lamp == null || lamp.strength <= 0 || lamp.glow) continue;
      final places = _lampPlaces(mesh, lamp);
      for (var i = 0; i < places.length; i += lampStride) {
        lamps.add(
          _Lamp(
            lamp,
            places,
            i,
            texture: diffuse.stem,
            // A name with a folder is a rig's.
            follows: lamp.beam || mesh.contains('/'),
          ),
        );
      }
    }
    _TtGlowLamps._joinBeams(lamps);
    return kept.lamps = lamps;
  }

  /// The lamps of the primitive [mesh], a name as [_AgentSets.sets] has it.
  // alloc-cold: once per primitive that glows.
  Float32List _lampPlaces(String mesh, LampValues lamp) =>
      _sunlitState.places.putIfAbsent((mesh, lamp.at), () {
        final cut = mesh.lastIndexOf('#'), stem = mesh.substring(0, cut);
        final file = sliceGameFile(
          slice,
          stem.contains('/') ? '$stem.glb' : 'meshes/$stem.glb',
        );
        if (file == null) return Float32List(0);
        final glb = GlbSource.of(file);
        final corners = glb.cornersOf(int.parse(mesh.substring(cut + 1)));
        if (corners == null) return Float32List(0);
        if (lamp.beam) return beamPlaces(boxOf(corners));
        // A mesh that bends has no fixed place but its box, as the beam of a
        // beacon.
        if (glb.json['skins'] case final List<Object?> s when s.isNotEmpty) {
          return columnPlaces(boxOf(corners));
        }
        return lampPlaces(corners, at: lamp.at);
      });

  /// The lamps with a shadow. These scenes have few other lights, thus more of
  /// them than the budget of the clustered scenes.
  static int _shadowsOf(SurfaceLook surfaces) =>
      surfaces.blockShadows == 0 ? 0 : _mostLampShadows;

  /// Chooses the lamps of the frame among those of the walk, as
  /// BlockLights does for a scene with a light list, and writes their block.
  void _takeLamps(_Sunlit lit, LookFrame frame, MirroredCamera camera) {
    final l = lit.lamps, walks = _walks, surfaces = _sunlitState.surfaces!;
    final factor = lit.light.blocks, all = l.all..clear();
    final now = _slots.frame, p = camera.position;
    l.eye
      ..[0] = p.x
      ..[1] = p.y
      ..[2] = -p.z;
    final snap = l.cut.next(_sunlitState.camera!) || now != l.frame + 1;
    l.frame = now;
    var moved = false;
    if (factor > 0 && surfaces.blockLights > 0) {
      for (var i = 0; i < walks.length; i++) {
        final w = walks[i], look = w.look;
        final lamps = _lampsOf(w.agent, look, w.kept, surfaces);
        for (var k = 0; k < lamps.length; k++) {
          final lamp = lamps[k];
          // A beam grows by the scale of its agent.
          final grows = lamp.follows && !identical(lamp.hueOf, look);
          if (!lamp.placed || !w.rests || grows) {
            lamp.put(w.agent.world, look.renderScaleValue);
            if (lamp.slot >= 0) l.drawn[lamp.slot] = null;
            moved = true;
          }
          if (lamp.follows) _followAgent(lamp, look);
          all.add(lamp);
        }
      }
      _addHalos(l, frame);
    }
    if (moved || all.length != l.last || ++l.sinceCheck > 15) {
      _checkLamps(l, frame);
      l
        ..last = all.length
        ..sinceCheck = 0;
    }
    final eye = l.eye, forward = camera.forward, wide = lit.light.reach;
    l
      ..wide = wide
      ..tint = lit.light.blocksTint;
    final people = l.people
      ..begin(eye[0], eye[1], eye[2], forward.x, forward.y, -forward.z);
    for (var i = 0; i < walks.length; i++) {
      people.add(walks[i].agent);
    }
    for (var i = 0; i < all.length; i++) {
      final lamp = all[i], q = lamp.place, v = lamp.values;
      lamp.score = 0;
      if (v.beam) {
        _rateBeam(l, lamp);
        lamp.goal = 0;
        continue;
      }
      _lampSphere
        ..center.setValues(q[0], q[1], -q[2])
        ..radius = v.reach * wide;
      if (!lamp.twin && _frustum.intersectsWithSphere(_lampSphere)) {
        final x = q[0] - eye[0], y = q[1] - eye[1], z = q[2] - eye[2];
        // A lamp behind the camera shows less of its shadows.
        final ahead = x * forward.x + y * forward.y - z * forward.z > 0
            ? 1.0
            : 0.4;
        lamp.rate(
          v.reach * wide,
          v.strength * lamp.power * lamp.glow * ahead,
          x * x + y * y + z * z,
        );
        lamp.score += people.scoreOf(
          q[0],
          q[1],
          q[2],
          v.reach * wide,
          v.strength * lamp.power,
        );
      }
      lamp.goal = 0;
    }
    chooseLamps(
      all,
      surfaces.blockLights == 0 ? 0 : _mostLamps,
      _shadowsOf(surfaces),
    );
    _putLamps(l, camera, factor, snap);
  }

  /// Looks for lamps in the same place and for lights of the scene beside a
  /// lamp.
  void _checkLamps(_Lamps l, LookFrame frame) {
    final all = l.all, lights = frame.lights;
    // The places in one list, those of the lights after those of the lamps.
    final room = 3 * (all.length + lights.length);
    // alloc: more lamps than in any frame before
    if (l.places.length < room) l.places = Float64List(2 * room);
    final at = l.places, first = 3 * all.length;
    var end = first;
    for (var k = 0; k < lights.length; k++) {
      final s = lights[k];
      if (!s.on || s.maxDistance > _lampPlacedReach) continue;
      final q = s.position;
      at[end] = q.x;
      at[end + 1] = q.y;
      at[end + 2] = q.z;
      end += 3;
    }
    for (var i = 0; i < all.length; i++) {
      final lamp = all[i], p = lamp.place;
      final px = p[0], py = p[1], pz = p[2];
      at[3 * i] = px;
      at[3 * i + 1] = py;
      at[3 * i + 2] = pz;
      lamp.twin = false;
      for (var k = 0; k < i; k++) {
        final x = px - at[3 * k], z = pz - at[3 * k + 2];
        if (!(x * x + z * z < _lampApart * _lampApart)) continue;
        final other = all[k];
        if (lamp.open || other.open) {
          if (!lamp.values.beam || !other.values.beam) continue;
        }
        final high = identical(other.values, lamp.values)
            ? _lampStack
            : _lampApart;
        if (!other.twin && (py - at[3 * k + 1]).abs() < high) {
          lamp.twin = true;
          break;
        }
      }
      if (lamp.open) continue;
      lamp.beside = false;
      for (var k = first; k < end && !lamp.beside; k += 3) {
        final x = px - at[k], y = py - at[k + 1], z = pz - at[k + 2];
        lamp.beside = x * x + y * y + z * z < _lampPlaced * _lampPlaced;
      }
    }
  }

  /// Gives the chosen lamps their level and their cube of shadow maps and
  /// writes the block.
  void _putLamps(_Lamps l, MirroredCamera camera, double factor, bool snap) {
    final all = l.all, slots = l.slots, b = l.block;
    final step = _sunlitState.step;
    final tint = l.tint;
    for (var s = 0; s < slots.length; s++) {
      final had = slots[s];
      // A shadow that fades keeps its maps until it is gone.
      if (had != null && (!had.shadows && had.dark <= 0 || had.slot != s)) {
        slots[s] = null;
      }
    }
    l.words.fillRange(_Lamps._tiles, l.words.length, 0);
    var n = 0;
    for (var i = 0; i < all.length; i++) {
      final lamp = all[i];
      final shown = fadeLamp(lamp, step, snap: snap);
      if (!lamp.shadows) {
        if (lamp.dark <= 0) lamp.slot = -1;
      } else if (lamp.slot < 0 || !identical(slots[lamp.slot], lamp)) {
        lamp.slot = slots.indexOf(null);
        if (lamp.slot >= 0) slots[lamp.slot] = lamp;
      }
      if (lamp.slot < 0) lamp.dark = 0;
      if (!shown || n == _mostLamps) continue;
      final v = lamp.values, q = lamp.place, t = lamp.toward;
      final by = v.strength * lamp.power * factor * lamp.level * lamp.glow;
      final c = v.colour, hue = lamp.hue;
      final red = c[0] * hue[0], green = c[1] * hue[1], blue = c[2] * hue[2];
      _TtShadowPlan._put4(
        b,
        _Lamps._at + 4 * n,
        q[0],
        q[1],
        q[2],
        1 / (v.reach * l.wide),
      );
      _TtShadowPlan._put4(
        b,
        _Lamps._colour + 4 * n,
        red * red * by * tint[0],
        green * green * by * tint[1],
        blue * blue * by * tint[2],
        // A beam has no shadow. It has its radius there.
        lamp.slot < 0
            ? -1 - lamp.wide
            : lamp.slot + math.min(lamp.near, 15.0) / 16,
      );
      _TtShadowPlan._put4(
        b,
        _Lamps._facing + 4 * n,
        t[0],
        t[1],
        t[2],
        (lamp.wall ? 1.0 : 0.0) +
            (lamp.beside ? 2.0 : 0.0) +
            (v.beam ? 4.0 : 0.0) +
            0.49 * lamp.dark,
      );
      _tilesOf(l, q, v.beam ? t : null, v.reach * l.wide, 1 << n, camera);
      n++;
    }
    l.count = n;
    _TtShadowPlan._put4(
      b,
      0,
      _lampColumns / width,
      _lampRows / height,
      n.toDouble(),
      _lampTexels.toDouble(),
    );
    giveRole(_frameBlocks, l.role, _slots.roleCopy(l.role, l.bytes));
  }

  /// Sets [bit] in the tiles that the sphere of [reach] around [q] can meet, or
  /// those between that one and the one at the other end [way] of a beam.
  void _tilesOf(
    _Lamps l,
    Float64List q,
    Float64List? way,
    double reach,
    int bit,
    MirroredCamera camera,
  ) {
    final r = l.reached
      ..[0] = _lampColumns
      ..[1] = -1
      ..[2] = _lampRows
      ..[3] = -1;
    _reachTiles(r, q[0], q[1], q[2], reach, camera);
    if (way != null) {
      _reachTiles(
        r,
        q[0] + way[0],
        q[1] + way[1],
        q[2] + way[2],
        reach,
        camera,
      );
    }
    for (var row = r[2]; row <= r[3]; row++) {
      for (var column = r[0]; column <= r[1]; column++) {
        l.words[_Lamps._tiles + row * _lampColumns + column] |= bit;
      }
    }
  }

  /// Widens the columns and the rows of [r] to the tiles that the sphere of
  /// [reach] around the place [x], [y], [far] can meet.
  static void _reachTiles(
    Int32List r,
    double x,
    double y,
    double far,
    double reach,
    MirroredCamera camera,
  ) {
    final m = camera.transform.storage, z = -far;
    // The clip space of the middle and how far the sphere reaches in it.
    final cx = m[0] * x + m[4] * y + m[8] * z + m[12];
    final cy = m[1] * x + m[5] * y + m[9] * z + m[13];
    final cw = m[3] * x + m[7] * y + m[11] * z + m[15];
    // alloc: the lengths of two rows for each lamp
    final sx = math.sqrt(m[0] * m[0] + m[4] * m[4] + m[8] * m[8]) * reach;
    // alloc: as above
    final sy = math.sqrt(m[1] * m[1] + m[5] * m[5] + m[9] * m[9]) * reach;
    var x0 = 0, x1 = _lampColumns - 1, y0 = 0, y1 = _lampRows - 1;
    if (cw - reach > 0.05) {
      final near = 1 / (cw - reach), far = 1 / (cw + reach);
      x0 = _tile(cx - sx, near, far, _lampColumns);
      x1 = _tile(cx + sx, near, far, _lampColumns, up: true);
      y0 = _tile(-cy - sy, near, far, _lampRows);
      y1 = _tile(-cy + sy, near, far, _lampRows, up: true);
    }
    r
      ..[0] = math.min(r[0], x0)
      ..[1] = math.max(r[1], x1)
      ..[2] = math.min(r[2], y0)
      ..[3] = math.max(r[3], y1);
  }

  /// The tile of [count] across the screen where the edge [c] of a sphere is
  /// farthest out, the lower one or with [up] the upper one. [near] and [far]
  /// are one over the depths of its two ends.
  static int _tile(
    double c,
    double near,
    double far,
    int count, {
    bool up = false,
  }) {
    final at = ((c * (c > 0 == up ? near : far) * 0.5 + 0.5) * count);
    if (at <= 0) return 0;
    return at >= count ? count - 1 : at.toInt();
  }

  /// The passes of the lamps' shadow maps. A face of what stands still is
  /// drawn again when that changes.
  void _lampPassesInto(
    List<PassPlan> passes,
    _Sunlit lit,
    Map<String, TargetSpec> targets,
  ) {
    final l = lit.lamps;
    final most = _shadowsOf(_sunlitState.surfaces!);
    targets
      ..[_lampShadows] = const TargetSpec(
        _lampTexels,
        _lampTexels,
        'R32_FLOAT',
        layers: _lampLayers,
      )
      ..[_lampDepth] = const TargetSpec(
        _lampTexels,
        _lampTexels,
        'D32_FLOAT_S8X24_UINT',
      );
    for (var s = 0; s < most; s++) {
      final lamp = l.slots[s];
      if (lamp == null) continue;
      final fresh = !identical(l.drawn[s], lamp);
      l.drawn[s] = lamp;
      var open = 0;
      for (var f = 0; f < _lampFaces; f++) {
        // The light of a lamp in a wall reaches 75 degrees to its sides, and
        // the corner of a face is 55 degrees from its middle.
        final along = lamp.toward[f >> 1] * (f.isEven ? 1 : -1);
        if (!lamp.wall || along >= -0.65) open |= 1 << f;
      }
      final reach = lamp.values.reach * l.wide;
      _listFaces(l.faces, s, lamp, open, reach, lit.casters);
      for (var f = 0; f < _lampFaces; f++) {
        if ((open >> f) & 1 == 0) continue;
        for (var m = 0; m < 2; m++) {
          final k = s * _lampFaces + f + m * _stillLayers, map = l.faces[k];
          if (fresh) _fitFace(lamp, f, map, l.wide);
          // The map of what moves is new in every frame.
          final holds = !fresh && (m == 0 || map.casters.isEmpty);
          if (map.end(holds: holds)) passes.add(_facePass(k, map));
        }
      }
    }
  }

  /// Places the face [f] of the cube around [lamp]. The faces are along x, y
  /// and z, each side in turn. The other two axes in that order go to the
  /// right and down.
  void _fitFace(_Lamp lamp, int f, _SunMap map, double wide) {
    final q = lamp.place, axis = f >> 1, u = (axis + 1) % 3, v = (axis + 2) % 3;
    final side = f.isEven ? 1.0 : -1.0, near = lamp.near;
    final far = lamp.values.reach * wide + 1, scale = far / (far - near);
    final m = (map.toNdc..setZero()).storage;
    _clipRow(m, 0, u, 1, 0, q);
    _clipRow(m, 1, v, -1, 0, q);
    _clipRow(m, 2, axis, side * scale, -near * scale, q);
    _clipRow(m, 3, axis, side, 0, q);
    map.eye.setValues(q[0], q[1], -q[2]);
  }

  /// Writes row [r] of the clip space [m], [plus] and [by] times the way from
  /// the lamp at [q] along the axis [a]. The places are in the mirrored frame.
  static void _clipRow(
    Float32List m,
    int r,
    int a,
    double by,
    double plus,
    Float64List q,
  ) {
    m[a * 4 + r] = a == 2 ? -by : by;
    m[12 + r] = plus - by * q[a];
  }

  RenderPassPlan _facePass(int k, _SunMap map) {
    final i = _keyIndex + 1 + k;
    _drawCasters(map, map.casters, i, _lampTexels);
    if (map.colors == null) _faceTargets(map, k);
    return _pass(
      _lampPasses[k],
      map.colors!,
      map.depth,
      map.draws,
      onces: map.onces,
    );
  }

  // alloc-cold: once per face.
  void _faceTargets(_SunMap map, int k) => map
    ..colors = [
      Attachment(_lampShadows, layer: k, clear: const [1, 1, 1, 1]),
    ]
    ..depth = const Attachment(_lampDepth, clearDepth: 1, clearStencil: 0);
}
