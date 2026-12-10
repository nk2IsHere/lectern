import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_frame/prismarine_frame.dart' show scratchFloats;

import '../buffers/camera_buffer.dart';
import '../exe_matrix.dart';
import '../lighting/light_env_model.dart';
import 'mesh_draws.dart' show WorldSphere;

double _f(double x) => ucrt.r32(x);
double _bits(int b) => ucrt.f32FromBits(b);

/// One camera of a local light's shadow map: its world axes and position,
/// field of view (radians), aspect, clip range, its viewport in the map
/// (as wide as the light's atlas cell) and up to three world clip planes
/// through the light.
class LocalShadowView {
  LocalShadowView({
    required this.axes,
    required this.position,
    required this.fovY,
    required this.aspect,
    required this.near,
    required this.far,
    required this.viewport,
    this.planes = const [],
    this.perspective = true,
  });

  /// The camera's x, y and z axes in world space (it looks down −z).
  final List<List<double>> axes;
  final List<double> position;
  final double fovY, aspect, near, far;

  /// x, y, width, height in the map.
  final List<double> viewport;

  /// Clip planes (n.x, n.y, n.z, d), each keeping n·p + d ≥ 0.
  final List<List<double>> planes;
  final bool perspective;

  /// The view matrix: the inverse of the camera's world matrix (axes as
  /// rows, then the position), with the exe's 4 × 4 inverse.
  late final List<double> view = matrixInverse([
    ...axes[0], 0, //
    ...axes[1], 0,
    ...axes[2], 0,
    ...position, 1,
  ]);

  /// The view as BufferCamera's fill takes it over a [w]×[h] target, its
  /// viewport the map's or, with [at], a cell of [side] at that pixel; [clip]
  /// binds the clip planes (the casters' draws do, the blurs do not).
  CameraBufferView camera(
    int w,
    int h, {
    bool clip = true,
    List<int>? at,
    int side = 504,
    int gameWidth = 1280,
    int gameHeight = 720,
  }) => CameraBufferView(
    rotation: const [0, 0, 0, 1],
    position: position,
    fovY: fovY,
    near: near,
    far: far,
    aspect: aspect,
    width: w,
    height: h,
    viewport: at == null
        ? [
            viewport[2].toInt(),
            viewport[3].toInt(),
            viewport[0].toInt(),
            viewport[1].toInt(),
          ]
        : [side, side, at[0], at[1]],
    reversedDepth: false,
    clipPlanes: clip ? planes : const [],
    view: view,
    // A shadow camera has no last frame: its previous view is a new
    // camera's, at the origin unturned. [ORACLE2 ep201 Treasure Room
    // Intro, eid 671]
    prevView: _unturned,
    gameWidth: gameWidth,
    gameHeight: gameHeight,
  );

  /// Whether a world sphere reaches inside the view: in front of the near
  /// plane and short of the far one along −z, inside the field of view's
  /// four sides, and on the kept side of every clip plane. [INF]
  bool reaches(WorldSphere s) {
    // In locals, the same arithmetic in the same order (perf: a list, a
    // closure and two records per draw tested).
    final o = _typed;
    final px = s.x - o[9], py = s.y - o[10];
    final pz = s.z - o[11];
    final depth = -(px * o[6] + py * o[7] + pz * o[8]);
    if (depth + s.r < near || depth - s.r > far) return false;
    if (perspective) {
      final ty = _tanHalf, tx = ty * aspect;
      for (var k = 0; k < 2; k++) {
        final t = k == 0 ? tx : ty, x = k * 3;
        final a = px * o[x] + py * o[x + 1] + pz * o[x + 2];
        if ((a.abs() - t * depth) / math.sqrt(1 + t * t) > s.r) return false;
      }
    }
    for (var i = 12; i < o.length; i += 4) {
      if (o[i] * s.x + o[i + 1] * s.y + o[i + 2] * s.z + o[i + 3] < -s.r) {
        return false;
      }
    }
    return true;
  }

  /// The axes, the position and the clip planes in one typed list, read by
  /// the tests per caster: x, y and z axes, position, then four values per
  /// plane.
  late final Float64List _typed = Float64List.fromList([
    for (var a = 0; a < 3; a++) ...[axes[a][0], axes[a][1], axes[a][2]],
    position[0],
    position[1],
    position[2],
    for (final q in planes) ...[q[0], q[1], q[2], q[3]],
  ]);

  /// Whether a box (min, max) through [world] (column-major) reaches inside
  /// the view as the camera views test a render object's box: some corner
  /// on the inner side of each of the near and far planes, the field of
  /// view's four sides and every clip plane. [formats/s2/frame.md "Which
  /// batches draw"] [INF that a shadow face tests so]
  bool reachesBox(List<double> box, Float32List world) {
    boxCorners(box, world, _worldCorners, 0);
    return reachesCorners(_worldCorners, 0);
  }

  /// [reachesBox] for a box whose eight world corners [boxCorners] wrote
  /// into [world] at [at].
  bool reachesCorners(Float64List world, int at) {
    final c = _boxCorners, o = _typed;
    final px = o[9], py = o[10], pz = o[11];
    // Each corner in the view's frame: x, y along the axes, depth along -z.
    for (var k = 0; k < 8; k++) {
      final wx = world[at + k * 3];
      final wy = world[at + k * 3 + 1];
      final wz = world[at + k * 3 + 2];
      c[k * 6] = wx;
      c[k * 6 + 1] = wy;
      c[k * 6 + 2] = wz;
      final dx = wx - px, dy = wy - py, dz = wz - pz;
      for (var a = 0; a < 3; a++) {
        c[k * 6 + 3 + a] =
            dx * o[a * 3] + dy * o[a * 3 + 1] + dz * o[a * 3 + 2];
      }
    }
    final ty = _tanHalf, tx = ty * aspect;
    // Sides: 0 near, 1 far, 2–5 the field of view's (±x, ±y).
    for (var side = 0; side < (perspective ? 6 : 2); side++) {
      var inside = false;
      for (var k = 0; k < 48 && !inside; k += 6) {
        final depth = -c[k + 5];
        inside = switch (side) {
          0 => depth >= near,
          1 => depth <= far,
          2 => c[k + 3] <= tx * depth,
          3 => -c[k + 3] <= tx * depth,
          4 => c[k + 4] <= ty * depth,
          _ => -c[k + 4] <= ty * depth,
        };
      }
      if (!inside) return false;
    }
    for (var i = 12; i < o.length; i += 4) {
      var inside = false;
      for (var k = 0; k < 48 && !inside; k += 6) {
        inside =
            o[i] * c[k] +
                o[i + 1] * c[k + 1] +
                o[i + 2] * c[k + 2] +
                o[i + 3] >=
            0;
      }
      if (!inside) return false;
    }
    return true;
  }

  /// The half field of view's tangent, once per view (perf: a boxed double
  /// per draw tested).
  late final double _tanHalf = ucrt.tanf(_f(fovY * 0.5));
}

/// [LocalShadowView.reachesBox]'s corners: world x, y, z, then view x, y, z
/// (perf: kept, not a list per test).
final _boxCorners = Float64List(48);
final _worldCorners = Float64List(24);

/// Writes the eight corners of [box] (min, max) through [world]
/// (column-major) into [out] at [at], x, y and z per corner.
void boxCorners(List<double> box, Float32List world, Float64List out, int at) {
  final w = scratchFloats(world);
  final x0 = box[0], y0 = box[1], z0 = box[2];
  final x1 = box[3], y1 = box[4], z1 = box[5];
  for (var k = 0; k < 8; k++) {
    final x = k & 1 != 0 ? x1 : x0;
    final y = k & 2 != 0 ? y1 : y0;
    final z = k & 4 != 0 ? z1 : z0;
    out
      ..[at + k * 3] = x * w[0] + y * w[4] + z * w[8] + w[12]
      ..[at + k * 3 + 1] = x * w[1] + y * w[5] + z * w[9] + w[13]
      ..[at + k * 3 + 2] = x * w[2] + y * w[6] + z * w[10] + w[14];
  }
}

/// The world corners of a light's casters' boxes ([boxCorners]), each made
/// once a frame for all of the light's views.
final class CasterCorners {
  // alloc-cold: once per light.
  CasterCorners();

  var _xyz = Float64List(0);
  var _made = Uint8List(0);

  /// Starts a frame of [count] casters.
  void begin(int count) {
    if (_made.length < count) _grow(count);
    _made.fillRange(0, count, 0);
  }

  // alloc-cold: more casters for a light than any frame before.
  void _grow(int count) {
    _xyz = Float64List(count * 48);
    _made = Uint8List(count * 2);
  }

  /// The corners of caster [i], whose box is [box] through [world].
  Float64List of(int i, List<double> box, Float32List world) {
    if (_made[i] == 0) {
      _made[i] = 1;
      boxCorners(box, world, _xyz, i * 24);
    }
    return _xyz;
  }
}

/// The tetrahedral faces' tilt (the axis 27.37° off the horizontal) and
/// fields of view: 145.98° and 128.05°, the exe's settings.
/// [formats/s2/lighting.md]
final _tilt = _f(27.36780516 * 0.017453292519943295);
final _fovA = _bits(0x4311fa7b), _fovB = _bits(0x43000ce4);

/// The faces' clip-plane normals, as the oracle's capture shows them for
/// faces 1–3 (face 0's mirror face 1's): each face keeps the tetrahedron's
/// region between its neighbours. [ORACLE2 ep201 Treasure Room Intro,
/// passes 4, 9, 10]
final _normals = [
  for (final face in const [
    [
      [0, 0xbd0e6dec, 0x3f7fd85d],
      [0xbef3418c, 0xbf34e8ed, 0x3f063796],
      [0x3ef3418c, 0xbf34e8ed, 0x3f063796],
    ],
    [
      [0, 0xbd0e6dec, 0xbf7fd85d],
      [0x3ef3418c, 0xbf34e8ed, 0xbf063796],
      [0xbef3418c, 0xbf34e8ed, 0xbf063796],
    ],
    [
      [0xbf063796, 0x3f34e8ed, 0xbef3418c],
      [0xbf063796, 0x3f34e8ed, 0x3ef3418c],
      [0xbf7fd85d, 0x3d0e6dec, 0],
    ],
    [
      [0x3f063796, 0x3f34e8ed, 0xbef3418c],
      [0x3f7fd85d, 0x3d0e6dec, 0],
      [0x3f063796, 0x3f34e8ed, 0x3ef3418c],
    ],
  ])
    [
      for (final n in face) [for (final b in n) _bits(b)],
    ],
];

/// The view matrix of a camera at the origin with no rotation.
final _unturned = viewMatrix(const [0, 0, 0, 1], const [0, 0, 0]);

/// The camera's field of view as the exe stores it (degrees × 4/3, its
/// units of 3/4°) and its fill turns it into radians (× π/240 in float32).
/// [formats/s2/lighting.md] [ORACLE2 ep201 Treasure Room Intro, pass 4: the
/// faces' sTanCameraVFOV]
double _fov(double degrees) {
  final units = _f(_f(degrees * 800) * _f(1 / 600));
  return _f(units * _f(3.141592653589793 / 240));
}

double _near(EnvLight l) =>
    l.shadowNearClip - 0.2 >= 0 ? l.shadowNearClip : _f(0.2);

/// A point light's four tetrahedral faces: faces 0 and 1 tilt down and look
/// along +z and −z with the 128.05° field of view, faces 2 and 3 tilt up
/// and look along −x and +x with 145.98° (aspects the ratio of the two
/// half-angle tangents), packed into the map as its bottom and top halves
/// and right and left halves. [formats/s2/lighting.md] [ORACLE2 ep201
/// Treasure Room Intro, passes 4, 9, 10 and eid 671]
List<LocalShadowView> pointShadowViews(EnvLight l, {int side = 504}) {
  final s = ucrt.sinf(_tilt), c = ucrt.cosf(_tilt);
  double half(double deg) =>
      ucrt.tanf(_f(_f(_f(deg * _bits(0x3c8efa35)) * 0.5)));
  final ta = half(_fovA), tb = half(_fovB);
  final p = l.position;
  final axes = [
    [
      [-1.0, 0.0, 0.0],
      [0.0, c, s],
      [0.0, s, -c],
    ],
    [
      [-1.0, 0.0, 0.0],
      [0.0, -c, s],
      [0.0, s, c],
    ],
    [
      [s, c, 0.0],
      [0.0, 0.0, 1.0],
      [c, -s, 0.0],
    ],
    [
      [s, -c, 0.0],
      [0.0, 0.0, 1.0],
      [-c, -s, 0.0],
    ],
  ];
  // The bottom, top, right and left halves of the map.
  final m = side.toDouble(), h = m / 2;
  final viewports = <List<double>>[
    [0, h, m, h],
    [0, 0, m, h],
    [h, 0, h, m],
    [0, 0, h, m],
  ];
  return [
    for (var i = 0; i < 4; i++)
      LocalShadowView(
        axes: axes[i],
        position: p,
        fovY: _fov(i < 2 ? _fovB : _fovA),
        aspect: i < 2 ? _f(ta / tb) : _f(tb / ta),
        near: _near(l),
        far: l.radius,
        viewport: viewports[i],
        planes: [
          for (final n in _normals[i])
            [
              ...n,
              -_f(_f(_f(_f(n[0] * p[0]) + _f(n[1] * p[1])) + _f(n[2] * p[2]))),
            ],
        ],
      ),
  ];
}

/// A spot light's one view: the light's axes, its outer cone as the field
/// of view, aspect 1, the whole map. [formats/s2/lighting.md]
LocalShadowView spotShadowView(EnvLight l, {int side = 504}) => LocalShadowView(
  axes: [
    [for (final x in l.axisX) -x],
    l.axisY,
    [for (final x in l.axisZ) -x],
  ],
  position: l.position,
  fovY: _fov(_f(l.outerAngle * _bits(0x42652ee0))),
  aspect: 1,
  near: _near(l),
  far: l.radius,
  viewport: [0, 0, side.toDouble(), side.toDouble()],
);
