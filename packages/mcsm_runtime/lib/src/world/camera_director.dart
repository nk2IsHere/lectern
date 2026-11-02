import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_math/libm.dart' as libm;
import 'package:mcsm_snap/mcsm_snap.dart';

import '../core/runtime.dart';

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
    2 * libm.atan(43.26661682128906 / (2 * focalLength)) * 180 / math.pi;

/// The camera to render with: the agent and its field of view in degrees.
class CameraView {
  const CameraView(
    this.agent,
    this.fovDegrees, {
    this.near = defaultNear,
    this.far = defaultFar,
  });
  final String agent;
  final double fovDegrees;

  /// The camera's "Clip Plane - Near" / "Clip Plane - Far" (Camera +0x174 /
  /// +0x178, setters 0x5f38d0 / 0x5f3930), the projection's planes
  /// (0x5f4320).
  final double near, far;

  /// module_camera's clip planes as Project.lua sets them.
  static const defaultNear = 0.25, defaultFar = 600.0;
}

/// Follows the scene agent's `Active Camera` (case-insensitive agent lookup)
/// and computes the camera's field of view, times `Field of View Scale`:
/// - with a current lens (CameraLens.lua): fToFov(focal length). Activating
///   the camera or its lens takes the lens's default focal length, clamped to
///   its zoom range (InitFocalLength). A later change of `Lens - Focal Length`
///   on the current camera is a zoom fraction, clamped to [0, 1] (to 0 on a
///   fixed lens), along the zoom range (OnFocalLengthChange → SetFocalLength);
/// - else `Field of View`.
///
/// The axis the engine applies the FOV on is unproven (rendered as vertical).
class CameraDirector {
  CameraDirector(this._rt);
  final Runtime _rt;
  CameraView? current;

  /// Log `camera` events (the game session logs its scene camera instead).
  bool logChanges = true;
  String? _missing;

  /// The current camera's zoom fraction since its activation, if changed.
  double? _zoom;
  Object? _lens;

  /// A snapshot of the director's state.
  void snapWrite(SnapWriter w) {
    final c = current;
    w.boolean(c != null);
    if (c != null) {
      w
        ..str(c.agent)
        ..f64(c.fovDegrees)
        ..f64(c.near)
        ..f64(c.far);
    }
    w
      ..boolean(logChanges)
      ..strOrNull(_missing)
      ..f64OrNull(_zoom)
      ..value(_lens);
  }

  void snapRead(SnapReader r) {
    current = r.boolean()
        ? CameraView(r.str(), r.f64(), near: r.f64(), far: r.f64())
        : null;
    logChanges = r.boolean();
    _missing = r.strOrNull();
    _zoom = r.f64OrNull();
    _lens = r.value();
  }

  /// A property change (a key callback): `Lens - Focal Length` on the current
  /// camera sets its zoom fraction.
  void onProperty(String agent, String key, Object? value) {
    if (key != 'Lens - Focal Length' || value is! num) return;
    if (current?.agent.toLowerCase() != agent.toLowerCase()) return;
    _zoom = value.toDouble();
  }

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
    final lens = _value(agent.name, 'Lens - Current Lens');
    if (current?.agent != agent.name || lens != _lens) _zoom = null;
    _lens = lens;
    final view = CameraView(
      agent.name,
      _fov(agent.name),
      near:
          _num(_value(agent.name, 'Clip Plane - Near')) ??
          CameraView.defaultNear,
      far:
          _num(_value(agent.name, 'Clip Plane - Far')) ?? CameraView.defaultFar,
    );
    if (logChanges && current?.agent != view.agent) {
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
        final zoom = _zoom;
        f = zoom == null
            ? f.clamp(lo.toDouble(), hi.toDouble())
            : lo + (hi - lo) * zoom.clamp(0.0, lo == hi ? 0.0 : 1.0);
      }
      return fovForFocalLength(f) * scale;
    }
    return (_num(_value(cam, 'Field of View')) ?? 60) * scale;
  }

  static double? _num(Object? v) => v is num ? v.toDouble() : null;
}
