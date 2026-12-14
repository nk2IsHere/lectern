import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import '../../frame/frames.dart' show exeRotate;
import '../buffers/camera_buffer.dart';
import '../exe_matrix.dart';

/// A view's camera in the mirrored frame S1's passes draw in (F =
/// diag(1, 1, −1) on both sides of the Telltale frame). Its view and
/// projection are the exe's camera maths both seasons share
/// (camera_buffer.dart's `viewMatrixOf` and `perspectiveInto`, as S2's
/// BufferCamera makes them), depth 0 at the near plane, with the frame's z
/// column negated: a mirrored point's clip position is the exe camera's
/// for the point. Its eye, forward and up are mirrored as well; S1's
/// blocks lay them out (`FrameInfo`, `ViewInfo`).
class MirroredCamera {
  MirroredCamera._(
    this.position,
    this.forward,
    this.up,
    this.transform,
    this.fovDegrees,
    this.near,
    this.far,
  );

  /// The camera at world [rotation] (unit quaternion x, y, z, w) and
  /// [position] (Telltale frame), a vertical field of view of
  /// [fovDegrees] × π/240 (the game's unit), clip planes [near] and [far],
  /// over a [width] × [height] view.
  factory MirroredCamera(
    List<double> rotation,
    List<double> position, {
    required double fovDegrees,
    required double near,
    required double far,
    required int width,
    required int height,
  }) {
    viewMatrixInto(rotation, position, _view);
    perspectiveInto(
      fovDegrees * math.pi / 240,
      width / height,
      near,
      far,
      _projection,
      reversedDepth: false,
    );
    matrixMultiplyInto(_view, _projection, _clip);
    // Row-vector view × projection in memory order is the column-major
    // clip transform; × F negates its z column.
    final transform = Matrix4.zero();
    for (var i = 0; i < 16; i++) {
      transform.storage[i] = i >= 8 && i < 12 ? -_clip[i] : _clip[i];
    }
    final q = Quaternion(rotation[0], rotation[1], rotation[2], rotation[3]);
    // The exe's cameras look along their local +Z.
    return MirroredCamera._(
      _mirror(Vector3(position[0], position[1], position[2])),
      _mirror(exeRotate(q, Vector3(0, 0, 1)))..normalize(),
      _mirror(exeRotate(q, Vector3(0, 1, 0)))..normalize(),
      transform,
      fovDegrees,
      near,
      far,
    );
  }

  /// The eye (`FrameInfo.camera_position`).
  final Vector3 position;

  /// The view direction (`ViewInfo.camera_forward`).
  final Vector3 forward;

  /// The camera's up.
  final Vector3 up;

  /// Projection × view, column-major (`FrameInfo.camera_transform`).
  final Matrix4 transform;

  /// The vertical field of view (the game's unit: × π/240 in radians) and
  /// the clip planes.
  final double fovDegrees, near, far;

  /// A Telltale-frame matrix in the mirrored frame: F·M·F.
  static Matrix4 mirrored(Float32List world) =>
      mirroredInto(world, Matrix4.zero());

  /// Writes [world] in the mirrored frame into [out] and returns [out].
  static Matrix4 mirroredInto(Float32List world, Matrix4 out) {
    final m = out.storage;
    for (var i = 0; i < 16; i++) {
      // Column c, row r: (F M F)[r][c] = f_r · M[r][c] · f_c.
      final r = i % 4, c = i ~/ 4;
      final s = (r == 2 ? -1.0 : 1.0) * (c == 2 ? -1.0 : 1.0);
      m[i] = s * world[i];
    }
    return out;
  }

  static Vector3 _mirror(Vector3 v) => v..z = -v.z;

  static final _view = Float64List(16),
      _projection = Float64List(16),
      _clip = Float64List(16);
}
