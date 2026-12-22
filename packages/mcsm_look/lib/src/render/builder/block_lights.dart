// The light of glowing blocks in a build-time mod's look. The look names the
// textures that light their surroundings (LampValues). Their blocks join the
// frame's light list, which gives them the grid, the shadows and the air of
// the scene's own lights.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart' show sliceGameFile;
import 'package:prismarine_kept/prismarine_kept.dart';

import '../frame_look.dart' show CameraCut;
import '../lighting/lamp_places.dart';
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';
import '../materials/mesh_streams.dart';
import '../surface_look.dart';
import 'effect_passes.dart';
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

/// The seconds in which a lamp comes and goes at the border of the budget.
const _fade = 0.4;

/// The frames between two looks at the scene's lights beside the blocks and
/// at the textures that agents swap.
const _checkEvery = 15;

/// Every group of objects.
const _everyGroup = 0xff;

/// A glowing block's light. Its strength and its shadow change from frame to
/// frame without a new light list.
final class BlockLight extends EnvLight {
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
    required super.colour,
  }) : super(
         name: '$agent#block$number',
         mobility: LightMobility.moveable,
         position: Float64List(3),
         axisX: Float64List(3),
         axisY: Float64List(3),
         axisZ: Float64List(3),
         radius: _values.reach,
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

  /// The share of its strength, 0 to 1, and the one it goes to.
  double _level = 0, _goal = 0;
  double _score = 0, _factor = 1;

  /// Whether it has a shadow, stands beside a light of the scene and was in
  /// the view of the last frame.
  bool _shadows = false, _beside = false, _seen = false;
  int _placement = -1;

  @override
  double get intensity => _values.strength * _power * _factor * _level;

  @override
  int get shadowType => _shadows ? 2 : 0;

  /// Places the light by the matrix [w] of its agent.
  void _place(Float32List w) {
    final p = _p, x = _x, y = _y, z = _z, a = _at, f = _facing;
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
        continue;
      }
      // A mesh that bends has no fixed place but its box, as the beam of a
      // beacon.
      final places = d.skinned
          ? columnPlaces(d.mesh.boundingBox ?? const [0, 0, 0, 0, 0, 0])
          : _placesOf(f, d, lamp);
      if (places == null) continue;
      _all.addAll(_ofDraw[d.rowId] = _lightsOf(d, lamp, places, _tintOf(f, d)));
    }
  }

  /// The colour that the material gives its texture, as the beams of the
  /// beacons have theirs.
  // alloc-cold: once per batch that glows.
  static List<double> _tintOf(BuildFrame f, MeshDraw d) {
    if (d.look?.surface != 'standard') return const [1, 1, 1];
    final block = Float32List.sublistView(drawStandard(f, d));
    return [for (var k = 0; k < 3; k++) block[k].clamp(0, 1)];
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
        type: _oneSided(places, i) ? LightType.spot : LightType.point,
        colour: [for (var k = 0; k < 3; k++) lamp.colour[k] * tint[k], 1],
      ),
  ];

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
    _score(f.cameraState.position, factor, check);
    // Where the sun leaves little of the lamps their shadows do not show.
    _choose(surfaces.blockLights, factor < 0.5 ? 0 : surfaces.blockShadows);
    final step = f.source.step / _fade;
    final all = _all, out = shown..clear();
    for (var i = 0; i < all.length; i++) {
      final l = all[i];
      final seen = l._score > 0;
      if (!seen) {
        l._level = 0;
      } else if (snap || !l._seen) {
        // The sphere of a light that comes into the view touches its border.
        l._level = l._goal;
      } else if (l._level < l._goal) {
        l._level = math.min(l._goal, l._level + step);
      } else {
        l._level = math.max(l._goal, l._level - step);
      }
      l._seen = seen;
      if (l._level > 0) {
        out.add(l);
      } else {
        l._shadows = false;
      }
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
          .._place(l._draw.agent.world)
          .._beside = _besideScene(l);
      } else if (check) {
        l._beside = _besideScene(l);
      }
      l._factor = factor;
      var score = 0.0;
      if (!l._beside &&
          sphereInFrustumAt(_planes, p[0], p[1], p[2], l.radius)) {
        final x = p[0] - eye[0], y = p[1] - eye[1], z = p[2] - eye[2];
        final reach = l.radius * l.radius;
        score =
            reach * l._power * l._values.strength / (x * x + y * y + z * z + 4);
        // One that is chosen already stays before one of the same size.
        if (l._goal > 0) score *= 1.3;
      }
      l
        .._score = score
        .._goal = 0;
    }
  }

  /// Gives the [most] lights of the highest scores their goal and the first
  /// [shadows] of them a shadow. A light keeps the shadow that it has while it
  /// is among twice that number.
  void _choose(int most, int shadows) {
    final all = _all;
    var given = 0;
    for (var n = 0; n < most; n++) {
      BlockLight? best;
      for (var i = 0; i < all.length; i++) {
        final l = all[i];
        if (l._goal == 0 &&
            l._score > 0 &&
            (best == null || l._score > best._score)) {
          best = l;
        }
      }
      if (best == null) return;
      best._goal = 1;
      best._shadows =
          given < shadows && (n < shadows || best._shadows && n < shadows * 2);
      if (best._shadows) given++;
    }
    for (var i = 0; i < all.length; i++) {
      if (all[i]._goal == 0) all[i]._shadows = false;
    }
  }

  /// Whether the scene places a light where [l] is, for the light group of its
  /// own mesh. A light for a single object beside it does not count.
  bool _besideScene(BlockLight l) {
    if (l._values.always) return false;
    final p = l.position, group = 1 << (l._draw.group ?? 0);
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
