import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';

import 'runtime.dart';

/// The camera agent an `Active Camera` value names: the part after the last
/// `:` (`"<chore>:<camera>"`, INFERRED REPORT-scenario open question 6).
String? cameraAgentName(Object? activeCamera) {
  if (activeCamera is! String || activeCamera.isEmpty) return null;
  final name = activeCamera.substring(activeCamera.lastIndexOf(':') + 1);
  return name.isEmpty ? null : name;
}

/// CameraLens.lua `fToFov`: 2·deg(atan(kImagePlaneDiagonal / 2f)), with the
/// 35 mm full-frame diagonal 43.2666 mm.
double fovForFocalLength(double focalLength) =>
    2 * math.atan(43.26661682128906 / (2 * focalLength)) * 180 / math.pi;

/// The camera to render with: the agent and its field of view in degrees.
class CameraView {
  const CameraView(this.agent, this.fovDegrees);
  final String agent;
  final double fovDegrees;
}

/// Follows the scene agent's `Active Camera` (case-insensitive agent lookup)
/// and computes the camera's field of view: from its current lens when it has
/// one (CameraLens.lua: `Field of View` = fToFov(the lens's default focal
/// length, clamped to its zoom range)), else `Field of View`; times
/// `Field of View Scale`. The axis the engine applies the FOV on is unproven
/// (rendered as vertical).
class CameraDirector {
  CameraDirector(this._rt);
  final Runtime _rt;
  CameraView? current;
  String? _missing;

  Object? _value(String agent, String key) {
    final p = _rt.properties(agent);
    return p.has(key) ? p[key] : _rt.slice.agentValue(agent, key);
  }

  CameraView? update() {
    final scene = _rt.scene.sceneAgent;
    if (scene == null) return current;
    final name = cameraAgentName(_rt.properties(scene)['Active Camera']);
    if (name == null) return current;
    final agent = _rt.slice.agent(name);
    if (agent == null) {
      if (_missing != name) {
        _missing = name;
        _rt.log.add(_rt.time, 'warning', {'what': 'no camera agent $name'});
      }
      return current;
    }
    _missing = null;
    final view = CameraView(agent.name, _fov(agent.name));
    if (current?.agent != view.agent) {
      _rt.log.add(_rt.time, 'camera', {'name': view.agent});
    }
    return current = view;
  }

  double _fov(String cam) {
    final scale = _num(_value(cam, 'Field of View Scale')) ?? 1;
    final lens = switch (_value(cam, 'Lens - Current Lens')) {
      final String f => f,
      {'file': final String f} => f,
      _ => null,
    };
    final p = lens == null || lens.isEmpty ? null : _rt.slice.prop(lens);
    final focal = _num(p?[symbolOf('Lens Definition - Default Focal Length')]);
    if (focal != null) {
      var f = focal;
      if (p?[symbolOf('Lens Definition - Zoom Range')] case {
        'min': final num lo,
        'max': final num hi,
      }) {
        f = f.clamp(lo.toDouble(), hi.toDouble());
      }
      return fovForFocalLength(f) * scale;
    }
    return (_num(_value(cam, 'Field of View')) ?? 60) * scale;
  }

  static double? _num(Object? v) => v is num ? v.toDouble() : null;
}
