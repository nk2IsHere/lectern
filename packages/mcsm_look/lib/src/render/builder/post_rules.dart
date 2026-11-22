import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';

/// Which of S2's post passes run this frame and FX_PostColor's features,
/// from the scene's and the shown camera's keys and the render settings
/// (formats/s2/frame.md "Which post passes run").
class PostChoice {
  PostChoice._(this.dof, this.dofQuality, this.motionBlur, this.bokeh);

  /// The new depth of field: the camera's "Depth Of Field Enabled", else
  /// the scene's "FX DOF Enabled", with DOF quality on (the maxes clamp to
  /// at least 0.01 each, so their sum always passes the 1e-6 test).
  final bool dof;

  /// "Render - DOF Quality" (1–3) when [dof].
  final int dofQuality;

  /// FX_MotionBlur: the camera's motion blur on and not delayed, and the
  /// camera within its movement and rotation thresholds since last frame.
  final bool motionBlur;

  /// Bokeh after the depth of field: the camera's "Use Bokeh" with Bokeh
  /// quality on.
  final bool bokeh;

  /// The target size fraction of the depth of field's half passes by
  /// quality: 0.25, 0.5, 0.75.
  double get dofFraction => switch (dofQuality) {
    1 => 0.25,
    3 => 0.75,
    _ => 0.5,
  };

  static PostChoice of(
    KeyValue scene,
    KeyValue camera,
    RenderPrefs prefs, {
    bool motionAllowed = true,
  }) {
    final dof =
        prefs.dofQuality != 0 &&
        (keyBool(camera, 'Depth Of Field Enabled', false) ||
            keyBool(scene, 'FX DOF Enabled', false));
    final motion =
        motionAllowed &&
        keyBool(camera, 'FX Motion Blur Enabled', false) &&
        !keyBool(camera, 'FX Delay Motion Blur', false);
    return PostChoice._(
      dof,
      dof ? prefs.dofQuality.clamp(1, 3) : 0,
      motion,
      dof && prefs.bokehQuality != 0 && keyBool(camera, 'Use Bokeh', false),
    );
  }

  /// FX_PostColor's static features: the tonemaps, levels, radial blur,
  /// vignette tint and the depth of field with its quality.
  List<String> postColorFeatures(KeyValue scene, KeyValue camera) {
    final out = <String>[];
    final tonemap = keyBool(scene, 'FX Tonemap Enabled', false);
    if (tonemap) out.add('POST_TONEMAP');
    final intensity = keyFloat(scene, 'FX Tonemap Intensity', 0);
    if (intensity > 0.01) out.add('POST_TONEMAP_INTENSITY');
    if (tonemap && keyEnum(scene, 'FX Tonemap Type', 0) == 2) {
      out.add('POST_TONEMAP_FILMIC');
    }
    if (keyBool(scene, 'FX Tonemap RGB Enabled', false)) {
      out.add('POST_TONEMAP_RGB');
    }
    if (dof &&
        (keyBool(scene, 'FX Tonemap DOF Enabled', false) ||
            keyBool(scene, 'FX Tonemap RGB DOF Enabled', false))) {
      out.add('POST_TONEMAP_DOF');
    }
    final black = keyFloat(scene, 'FX Levels Black Point', 0);
    final white = keyFloat(scene, 'FX Levels White Point', 1);
    final levels = keyFloat(scene, 'FX Levels Intensity', 1);
    if (keyBool(scene, 'FX Levels Enabled', false) &&
        (black != 0 || white != 1 || levels != 1)) {
      out.add('POST_LEVELS');
    }
    if (keyBool(camera, 'FX Radial Blur Enabled', false)) {
      out.add('POST_RADIAL_BLUR');
    }
    if (keyBool(scene, 'FX Vignette Tint Enabled', false)) {
      out.add('POST_VIGNETTE_TINT');
    }
    if (dof) {
      out.add('POST_NEW_DEPTH_OF_FIELD');
      out.add(switch (dofQuality) {
        1 => 'POST_NEW_DEPTH_OF_FIELD_LOW_QUALITY',
        3 => 'POST_NEW_DEPTH_OF_FIELD_HIGH_QUALITY',
        _ => 'POST_NEW_DEPTH_OF_FIELD_MEDIUM_QUALITY',
      });
    }
    if (bokeh) out.add('POST_BOKEH');
    return out;
  }
}

/// Whether the shown camera's motion this frame lets motion blur draw, as
/// Minecraft2.exe asks once a frame (formats/s2/frame.md "Which post passes
/// run"): not on a frame whose camera is another agent than last frame's;
/// not when it moved further than its movement threshold since the last
/// frame; not when its forward axis turned away, or turned by more than its
/// rotation threshold as a 1/30 s frame would see it (1 − cos of the turn,
/// over the frame's step, times 1/30, against 1 − cos of the threshold).
/// A frame on another camera keeps the last place and axis, so its next
/// frame measures from them.
class MotionBlurGate {
  String? _camera;
  // alloc: once per gate
  final _place = Float64List(3), _axis = Float64List(3);
  bool _has = false;

  bool allow(
    String camera,
    KeyValue keys,
    List<double> position,
    List<double> rotation,
    double step,
  ) {
    if (camera != _camera) {
      _camera = camera;
      return false;
    }
    var on = true;
    if (_has &&
        keyBool(keys, 'FX Motion Blur Movement Threshold Enabled', false)) {
      final dx = ucrt.r32(_place[0] - position[0]);
      final dy = ucrt.r32(_place[1] - position[1]);
      final dz = ucrt.r32(_place[2] - position[2]);
      final d = math.sqrt(ucrt.r32(ucrt.r32(dx * dx + dy * dy) + dz * dz));
      if (d > keyFloat(keys, 'FX Motion Blur Movement Threshold', 8)) {
        on = false;
      }
    }
    // The forward axis: the rotation of (0, 0, 1), normalised.
    final x = rotation[0], y = rotation[1], z = rotation[2], w = rotation[3];
    var fx = 2 * (x * z + w * y), fy = 2 * (y * z - w * x);
    var fz = 1 - 2 * (x * x + y * y);
    final len = math.sqrt(fx * fx + fy * fy + fz * fz);
    if (len > 0) {
      fx /= len;
      fy /= len;
      fz /= len;
    }
    if (_has &&
        keyBool(keys, 'FX Motion Blur Rotation Threshold Enabled', false)) {
      var limit = keyFloat(keys, 'FX Motion Blur Rotation Threshold', 12).abs();
      if (limit > 180) limit = 180;
      final cosine = 1 - math.cos(limit * math.pi / 180);
      final dot = fx * _axis[0] + fy * _axis[1] + fz * _axis[2];
      if (dot < 0) {
        on = false;
      } else if ((1 - dot).abs() / step * (1 / 30) > cosine) {
        on = false;
      }
    }
    _place
      ..[0] = position[0]
      ..[1] = position[1]
      ..[2] = position[2];
    _axis
      ..[0] = fx
      ..[1] = fy
      ..[2] = fz;
    _has = true;
    return on;
  }
}
