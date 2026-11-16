import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:vector_math/vector_math.dart' show Matrix4;

import 'scene_binding.dart';

/// `module_camera.prop`'s clip planes (`Project.lua` sets far 600, near 0.25);
/// a camera's own keys override them ([CameraView.near], [CameraView.far]).
const cameraNear = CameraView.defaultNear, cameraFar = CameraView.defaultFar;

/// The exe's projection angle per degree of `Field of View × Field of View
/// Scale` (× π/240 = 0.0130899698, a vertical angle; see
/// formats/telltale/visual/frame.md, "Cameras").
const fovRadiansPerDegree = math.pi / 240;

/// A flutter_scene camera for [view] from a host's nodes: the camera
/// agent's node's world transform (it looks along local −Z, +Y up) and the
/// director's FoV × scale, as the exe renders it: a vertical angle of FoV ×
/// π/240, between the camera's own clip planes. Null when the agent has no
/// node.
PerspectiveCamera? sceneCamera(SceneBinding binding, CameraView view) {
  final node = binding.agentNode(view.agent);
  if (node == null) return null;
  final c = telltaleCamera(node.globalTransform, fieldOfView: view.fovDegrees);
  return PerspectiveCamera(
    position: c.eye,
    target: c.target,
    up: c.up,
    fovRadiansY: view.fovDegrees * fovRadiansPerDegree,
    fovNear: view.near,
    fovFar: view.far,
  );
}

/// [sceneCamera] from the replica's world: its matrix of the camera agent
/// taken into the `.fscene` frame (z mirrored, as the binding places
/// nodes). The renderer draws from the replica and the hosts' nodes are not
/// posed, so this is the drawn camera, for the review's and the recorder's
/// facts. Null when the slice has no such agent.
PerspectiveCamera? worldCamera(Runtime rt, CameraView view) {
  if (rt.slice.agent(view.agent) == null) return null;
  mirrorWorld(rt.world.worldInto(view.agent, _cameraWorld));
  final c = telltaleCamera(_cameraWorld, fieldOfView: view.fovDegrees);
  return PerspectiveCamera(
    position: c.eye,
    target: c.target,
    up: c.up,
    fovRadiansY: view.fovDegrees * fovRadiansPerDegree,
    fovNear: view.near,
    fovFar: view.far,
  );
}

final _cameraWorld = Matrix4.zero();

/// A world matrix into the `.fscene` frame, in place: Z · M · Z with
/// Z = diag(1, 1, −1, 1) (row 2 and column 2 negated), which is the matrix
/// of the translation (x, y, −z) and the rotation (−x, −y, z, w) the
/// binding places a node with.
void mirrorWorld(Matrix4 world) {
  final m = world.storage;
  m[2] = -m[2];
  m[6] = -m[6];
  m[14] = -m[14];
  m[8] = -m[8];
  m[9] = -m[9];
  m[11] = -m[11];
}
