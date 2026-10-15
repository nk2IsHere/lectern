import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';

import 'scene_binding.dart';

/// `module_camera.prop`'s clip planes (`Project.lua` sets far 600, near 0.25);
/// a camera's own keys override them ([CameraView.near], [CameraView.far]).
const cameraNear = CameraView.defaultNear, cameraFar = CameraView.defaultFar;

/// The exe's projection angle per degree of `Field of View × Field of View
/// Scale` (0x5f4320: × π/240 = 0.0130899698, a vertical angle;
/// research/2026-10-11/sp3f/REPORT-camera-fov.md §1.2).
const fovRadiansPerDegree = math.pi / 240;

/// A flutter_scene camera for [view]: the camera agent's world transform (it
/// looks along local −Z, +Y up) and the director's FoV × scale, rendered as
/// the exe does: a vertical angle of FoV × π/240, between the camera's own
/// clip planes (0x5f4320). Null when the agent has no node.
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
