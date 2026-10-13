import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:vector_math/vector_math.dart';

import 'light.dart';
import 'lighting.dart';
import 'probes.dart';
import 'scene_look.dart';

/// One render object × light group: the exe keeps one light-env state and
/// BufferLights per pair (render object +0x2cc, stride 0xd0).
class LookObject {
  LookObject(this.agent, this.group, {required this.lightmapped});
  final String agent, group;
  final bool lightmapped;

  /// Telltale-frame bounding sphere this frame (state +0x98/+0xa4).
  Vector3 center = Vector3.zero();
  double radius = 0;

  /// Last frame's slot-0 light (×10 hysteresis).
  TtLight? previousSlot0;

  // The probe sample's cache: re-sampled past √0.001 of motion (0x6a8570).
  Vector3? _probePoint;
  int _probeCell = 0;
  List<Vector3>? _probeSh;
}

/// One frame of S1's per-object lighting over the slice: the scene's light
/// agents (keys re-read each frame), the scene look, the agents' looks and
/// the LightEnv probes.
class LookFrame {
  LookFrame(this.slice, this.valueOf, {this.probes, this.versionOf})
    : lights = readLights(slice, valueOf),
      scene = SceneLook.read(slice, valueOf);

  /// An agent's property version (its sets' latest change, perf spec R3):
  /// a look is re-read only when it moved. Null: every agent's look is
  /// re-read each frame.
  final int Function(String agent)? versionOf;
  final _versions = <String, int>{};

  final SliceIndex slice;
  final ValueOf valueOf;
  final ProbeSet? probes;
  final List<TtLight> lights;
  SceneLook scene;
  final _agents = <String, AgentLook>{};

  AgentLook agent(String name) => _agents.putIfAbsent(name, () {
    if (versionOf case final v?) _versions[name] = v(name);
    return AgentLook.read(name, valueOf);
  });

  /// Re-reads every light's keys, the scene look and the agents' looks (once
  /// per frame, before [solve]): chores key them (`Light Dimmer` in
  /// cs_treeHouse_1; fog and Render Diffuse Color in other treehouse chores).
  void refresh() {
    for (final l in lights) {
      refreshLight(l, (k) => valueOf(l.name, k));
    }
    scene = SceneLook.read(slice, valueOf);
    // Agents' render keys too (fog override, colours, constant alpha, alpha
    // ref, LightEnv): chores key them. With versions, only the agents whose
    // properties changed are re-read.
    final v = versionOf;
    if (v == null) {
      _agents.clear();
    } else {
      _agents.removeWhere((name, _) => v(name) != _versions[name]);
    }
  }

  /// [o]'s BufferLights this frame; [lightEnvPoint] is its `Render LightEnv
  /// Node` position (Telltale frame) when it has LightEnv.
  ObjectLighting solve(LookObject o, {Vector3? lightEnvPoint}) {
    final a = agent(o.agent);
    List<Vector3>? env;
    final p = probes;
    if (p != null &&
        lightEnvPoint != null &&
        scene.lightEnvEnabled &&
        a.lightEnv) {
      final last = o._probePoint;
      if (last == null ||
          (lightEnvPoint - last).length2 > 0.001 ||
          o._probeSh == null) {
        final s = p.sample(lightEnvPoint, start: o._probeCell);
        o
          .._probePoint = lightEnvPoint.clone()
          .._probeCell = s.cell
          .._probeSh = s.sh;
      }
      env = lightEnvConstants(
        o._probeSh!,
        intensity: scene.lightEnvIntensity,
        saturation: scene.lightEnvSaturation,
        tint: scene.lightEnvTint,
        agentIntensity: a.lightEnvIntensity,
      );
    }
    final r = lightObject(
      lights: lights.where((l) => l.groups.contains(o.group)),
      center: o.center,
      radius: math.max(o.radius, 0),
      lightmapped: o.lightmapped,
      previousSlot0: o.previousSlot0,
      sceneAmbient: scene.ambient,
      lightEnvSh: env,
    );
    o.previousSlot0 = r.slot0;
    return r;
  }
}
