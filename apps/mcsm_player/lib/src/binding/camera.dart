import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart' show GameView;
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:vector_math/vector_math.dart' show Matrix4, Vector3;

/// `module_camera.prop`'s clip planes (`Project.lua` sets far 600, near 0.25);
/// a camera's own keys override them ([CameraView.near], [CameraView.far]).
const cameraNear = CameraView.defaultNear, cameraFar = CameraView.defaultFar;

/// The exe's projection angle per degree of `Field of View × Field of View
/// Scale` (× π/240 = 0.0130899698, a vertical angle; see
/// formats/telltale/visual/frame.md, "Cameras").
const fovRadiansPerDegree = math.pi / 240;

/// A camera as a frame is drawn with it, in the `.fscene` frame: the
/// Telltale frame mirrored in z. It looks from [position] at [target] with
/// [up] and a vertical field of view between two clip planes.
class ViewCamera {
  ViewCamera({
    required this.position,
    required this.target,
    required this.up,
    required this.fovRadiansY,
    required this.near,
    required this.far,
  });

  final Vector3 position, target, up;
  final double fovRadiansY, near, far;

  /// The unit direction of the view.
  Vector3 get forward => (target - position).normalized();
}

/// The camera of [view] from [game]'s world: the matrix of the camera
/// agent mirrored into the `.fscene` frame, looking along its local −Z with
/// +Y up, and the director's FoV × scale as the exe renders it: a vertical
/// angle of FoV × π/240 between the camera's own clip planes. The renderer
/// draws from the same state, so this is the drawn camera, for the review's
/// and the recorder's facts. Null when the slice has no such agent.
ViewCamera? worldCamera(GameView game, CameraView view) {
  if (game.slice.agent(view.agent) == null) return null;
  mirrorWorld(game.worldInto(view.agent, _cameraWorld));
  final c = telltaleCamera(_cameraWorld, fieldOfView: view.fovDegrees);
  return ViewCamera(
    position: c.eye,
    target: c.target,
    up: c.up,
    fovRadiansY: view.fovDegrees * fovRadiansPerDegree,
    near: view.near,
    far: view.far,
  );
}

final _cameraWorld = Matrix4.zero();

/// A world matrix into the `.fscene` frame, in place: Z · M · Z with
/// Z = diag(1, 1, −1, 1) (row 2 and column 2 negated), which is the matrix
/// of the translation (x, y, −z) and the rotation (−x, −y, z, w).
void mirrorWorld(Matrix4 world) {
  final m = world.storage;
  m[2] = -m[2];
  m[6] = -m[6];
  m[14] = -m[14];
  m[8] = -m[8];
  m[9] = -m[9];
  m[11] = -m[11];
}
