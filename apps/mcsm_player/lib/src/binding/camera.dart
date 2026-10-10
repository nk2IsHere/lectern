import 'package:flutter_scene/scene.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:vector_math/vector_math.dart';

import 'scene_binding.dart';

/// `module_camera.prop`'s clip planes (`Project.lua` sets far 600, near 0.25).
const cameraNear = 0.25, cameraFar = 600.0;

/// A flutter_scene camera for [view]: the camera agent's world transform (it
/// looks along local −Z, +Y up) and the director's field of view (taken as
/// vertical, unproven). Null when the agent has no node.
PerspectiveCamera? sceneCamera(SceneBinding binding, CameraView view) {
  final node = binding.agentNode(view.agent);
  if (node == null) return null;
  final c = telltaleCamera(node.globalTransform, fieldOfView: view.fovDegrees);
  return PerspectiveCamera(
    position: c.eye,
    target: c.target,
    up: c.up,
    fovRadiansY: c.fovDegrees * degrees2Radians,
    fovNear: cameraNear,
    fovFar: cameraFar,
  );
}
