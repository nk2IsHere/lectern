// The drawn camera, the Graphics options and the colours of the frame that
// the player scripts ask for. They change the drawn frame alone and go back
// with the session (docs/areas/player.md, "Player scripts").
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:mcsm_game/mcsm_game.dart' show CameraCurve, CameraShift;

import 'player_scripts.dart';

/// The easing of `Player.Camera.Ease`.
typedef CameraEase = ({
  double seconds,
  CameraCurve curve,
  double distance,
  double angle,
});

/// The colours of `Player.Look.Grade`.
final class FrameGrade {
  const FrameGrade({
    this.exposure = 0,
    this.contrast = 1,
    this.saturation = 1,
    this.tint = const Color(0xFFFFFFFF),
  });

  /// Stops of light.
  final double exposure;
  final double contrast, saturation;
  final Color tint;
}

/// The matrix of a colour filter for [g] and then the share [fade] of the
/// colour [to].
List<double> gradeMatrix(FrameGrade g, double fade, Color to) {
  // The frame has the display's values, whose light goes by a power of 2.2.
  final gain = math.pow(2, g.exposure / 2.2) * g.contrast;
  final lift = (1 - g.contrast) * 127.5;
  const luma = [0.2126, 0.7152, 0.0722];
  final tint = [g.tint.r, g.tint.g, g.tint.b], end = [to.r, to.g, to.b];
  return [
    for (var row = 0; row < 3; row++) ...[
      for (var col = 0; col < 3; col++)
        ((row == col ? g.saturation : 0) + (1 - g.saturation) * luma[col]) *
            gain *
            tint[row] *
            (1 - fade),
      0,
      lift * tint[row] * (1 - fade) + end[row] * 255 * fade,
    ],
    0, 0, 0, 1, 0, //
  ];
}

/// The frame as one script asks for it.
final class RunLook {
  CameraShift? offset;
  CameraEase? ease;

  /// The Graphics options by their key. The value null is the default.
  final options = <String, String?>{};
  FrameGrade? grade;

  /// The share of [fadeColor] now and at the end, and its change per second.
  double fade = 0, fadeTo = 0, _rate = 0;
  Color fadeColor = const Color(0xFF000000);

  /// Goes to the share [to] of the colour within [seconds].
  void fadeIn(double seconds, double to) {
    fadeTo = to;
    _rate = seconds <= 0 ? 0 : (to - fade).abs() / seconds;
    if (seconds <= 0) fade = to;
  }
}

/// What the scripts together ask for. Of two mods that change the same thing
/// the higher one in the order decides.
final class ScriptLook {
  final _runs = <ScriptRun, RunLook>{};
  bool _changed = false, _aiming = false;
  CameraShift? _shift;
  Map<String, String?> _options = const {};

  /// The look of [r], which is about to change.
  RunLook change(ScriptRun r) {
    _changed = true;
    return _runs[r] ??= RunLook();
  }

  /// Takes back what [r] asked for from the next frame on.
  void drop(ScriptRun r) {
    if (_runs.remove(r) != null) _changed = true;
  }

  /// Takes everything back in the session [s].
  void reset(ScriptSession? s) {
    _runs.clear();
    _changed = _aiming = false;
    _shift = null;
    _options = const {};
    s?.controls
      ?..camera(null)
      ..options(const {})
      ..colors(null);
  }

  /// Applies the look to [s] for a frame of [dt] seconds. The last of [runs]
  /// is the highest.
  void apply(ScriptSession s, List<ScriptRun> runs, double dt) {
    if (_runs.isEmpty && !_changed) return;
    final faded = _stepFades(dt);
    if (_shift != null || _changed) {
      final aiming = _aiming;
      // alloc: only while a mod moves the camera
      _aiming = s.aiming;
      if (_aiming != aiming && !_changed) {
        _shift = _shift?.aimed(_aiming);
        s.controls.camera(_shift);
      }
    }
    if (_changed || faded) _send(s, runs);
  }

  // alloc-cold: a change that a mod asks for.
  void _send(ScriptSession s, List<ScriptRun> runs) {
    CameraShift? offset;
    CameraEase? ease;
    FrameGrade? grade;
    RunLook? fade;
    final options = <String, String?>{};
    for (final r in runs) {
      final l = r.plays ? _runs[r] : null;
      if (l == null) continue;
      offset = l.offset ?? offset;
      ease = l.ease ?? ease;
      grade = l.grade ?? grade;
      if (l.fade > 0) fade = l;
      options.addAll(l.options);
    }
    if (_changed) {
      _shift = offset == null && ease == null
          ? null
          : CameraShift(
              right: offset?.right ?? 0,
              up: offset?.up ?? 0,
              forward: offset?.forward ?? 0,
              yaw: offset?.yaw ?? 0,
              pitch: offset?.pitch ?? 0,
              roll: offset?.roll ?? 0,
              fov: offset?.fov ?? 0,
              easeSeconds: ease?.seconds ?? 0,
              curve: ease?.curve ?? CameraCurve.smooth,
              distance: ease?.distance ?? 0,
              angle: ease?.angle ?? 0,
              aiming: _aiming,
            );
      s.controls.camera(_shift);
      if (!mapEquals(options, _options)) {
        s.controls.options(_options = options);
      }
    }
    _changed = false;
    s.controls.colors(
      grade == null && fade == null
          ? null
          : gradeMatrix(
              grade ?? const FrameGrade(),
              fade?.fade ?? 0,
              fade?.fadeColor ?? const Color(0xFF000000),
            ),
    );
  }

  bool _stepFades(double dt) {
    var moved = false;
    for (final l in _runs.values) {
      if (l.fade == l.fadeTo) continue;
      final by = l._rate * dt;
      l.fade = l.fade < l.fadeTo
          ? math.min(l.fadeTo, l.fade + by)
          : math.max(l.fadeTo, l.fade - by);
      moved = true;
    }
    return moved;
  }
}
