import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

/// S1's camera for its frames (the renderer merge's M2) as S1's look made it
/// on flutter_scene: the camera agent's world in flutter_scene's mirrored
/// frame (F = diag(1, 1, −1) on both sides), its eye, forward and up as
/// `telltaleCamera` reads them, and flutter_scene's PerspectiveCamera view
/// and projection (`_matrix4LookAt`, `_matrix4Perspective` without reversed
/// depth: the same arithmetic, so the same bits).
class TtCamera {
  TtCamera._(
    this.position,
    this.forward,
    this.up,
    this.transform,
    this.fovDegrees,
    this.near,
    this.far,
  );

  /// The camera for the agent's Telltale-frame [world] (column-major), a
  /// vertical field of view of [fovDegrees] × π/240 (S1's), clip planes
  /// [near] and [far], over a [width] × [height] view.
  factory TtCamera(
    Float32List world, {
    required double fovDegrees,
    required double near,
    required double far,
    required int width,
    required int height,
  }) {
    final m = mirrored(world);
    final eye = m.getTranslation();
    final forward = (m.transformed3(Vector3(0, 0, -1)) - eye)..normalize();
    final up = (m.transformed3(Vector3(0, 1, 0)) - eye)..normalize();
    final view = _lookAt(eye, eye + forward, up);
    final projection = _perspective(
      fovDegrees * math.pi / 240,
      width / height,
      near,
      far,
    );
    return TtCamera._(
      eye,
      ((eye + forward) - eye).normalized(),
      up,
      projection * view,
      fovDegrees,
      near,
      far,
    );
  }

  /// flutter_scene's eye position (`FrameInfo.camera_position`).
  final Vector3 position;

  /// PerspectiveCamera.forward: (target − position) normalised
  /// (`ViewInfo.camera_forward`).
  final Vector3 forward;

  /// PerspectiveCamera.up as telltaleCamera gives it.
  final Vector3 up;

  /// Projection × view (`FrameInfo.camera_transform`).
  final Matrix4 transform;

  /// The vertical field of view (S1's degrees: × π/240 in radians) and the
  /// clip planes.
  final double fovDegrees, near, far;

  /// A Telltale-frame matrix in flutter_scene's mirrored frame: F·M·F.
  static Matrix4 mirrored(Float32List world) {
    final m = Matrix4.zero();
    for (var i = 0; i < 16; i++) {
      // Column c, row r: (F M F)[r][c] = f_r · M[r][c] · f_c.
      final r = i % 4, c = i ~/ 4;
      final s = (r == 2 ? -1.0 : 1.0) * (c == 2 ? -1.0 : 1.0);
      m.storage[i] = s * world[i];
    }
    return m;
  }

  static Matrix4 _lookAt(Vector3 position, Vector3 target, Vector3 up) {
    final viewDirection = target - position;
    final forward = viewDirection.normalized();
    final right = up.cross(forward).normalized();
    up = forward.cross(right).normalized();
    return Matrix4(
      right.x,
      up.x,
      forward.x,
      0.0,
      right.y,
      up.y,
      forward.y,
      0.0,
      right.z,
      up.z,
      forward.z,
      0.0,
      -right.dot(position),
      -up.dot(position),
      -forward.dot(position),
      1.0,
    );
  }

  static Matrix4 _perspective(
    double fovRadiansY,
    double aspectRatio,
    double zNear,
    double zFar,
  ) {
    final height = libm.tan(fovRadiansY * 0.5);
    final width = height * aspectRatio;
    final depthScale = zFar / (zFar - zNear);
    final depthOffset = -(zFar * zNear) / (zFar - zNear);
    return Matrix4(
      1.0 / width,
      0.0,
      0.0,
      0.0,
      0.0,
      1.0 / height,
      0.0,
      0.0,
      0.0,
      0.0,
      depthScale,
      1.0,
      0.0,
      0.0,
      depthOffset,
      0.0,
    );
  }
}
