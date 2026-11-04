import 'dart:math' as math;

import '../constant_block.dart';

/// Which of S2's post passes run this frame and FX_PostColor's features,
/// from the scene's and the shown camera's keys and the render settings
/// (formats/s2/frame.md "Which post passes run").
class S2PostChoice {
  S2PostChoice._(this.dof, this.dofQuality, this.motionBlur, this.bokeh);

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

  static S2PostChoice of(
    S2KeyValue scene,
    S2KeyValue camera,
    S2RenderPrefs prefs, {
    double moved = 0,
    double turnedDegrees = 0,
  }) {
    final dof =
        prefs.dofQuality != 0 &&
        (s2Bool(camera, 'Depth Of Field Enabled', false) ||
            s2Bool(scene, 'FX DOF Enabled', false));
    var motion =
        s2Bool(camera, 'FX Motion Blur Enabled', false) &&
        !s2Bool(camera, 'FX Delay Motion Blur', false);
    if (motion &&
        s2Bool(camera, 'FX Motion Blur Movement Threshold Enabled', false) &&
        moved > s2Float(camera, 'FX Motion Blur Movement Threshold', 8)) {
      motion = false;
    }
    if (motion &&
        s2Bool(camera, 'FX Motion Blur Rotation Threshold Enabled', false) &&
        turnedDegrees >
            s2Float(camera, 'FX Motion Blur Rotation Threshold', 12)) {
      motion = false;
    }
    return S2PostChoice._(
      dof,
      dof ? prefs.dofQuality.clamp(1, 3) : 0,
      motion,
      dof && prefs.bokehQuality != 0 && s2Bool(camera, 'Use Bokeh', false),
    );
  }

  /// FX_PostColor's static features: the tonemaps, levels, radial blur,
  /// vignette tint and the depth of field with its quality.
  List<String> postColorFeatures(S2KeyValue scene, S2KeyValue camera) {
    final out = <String>[];
    final tonemap = s2Bool(scene, 'FX Tonemap Enabled', false);
    if (tonemap) out.add('POST_TONEMAP');
    final intensity = s2Float(scene, 'FX Tonemap Intensity', 0);
    if (intensity > 0.01) out.add('POST_TONEMAP_INTENSITY');
    if (tonemap && s2Enum(scene, 'FX Tonemap Type', 0) == 2) {
      out.add('POST_TONEMAP_FILMIC');
    }
    if (s2Bool(scene, 'FX Tonemap RGB Enabled', false)) {
      out.add('POST_TONEMAP_RGB');
    }
    if (dof &&
        (s2Bool(scene, 'FX Tonemap DOF Enabled', false) ||
            s2Bool(scene, 'FX Tonemap RGB DOF Enabled', false))) {
      out.add('POST_TONEMAP_DOF');
    }
    final black = s2Float(scene, 'FX Levels Black Point', 0);
    final white = s2Float(scene, 'FX Levels White Point', 1);
    final levels = s2Float(scene, 'FX Levels Intensity', 1);
    if (s2Bool(scene, 'FX Levels Enabled', false) &&
        (black != 0 || white != 1 || levels != 1)) {
      out.add('POST_LEVELS');
    }
    if (s2Bool(camera, 'FX Radial Blur Enabled', false)) {
      out.add('POST_RADIAL_BLUR');
    }
    if (s2Bool(scene, 'FX Vignette Tint Enabled', false)) {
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

/// The angle in degrees between two unit quaternions (x, y, z, w).
double s2TurnDegrees(List<double> a, List<double> b) {
  final d = (a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]).abs();
  return 2 * math.acos(math.min(1, d)) * 180 / math.pi;
}
