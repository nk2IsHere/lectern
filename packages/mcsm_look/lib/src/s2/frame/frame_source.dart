import 'dart:typed_data';

import '../constant_block.dart';

/// One agent of the frame's scenes as S2's renderer reads it: its keys
/// (render, material, light and post properties), world transform,
/// visibility and the meshes it draws.
class S2SceneAgent {
  const S2SceneAgent({
    required this.name,
    required this.keys,
    required this.position,
    required this.rotation,
    required this.world,
    this.visible = true,
    this.meshes = const [],
    this.bones,
  });
  final String name;
  final S2KeyValue keys;

  /// World position and unit rotation quaternion (x, y, z, w).
  final List<double> position, rotation;

  /// The world matrix (16 floats, column-major as the runtime keeps it).
  final Float32List world;

  /// Whether the agent draws ("Runtime: Visible" and not hidden).
  final bool visible;

  /// The mesh stems it draws (`meshes/<stem>.s2vtx`).
  final List<String> meshes;

  /// The skeleton's skinning matrices for [mesh], when the agent is posed
  /// (three rows of four floats per bone in the mesh's bone order); null for
  /// a rigid agent.
  final Float32List? Function(String mesh)? bones;
}

/// The camera the frame shows: its agent and keys, world placement, field
/// of view (degrees, the game's) and clip planes.
class S2CameraState {
  const S2CameraState({
    required this.agent,
    required this.keys,
    required this.position,
    required this.rotation,
    required this.fovDegrees,
    required this.near,
    required this.far,
  });
  final String agent;
  final S2KeyValue keys;
  final List<double> position, rotation;
  final double fovDegrees, near, far;
}

/// What one S2 frame is built from: the shown camera, the scene agent's
/// keys, every agent of the frame's scenes, and the frame's time step.
/// The headless session and the player's replica both supply it.
abstract interface class S2FrameSource {
  S2CameraState? get camera;

  /// The scene agent's keys (fog, post, HBAO and glow settings).
  S2KeyValue get sceneKeys;
  Iterable<S2SceneAgent> get agents;

  /// The frame's game-time step in seconds (scaled by the time scale).
  double get step;
}
