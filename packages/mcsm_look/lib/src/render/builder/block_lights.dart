// The light of glowing blocks in a build-time mod's look. The look names the
// textures that light their surroundings (LampValues). Their blocks join the
// frame's light list, which gives them the grid, the shadows and the air of
// the scene's own lights.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart' show sliceGameFile;
import 'package:prismarine_kept/prismarine_kept.dart';

import '../frame_look.dart' show CameraCut, CameraStateCut;
import '../lighting/lamp_beam.dart';
import '../lighting/lamp_places.dart';
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';
import '../materials/mesh_streams.dart';
import '../surface_look.dart';
import 'effect_passes.dart';
import 'lamp_budget.dart';
import 'lamp_glow.dart';
import 'mesh_draws.dart';

/// Whether the places of the lamps are read as their mesh is first met. A
/// tool that draws single frames sets it. The player reads them beside its
/// frames.
bool readLampsAtOnce = false;

/// The distance from a light that the scene places within which a glowing
/// block has none of its own.
const _placed = 2.5;

/// The largest radius of a placed light that stands for a lamp.
const _lampRadius = 40.0;

/// The frames between two looks at the scene's lights beside the blocks and
/// at the textures that agents swap.
const _checkEvery = 15;

/// Every group of objects.
const _everyGroup = 0xff;

/// A glowing block's light. Its strength and its shadow change from frame to
/// frame without a new light list.
final class BlockLight extends EnvLight with LampShare {
  // alloc-cold: once per lamp of a scene.
  BlockLight._(
    String agent,
    int number,
    this._draw,
    this._values,
    this._at,
    this._facing,
    double near,
    this._power, {
    required super.type,
    required Float64List super.colour,
    required super.radius,
  }) : _own = Float64List.fromList(colour),
       super(
         name: '$agent#block$number',
         mobility: LightMobility.moveable,
         position: Float64List(3),
         axisX: Float64List(3),
         axisY: Float64List(3),
         axisZ: Float64List(3),
         innerAngle: spotAngle(90),
         outerAngle: spotAngle(150),
         shadowQuality: 1,
         shadowNearClip: near,
         priority: -2000,
         groups: _everyGroup,
         hbao: 2,
         // The bands of the exe's painted style, which no light of the game
         // sets to these values, tell the look's shaders a block's light.
         nprBanding: 1,
         nprThresholds: const [1, 1, 1],
       );

  final MeshDraw _draw;
  final LampValues _values;

  /// The place and the direction of its faces in the mesh's own space.
  final Float32List _at, _facing;
  final double _power;

  // The lists of its place and axes, which hold plain numbers.
  late final _p = position as Float64List, _x = axisX as Float64List;
  late final _y = axisY as Float64List, _z = axisZ as Float64List;

  double _factor = 1;

  /// The colour of the table with the one of the material, and the glow of the
  /// material that a lamp follows, or null for one that always shines.
  final Float64List _own;
  // alloc: once per lamp of a scene that glows with its material
  late final LampGlow? _glow = _values.glow ? LampGlow(_draw.look!) : null;

  /// The place of a lamp on a mesh with joints, in the space of its agent.
  // alloc: as above
  late final _posed = Float32List(3);

  @override
  bool get open => _values.beam || _values.glow;

  // The x axis holds the way to the end of a beam.
  @override
  List<double>? get column => _values.beam ? axisX : null;
  @override
  double get columnReach => _values.reach;

  /// The light of a beam in the air.
  // alloc: once per beam of a scene
  late final _BeamAir _air = _BeamAir(this);

  /// Whether it stands beside a light of the scene.
  bool _beside = false;
  int _placement = -1;

  @override
  double get intensity =>
      _values.strength * _power * _factor * level * (_glow?.level ?? 1);

  @override
  int get shadowType => shadows || dark > 0 ? 2 : 0;

  @override
  double get shadowOpen => 1 - dark;

  // alloc-cold: the draws are gathered anew.
  /// Takes the colour [tint] that its material has now with the one of [lamp].
  void _retint(LampValues lamp, List<double> tint) {
    final c = colour as Float64List;
    for (var k = 0; k < 3; k++) {
      c[k] = _own[k] = lamp.colour[k] * tint[k];
    }
  }

  /// Takes the glow of its material and the place of its joints now.
  void _follow(LampGlow glow) {
    final d = _draw;
    glow.read(d.agent);
    if (glow.level <= 0) return;
    final c = colour as Float64List;
    for (var k = 0; k < 3; k++) {
      c[k] = _own[k] * glow.hue[k];
    }
    if (!d.skinned) return;
    posedPoint(d.agent, d.mesh.bones, _at, _posed);
    _place(d.agent.world, _posed);
  }

  /// Places a beam by the matrix [w] of its agent, in the middle between its two
  /// ends.
  void _placeBeam(Float32List w) {
    final p = _p, x = _x, a = _at, f = _facing;
    for (var k = 0; k < 3; k++) {
      x[k] = (f[0] * w[k] + f[1] * w[4 + k] + f[2] * w[8 + k]) / 2;
      p[k] = a[0] * w[k] + a[1] * w[4 + k] + a[2] * w[8 + k] + w[12 + k] + x[k];
    }
    version++;
    _air._place();
  }

  /// Places the light at [a] in the space of its agent by the matrix [w] of the
  /// agent.
  void _place(Float32List w, Float32List a) {
    if (_values.beam) return _placeBeam(w);
    final p = _p, x = _x, y = _y, z = _z, f = _facing;
    for (var k = 0; k < 3; k++) {
      p[k] = a[0] * w[k] + a[1] * w[4 + k] + a[2] * w[8 + k] + w[12 + k];
      z[k] = f[0] * w[k] + f[1] * w[4 + k] + f[2] * w[8 + k];
    }
    if (_unit(z) == 0) z[1] = 1;
    final up = z[1].abs() > 0.9 ? 0 : 1;
    for (var k = 0; k < 3; k++) {
      y[k] = k == up ? 1 : 0;
    }
    _cross(y, z, x);
    _unit(x);
    _cross(z, x, y);
    version++;
  }

  static double _unit(Float64List v) {
    // alloc: a lamp whose agent moved
    final l = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
    if (l < 1e-6) return 0;
    v
      ..[0] = v[0] / l
      ..[1] = v[1] / l
      ..[2] = v[2] / l;
    return l;
  }

  static void _cross(Float64List a, Float64List b, Float64List out) => out
    ..[0] = a[1] * b[2] - a[2] * b[1]
    ..[1] = a[2] * b[0] - a[0] * b[2]
    ..[2] = a[0] * b[1] - a[1] * b[0];
}

/// The light in the air around a beam's lower end. The fog of a look draws it
/// like that of another lamp, and the surfaces leave out a glowing block without
/// a highlight (bodies/lit_light.glsl).
final class _BeamAir extends EnvLight with LampShare {
  // alloc-cold: once per beam of a scene.
  _BeamAir(this._beam)
    : super(
        name: '${_beam.name}air',
        mobility: LightMobility.moveable,
        position: Float64List(3),
        axisX: const [1, 0, 0],
        axisY: const [0, 1, 0],
        axisZ: const [0, 0, 1],
        colour: _beam.colour,
        radius: _beam._values.reach,
        specular: 0,
        priority: _beam.priority,
        groups: _everyGroup,
        hbao: 2,
        nprBanding: _beam.nprBanding,
        nprThresholds: _beam.nprThresholds,
      );

  /// The way up from the lower end, where the ground is.
  static const _above = 3.0;

  final BlockLight _beam;

  @override
  double get intensity => _beam.intensity;

  void _place() {
    final p = position as Float64List, m = _beam._p, way = _beam._x;
    final half = math.max(_beam.radius - _beam._values.reach, 0.001);
    // From the middle to the lower end and back up.
    final k = math.min(_above / half, 1.0) - 1;
    for (var i = 0; i < 3; i++) {
      p[i] = m[i] + k * way[i];
    }
    version++;
  }
}

/// The glowing blocks of a builder's scenes and the ones that light its
/// current frame.
final class BlockLights {
  // alloc-cold: once per builder memory.
  BlockLights._();

  /// The lights of the frame.
  // alloc: once per builder memory, as the collections below
  final shown = KeptList<EnvLight>();

  /// The draws and the look that the lights were made of.
  Object? _from, _surfaces;
  // alloc: once per builder memory
  final _all = KeptList<BlockLight>();

  /// The lights by the row id of their draw, of the last gathering and of the
  /// one before.
  // alloc: once per builder memory
  var _ofDraw = <int, List<BlockLight>>{}, _ofLast = <int, List<BlockLight>>{};

  /// The lamps of a mesh in its own space by its batch, null while they are
  /// read. They go with the mesh.
  // alloc: once per builder memory
  final _places = Expando<Map<int, Float32List?>>('lamps of a mesh');
  bool _arrived = false;

  /// The scene's own lights of the last frame.
  // alloc: once per builder memory
  final _scene = KeptList<EnvLight>();
  int _sinceCheck = 0;

  // alloc: once per builder memory
  final _cut = CameraCut();
  // alloc: once per builder memory
  final _people = LampPeople();
  // alloc: once per builder memory
  final _planes = Float64List(24), _matrix = Float64List(16);
  int _frame = -2;

  /// Takes the lights that the scene itself gives the frame.
  void takeScene(List<EnvLight> lights) {
    if (_scene.length != lights.length) _sinceCheck = _checkEvery;
    _scene
      ..clear()
      ..addAll(lights);
  }

  // alloc-cold: a change of the drawn meshes, of a swapped texture or of the
  // look.
  void _gather(BuildFrame f, List<MeshDraw> draws, SurfaceLook surfaces) {
    final last = _ofDraw;
    if (!identical(surfaces, _surfaces)) last.clear();
    _ofDraw = _ofLast..clear();
    _ofLast = last;
    _from = draws;
    _surfaces = surfaces;
    _arrived = false;
    _all.clear();
    for (final d in draws) {
      final look = d.look;
      if (look == null || d.group == null) continue;
      var lamp = surfaces.valuesOf(look).lamp;
      if (d.agent.textures case final swaps?) {
        final own = look.base?.stem ?? '';
        final now = swaps.textureFor(own);
        if (now != own) lamp = surfaces.lampOf(now);
      }
      if (lamp == null || lamp.strength <= 0) continue;
      final had = last[d.rowId];
      if (had != null && had.isNotEmpty && identical(had.first._values, lamp)) {
        _all.addAll(_ofDraw[d.rowId] = had);
        if (d.skinned) had.first._retint(lamp, _tintOf(f, d));
        continue;
      }
      // A mesh that bends has no fixed place but its box, as the beam of a
      // beacon.
      final places = d.skinned || lamp.beam
          ? _boxPlaces(d, lamp)
          : _placesOf(f, d, lamp);
      if (places == null) continue;
      _all.addAll(_ofDraw[d.rowId] = _lightsOf(d, lamp, places, _tintOf(f, d)));
    }
  }

  // alloc-cold: once per batch that glows.
  static Float32List _boxPlaces(MeshDraw d, LampValues lamp) {
    final box = d.mesh.boundingBox ?? const [0, 0, 0, 0, 0, 0];
    if (lamp.beam) return beamPlaces(box);
    final places = columnPlaces(box);
    // The joints move the middle of a thing that a character wears.
    if (lamp.glow) places[1] = (box[1] + box[4]) / 2;
    return places;
  }

  /// The colour that the material gives its texture, as the beams of the
  /// beacons have theirs.
  // alloc-cold: once per batch that glows.
  static List<double> _tintOf(BuildFrame f, MeshDraw d) {
    final look = d.look;
    if (look == null) return const [1, 1, 1];
    if (look.surface == 'standard') {
      final block = Float32List.sublistView(drawStandard(f, d));
      // The block has linear light and a lamp the colour that the eye sees.
      return [
        for (var k = 0; k < 3; k++)
          math.pow(block[k].clamp(0, 1), 1 / 2.2).toDouble(),
      ];
    }
    // A surface of its own has the colour among its members.
    for (final MapEntry(key: name, value: c) in look.conversions.entries) {
      final key = c == 'gamma' ? look.runtimeOf(name) : null;
      if (key == null) continue;
      if (d.agent.keys(key) case [final num r, final num g, final num b, ...]) {
        return [
          for (final v in [r, g, b]) v.clamp(0, 1).toDouble(),
        ];
      }
    }
    return const [1, 1, 1];
  }

  // alloc-cold: once per batch that glows.
  static List<BlockLight> _lightsOf(
    MeshDraw d,
    LampValues lamp,
    Float32List places,
    List<double> tint,
  ) => [
    for (var i = 0; i < places.length; i += lampStride)
      BlockLight._(
        d.agent.name,
        d.rowId * 1000 + i ~/ lampStride,
        d,
        lamp,
        Float32List.sublistView(places, i, i + 3),
        Float32List.sublistView(places, i + 3, i + 6),
        math.max(0.2, places[i + 6] + 0.05),
        math.sqrt(math.min(places[i + 7], 6)),
        // A lamp in a wall must not light the room behind the wall.
        type: !lamp.beam && _oneSided(places, i)
            ? LightType.spot
            : LightType.point,
        colour: Float64List.fromList([
          for (var k = 0; k < 3; k++) lamp.colour[k] * tint[k],
          1,
        ]),
        radius: lamp.beam ? lamp.reach + _halfOf(d, places, i) : lamp.reach,
      ),
  ];

  /// Half of the length of the beam at [i] in [places].
  static double _halfOf(MeshDraw d, Float32List places, int i) {
    final w = d.agent.world;
    var sum = 0.0;
    for (var k = 0; k < 3; k++) {
      final v =
          places[i + 3] * w[k] +
          places[i + 4] * w[4 + k] +
          places[i + 5] * w[8 + k];
      sum += v * v;
    }
    return math.sqrt(sum) / 2;
  }

  static bool _oneSided(Float32List places, int i) {
    final x = places[i + 3], y = places[i + 4], z = places[i + 5];
    return x * x + y * y + z * z > 0.36;
  }

  // alloc-cold: once per batch that glows.
  Float32List? _placesOf(BuildFrame f, MeshDraw d, LampValues lamp) {
    final at = lamp.at, of = _places[d.mesh] ??= {};
    final batch = d.batchIndex * 1000 + (at == null ? 999 : (at * 100).round());
    if (of.containsKey(batch)) return of[batch];
    of[batch] = null;
    final read = _read(f.builder.assets.dir, d, at);
    if (read is Float32List?) return of[batch] = read ?? Float32List(0);
    read.then(
      (places) {
        of[batch] = places ?? Float32List(0);
        _arrived = true;
      },
      onError: (Object _) {
        of[batch] = Float32List(0);
      },
    );
    return null;
  }

  /// Reads the triangles of [d] and finds their lamps, beside the frames or
  /// with [readLampsAtOnce] at once.
  // alloc-cold: once per batch that glows.
  static FutureOr<Float32List?> _read(String dir, MeshDraw d, double? at) {
    final file = sliceGameFile(dir, 'meshes/${d.stem}.glb');
    final mesh = d.mesh, batch = d.batch;
    final position = mesh.attribute('POSITION', 0);
    if (file == null || position == null || batch.numIndices == 0) return null;
    final buffer =
        (mesh.header['vertexBuffers'] as List)[position.buffer] as Map;
    final index = (mesh.header['indexBuffers'] as List)[0] as Map;
    final stride = buffer['stride'] as int;
    final vertices =
        mesh.payloadStart + (buffer['offset'] as int) + batch.minVert * stride;
    final vertexBytes = (batch.maxVert - batch.minVert + 1) * stride;
    final indices =
        mesh.payloadStart + (index['offset'] as int) + batch.startIndex * 2;
    Float32List places(Uint8List v, Uint8List i) =>
        lampPlaces(_corners(mesh, batch, position, stride, v, i), at: at);
    if (readLampsAtOnce) {
      return places(
        file.range(vertices, vertexBytes),
        file.range(indices, batch.numIndices * 2),
      );
    }
    return Future.wait([
      file.rangeAsync(vertices, vertexBytes),
      file.rangeAsync(indices, batch.numIndices * 2),
    ]).then((parts) => places(parts[0], parts[1]));
  }

  // alloc-cold: once per batch that glows.
  static Float32List _corners(
    MeshStreams mesh,
    MeshBatch batch,
    MeshAttribute position,
    int stride,
    Uint8List vertices,
    Uint8List indices,
  ) {
    final v = ByteData.sublistView(vertices), i = ByteData.sublistView(indices);
    final scale = mesh.positionScale, shift = mesh.positionOffset;
    final wScale = mesh.positionWScale;
    final wide = position.format.endsWith('x4');
    double read(int at, int axis) => switch (position.format) {
      'f32x3' || 'f32x4' => v.getFloat32(at + axis * 4, Endian.little),
      'sn16x4' => math.max(
        -1,
        v.getInt16(at + axis * 2, Endian.little) / 32767,
      ),
      'un16x4' => v.getUint16(at + axis * 2, Endian.little) / 65535,
      final other => throw FormatException('positions as $other'),
    };
    final out = Float32List(batch.numIndices * 3);
    for (var n = 0; n < batch.numIndices; n++) {
      final at =
          (i.getUint16(n * 2, Endian.little) - batch.minVert) * stride +
          position.offset;
      final w = wide ? read(at, 3) : 1.0;
      for (var k = 0; k < 3; k++) {
        out[n * 3 + k] = read(at, k) * scale[k] + w * wScale[k] + shift[k];
      }
    }
    return out;
  }

  /// Chooses the lights of the frame [f] by their distance and their size in
  /// the view. [factor] is the one of the scene.
  void update(BuildFrame f, SurfaceLook surfaces, double factor) {
    final frame = f.memory.frame;
    // The first frame and one after a cut show their lights at once.
    final snap = _cut.next(f.cameraState) || frame != _frame + 1;
    _frame = frame;
    final draws = meshDraws(f);
    final check = ++_sinceCheck > _checkEvery;
    if (check) _sinceCheck = 0;
    if (check ||
        _arrived ||
        !identical(draws, _from) ||
        !identical(surfaces, _surfaces)) {
      _gather(f, draws, surfaces);
    }
    _setPlanes(f);
    final eye = f.cameraState.position, r = f.cameraState.rotation;
    // The camera's forward axis, the rotation of (0, 0, 1).
    _people.begin(
      eye[0],
      eye[1],
      eye[2],
      2 * (r[0] * r[2] + r[3] * r[1]),
      2 * (r[1] * r[2] - r[3] * r[0]),
      1 - 2 * (r[0] * r[0] + r[1] * r[1]),
    );
    final agents = f.source.agents;
    for (var i = 0; i < agents.length; i++) {
      _people.add(agents[i]);
    }
    _score(eye, factor, check);
    // Where the sun leaves little of the lamps their shadows do not show.
    chooseLamps(
      _all,
      surfaces.blockLights,
      factor < 0.5 ? 0 : surfaces.blockShadows,
    );
    final step = f.source.step;
    final all = _all, out = shown..clear();
    for (var i = 0; i < all.length; i++) {
      final l = all[i];
      if (!fadeLamp(l, step, snap: snap)) continue;
      out.add(l);
      if (l._values.beam) out.add(l._air);
    }
  }

  void _setPlanes(BuildFrame f) {
    final m = _matrix;
    // alloc: a view of the frame's camera
    final camera = Float32List.sublistView(f.camera, 0, 64);
    for (var i = 0; i < 16; i++) {
      m[i] = camera[i];
    }
    frustumPlanesInto(m, _planes);
  }

  /// Places the lamps that moved and gives each one that can light the view
  /// from [eye] its score. With [check] it looks again for lights beside them.
  void _score(List<double> eye, double factor, bool check) {
    final all = _all;
    for (var i = 0; i < all.length; i++) {
      final l = all[i], p = l.position;
      final placement = l._draw.placement;
      if (placement != l._placement) {
        l
          .._placement = placement
          .._place(l._draw.agent.world, l._at)
          .._beside = _besideScene(l);
      } else if (check) {
        l._beside = _besideScene(l);
      }
      l._factor = factor;
      l.score = 0;
      final glow = l._glow;
      if (glow != null) l._follow(glow);
      if (l._values.beam) {
        _rateBeam(l, eye);
      } else if (!l._beside &&
          (glow == null || glow.level > 0 && !_shines(i)) &&
          sphereInFrustumAt(_planes, p[0], p[1], p[2], l.radius)) {
        final x = p[0] - eye[0], y = p[1] - eye[1], z = p[2] - eye[2];
        final strength = l._power * l._values.strength;
        l.rate(l.radius, strength, x * x + y * y + z * z);
        l.score += _people.scoreOf(p[0], p[1], p[2], l.radius, strength);
      }
      l.goal = 0;
    }
  }

  /// Whether another part of the same thing before the lamp [i] shines for it,
  /// as a creature has its glow on several meshes.
  bool _shines(int i) {
    final l = _all[i];
    for (var k = i - 1; k >= 0; k--) {
      final o = _all[k];
      if (!identical(o._draw.agent, l._draw.agent)) break;
      if (identical(o._values, l._values) && o._glow!.level > 0) return true;
    }
    return false;
  }

  /// Gives the beam [l] its score by the point of it that is nearest to [eye].
  void _rateBeam(BlockLight l, List<double> eye) {
    final half = l._x, from = _from3, way = _way3, reach = l._values.reach;
    for (var k = 0; k < 3; k++) {
      from[k] = l._p[k] - half[k];
      way[k] = 2 * half[k];
    }
    if (!beamInView(_planes, from, way, reach)) return;
    l.rate(
      reach,
      beamWeight * l._power * l._values.strength,
      beamDistance2(from, way, eye[0], eye[1], eye[2]),
    );
  }

  // alloc: once per builder memory
  final _from3 = Float64List(3), _way3 = Float64List(3);

  /// Whether the scene places a light where [l] is, for the light group of its
  /// own mesh. A light for a single object beside it does not count.
  bool _besideScene(BlockLight l) {
    if (l._values.always || l._values.beam) return false;
    // The lights of a character's own group do not reach what is around it.
    final p = l.position, group = 1 << (l._glow == null ? l._draw.group! : 0);
    for (var i = 0; i < _scene.length; i++) {
      final s = _scene[i];
      if (s.type > LightType.spot || s.radius > _lampRadius) continue;
      if (s.groups & group == 0 || !lightActive(s, 0, false)) continue;
      final q = s.position;
      final x = p[0] - q[0], y = p[1] - q[1], z = p[2] - q[2];
      if (x * x + y * y + z * z < _placed * _placed) return true;
    }
    return false;
  }
}

/// The glowing blocks that light [f], or null for a frame without a look or
/// one whose look has no block lights.
BlockLights? takeBlockLights(BuildFrame f) {
  final surfaces = f.surfaces;
  if (surfaces == null || surfaces.blockLights <= 0) return null;
  final factor = f.builder.surfaceLight?.blocks ?? 1;
  if (factor <= 0) return null;
  final kept =
      // alloc: once per builder memory
      (f.memory.passMemo['block lights'] ??= BlockLights._()) as BlockLights;
  kept.update(f, surfaces, factor);
  return kept;
}
