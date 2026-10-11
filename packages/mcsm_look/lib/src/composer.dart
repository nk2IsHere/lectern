import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

/// The active camera as the composer sees it (Telltale frame): world
/// position, world rotation and FOV × FOV scale in degrees.
/// [lightComposeOn] is the camera's `CamLightComposer - Light Compose On` key
/// when it has one.
class ComposerCamera {
  ComposerCamera(
    this.name,
    this.position,
    this.rotation,
    this.fovDegrees, {
    this.lightComposeOn,
  });
  final String name;
  final Vector3 position;
  final Quaternion rotation;
  final double fovDegrees;
  final bool? lightComposeOn;
}

typedef _Q = (double, double, double, double); // x, y, z, w
typedef _V = (double, double, double);

/// S1's camera light composer: LightComposerCommon.lua +
/// LightComposerCamera.lua + CameraCutDetector.lua, frame-stepped. A port of
/// research/2026-10-10/sp3e/composer/composer_ref.py (REPORT-look-re §5), in
/// doubles like the reference.
///
/// Per frame call [update] with the active camera, then [consumeFrame] when
/// the frame would be presented: while [renderHold] > 0 the exe draws nothing
/// (RenderDelay), so the previous frame stays on screen.
class LightComposer {
  LightComposer({
    required Vector3 rigPosition,
    required Quaternion rigRotation,
    this.keyClamp = 110,
    this.fillClamp = 80,
    this.cutSpeed = 150,
    this.detectorSpeed = 25,
    this.onByDefault = true,
  }) : _pos = (rigPosition.x, rigPosition.y, rigPosition.z),
       _quat = (rigRotation.x, rigRotation.y, rigRotation.z, rigRotation.w);

  /// `CamLightComposer - Key/Fill Clamp Angle Degrees` and `- Cam Cut
  /// Detection Velocity Units/Second` (the rig's props).
  final double keyClamp, fillClamp, cutSpeed;

  /// Prefs "Camera Cut Detection Speed" (project_settings.prop: 25).
  final double detectorSpeed;
  final bool onByDefault;

  _V _pos;
  _Q _quat;

  Vector3 get rigPosition => Vector3(_pos.$1, _pos.$2, _pos.$3);
  Quaternion get rigRotation =>
      Quaternion(_quat.$1, _quat.$2, _quat.$3, _quat.$4);

  // CameraCutDetector.lua.
  ComposerCamera? _cdCur;
  _V? _cdLastPos;
  _V? _cdLastFwd;
  double? _cdLastFov;
  ComposerCamera? _cdPending;
  double _lastCutSpeed = 9999999.0;
  bool _registered = false;
  String? _active;

  // LightComposerCommon.lua / LightComposerCamera.lua.
  ComposerCamera? _lcCur;
  bool _on = false;
  _Q? _lastAdjusted;
  _Q? _preAdjust;

  // Engine.
  int _renderDelay = 0;
  final _dt = <double>[];

  /// Frames still held unrendered (RenderDelay's `gDelay`).
  int get renderHold => _renderDelay;

  /// One presented frame (0x655a90): false when it is held unrendered.
  bool consumeFrame() {
    if (_renderDelay > 0) {
      _renderDelay -= 1;
      return false;
    }
    return true;
  }

  /// One frame: [camera] is the active camera after the runtime moved, [dt]
  /// the frame time.
  void update(ComposerCamera camera, double dt) {
    _dt.add(dt);
    if (_dt.length > 64) _dt.removeAt(0);
    if (_registered && camera.name != _active) _onCameraActivate(camera);
    _active = camera.name;
    // The pending CacheCamera thread resumes once rendering does.
    if (_cdPending != null && _renderDelay <= 0) {
      final c = _cdPending!.name == camera.name ? camera : _cdPending!;
      _cdPending = null;
      _onCameraActivate(c, cached: true);
    }
    _postUpdate(camera);
  }

  double _avgFrameTime() {
    final nz = _dt.where((d) => d > 0).toList();
    return nz.isEmpty ? 0 : nz.reduce((a, b) => a + b) / nz.length;
  }

  bool _checkForCut(ComposerCamera cam, double threshold) {
    final last = _cdLastPos, fwd = _cdLastFwd, fov = _cdLastFov;
    if (last == null || fwd == null || fov == null) return false;
    final p = cam.position;
    final d = math.sqrt(
      math.pow(p.x - last.$1, 2) +
          math.pow(p.y - last.$2, 2) +
          math.pow(p.z - last.$3, 2),
    );
    final speed = d / _avgFrameTime();
    if (threshold <= speed) {
      _lastCutSpeed = speed;
      return true;
    }
    final f = _forward(_q(cam.rotation));
    final ang = math.acos(_clamp(_dot(f, fwd), -1.0, 1.0)) * 180 / math.pi;
    if (cam.fovDegrees / 2 + fov / 2 < ang) {
      _lastCutSpeed = 999999.0;
      return true;
    }
    return false;
  }

  void _cdUpdateCamera(ComposerCamera cam) {
    if (_cdCur != null && cam.name == _cdCur!.name) {
      final p = cam.position;
      _cdLastPos = (p.x, p.y, p.z);
      _cdLastFwd = _forward(_q(cam.rotation));
      _cdLastFov = cam.fovDegrees;
    }
  }

  void _onCameraActivate(ComposerCamera cam, {bool cached = false}) {
    _cdPending = null; // ThreadKill
    if (_cdCur != null && cam.name == _cdCur!.name) return;
    if (!cached) {
      _renderDelay = math.max(_renderDelay, 4); // RenderDelay(4)
      _cdPending = cam; // CacheCamera waits for RenderIsRendering()
      return;
    }
    var cut = true;
    if (_cdCur != null) cut = _checkForCut(cam, detectorSpeed);
    _cdCur = cam;
    _lcOnCut(cam, cut);
    _cdUpdateCamera(cam);
  }

  void _postUpdate(ComposerCamera camera) {
    if (!_registered) {
      _registered = true; // AddCameraActivateCallbacks, once
      _onCameraActivate(camera);
      return;
    }
    final cur = _cdCur;
    if (cur != null && _cdPending == null) {
      final c = cur.name == camera.name ? camera : cur;
      _cdCur = c;
      final cut = _checkForCut(c, detectorSpeed);
      _cdUpdateCamera(c);
      if (cut) _lcOnCut(c, true);
    }
  }

  bool _composingOn() {
    final c = _lcCur;
    if (c == null) return false;
    if (onByDefault && c.lightComposeOn == null) return true;
    return c.lightComposeOn == true;
  }

  void _updateAllRigs() {
    if (cutSpeed <= _lastCutSpeed) _camUpdateRig(_lcCur!);
  }

  void _start() {
    if (_on) return;
    _updateAllRigs();
    _on = true;
  }

  void _stop() {
    if (!_on) return;
    _on = false;
    if (_lastAdjusted != null && _qCompare(_lastAdjusted!, _quat)) {
      _quat = _preAdjust!;
    }
    _lastAdjusted = null;
  }

  void _lcOnCut(ComposerCamera cam, bool cut) {
    if (_lcCur == null || cam.name != _lcCur!.name) {
      if (_lcCur != null) _stop();
      _lcCur = cam;
      if (!_on && _composingOn()) _start();
    } else {
      _lcCur = cam;
    }
    if (cut && _on) _updateAllRigs();
  }

  void _camUpdateRig(ComposerCamera cam) {
    if (_lastAdjusted != null && _qCompare(_lastAdjusted!, _quat)) {
      _quat = _preAdjust!;
      _lastAdjusted = null;
    }
    final p = cam.position;
    _pos = (p.x, p.y, p.z);
    final cf = _forward(_q(cam.rotation));
    final cxz = _norm((cf.$1, 0.0, cf.$3));
    final rf = _forward(_quat);
    final rxz = _norm((rf.$1, 0.0, rf.$3));
    final dot = _clamp(_dot(cxz, rxz), -1.0, 1.0);
    final angle = math.acos(dot.abs());
    final facingFill = dot < 0.0;
    final thresh = (facingFill ? fillClamp : keyClamp) * math.pi / 180;
    if (!(thresh < angle)) return;
    _preAdjust = _quat;
    final amount = (thresh - angle) * 180 / math.pi; // negative
    final positive = _cross(cxz, rxz).$2 > 0.0;
    _quat = _mul(
      _quat,
      _axis(
        (0, 1, 0),
        (positive && !facingFill) || (!positive && facingFill)
            ? amount
            : -amount,
      ),
    );
    // Not a tool build, not editor mode: the two nudges.
    _quat = _mul(_quat, _axis((1, 0, 0), 0.0012344999704509974));
    _quat = _mul(_quat, _axis((0, 0, 1), 0.0012344999704509974));
    _lastAdjusted = _quat;
  }
}

// ---- the exe's maths (composer_ref.py header).
const _deg2rad = 0.01745329238474369; // float32 at 0xc33c6c

_Q _q(Quaternion q) => (q.x, q.y, q.z, q.w);

_Q _mul(_Q a, _Q b) => (
  a.$4 * b.$1 + a.$1 * b.$4 + a.$2 * b.$3 - a.$3 * b.$2,
  a.$4 * b.$2 + a.$2 * b.$4 + a.$3 * b.$1 - a.$1 * b.$3,
  a.$4 * b.$3 + a.$3 * b.$4 + a.$1 * b.$2 - a.$2 * b.$1,
  a.$4 * b.$4 - a.$1 * b.$1 - a.$2 * b.$2 - a.$3 * b.$3,
);

_Q _axis(_V axis, double deg) {
  final h = deg * _deg2rad * 0.5;
  final s = math.sin(h);
  final x = axis.$1 * s, y = axis.$2 * s, z = axis.$3 * s, w = math.cos(h);
  final n2 = x * x + y * y + z * z + w * w;
  if (n2 - 1e-20 >= 0) {
    final k = 1 / math.sqrt(n2);
    return (x * k, y * k, z * k, w * k);
  }
  return (0, 0, 0, 1);
}

/// 0x675a00: v + w·t + q × t with t = 2·q × v.
_V _rot(_Q q, _V v) {
  final tx = 2 * (q.$2 * v.$3 - q.$3 * v.$2);
  final ty = 2 * (q.$3 * v.$1 - q.$1 * v.$3);
  final tz = 2 * (q.$1 * v.$2 - q.$2 * v.$1);
  return (
    v.$1 + q.$4 * tx + (q.$2 * tz - q.$3 * ty),
    v.$2 + q.$4 * ty + (q.$3 * tx - q.$1 * tz),
    v.$3 + q.$4 * tz + (q.$1 * ty - q.$2 * tx),
  );
}

_V _forward(_Q q) => _rot(q, (0.0, 0.0, 1.0));

_V _norm(_V v) {
  final n2 = v.$1 * v.$1 + v.$2 * v.$2 + v.$3 * v.$3;
  if (n2 - 1e-20 >= 0) {
    final n = math.sqrt(n2);
    return (v.$1 / n, v.$2 / n, v.$3 / n);
  }
  return v;
}

double _dot(_V a, _V b) => a.$1 * b.$1 + a.$2 * b.$2 + a.$3 * b.$3;
_V _cross(_V a, _V b) => (
  a.$2 * b.$3 - a.$3 * b.$2,
  a.$3 * b.$1 - a.$1 * b.$3,
  a.$1 * b.$2 - a.$2 * b.$1,
);
double _clamp(double x, double lo, double hi) =>
    x < lo ? lo : (x > hi ? hi : x);

/// Stands in for VectorCompare(AgentGetRot): |a − b|² < 1e-8.
bool _qCompare(_Q a, _Q b) =>
    math.pow(a.$1 - b.$1, 2) +
        math.pow(a.$2 - b.$2, 2) +
        math.pow(a.$3 - b.$3, 2) +
        math.pow(a.$4 - b.$4, 2) <
    1e-8;
