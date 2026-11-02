import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../frame/scene_look.dart';
import 'post_keys.dart';

/// One filmic curve of the RGB tonemap (0x9f2880): a toe segment below
/// [cutoff] and a shoulder above it, each `(x·c0 + c1) / (x·c2 + c3)`,
/// meeting at the pivot and reaching 1 at the white point.
class FilmicCurve {
  FilmicCurve(this.toe, this.shoulder, this.cutoff);

  /// From one channel's keys: black (≥ 0), white, pivot, shoulder and toe
  /// intensities and the sign (negative swaps the segments' roles).
  /// p = max(pivot, b + 0.001), w = max(white, p + 0.001); toe strength
  /// t = min(max(1 − toe, 0), 0.99), shoulder s = min(max(shoulder, 0), 0.99).
  factory FilmicCurve.fromKeys({
    required double black,
    required double white,
    required double pivot,
    required double shoulder,
    required double toe,
    required bool negative,
  }) {
    final b = math.max(black, 0.0);
    final p = pivot - (b + 0.001) >= 0 ? pivot : b + 0.001;
    final w = white - (p + 0.001) >= 0 ? white : p + 0.001;
    final t1 = math.max(1 - toe, 0.0);
    final t = t1 - 0.99 >= 0 ? 0.99 : t1;
    final s0 = math.max(shoulder, 0.0);
    final s = s0 - 0.99 >= 0 ? 0.99 : s0;
    if (!negative) {
      // 0x9f2952–0x9f2a1c.
      final k = (p - b) * (1 - t) / ((w - p) * (1 - s) + (p - b) * (1 - t));
      return FilmicCurve(
        Vector4((1 - t) * k, -k * b * (1 - t), -t, p - (1 - t) * b),
        Vector4(
          k * s + (1 - k),
          k * w * (1 - s) - (1 - k) * p - k * p,
          s,
          (1 - s) * w - p,
        ),
        p,
      );
    }
    // 0x9f2a21–0x9f2ade.
    final k = (p - b) * (1 - s) / ((w - p) * (1 - t) + (p - b) * (1 - s));
    return FilmicCurve(
      Vector4(k, -k * b, t, (1 - t) * p - b),
      Vector4(
        (1 - k) * (1 - s) - k * s,
        k * w - p * (1 - s),
        -s,
        w - (1 - s) * p,
      ),
      p,
    );
  }

  final Vector4 toe, shoulder;
  final double cutoff;

  /// ps 4088: x = min(white, x); the shoulder from the cutoff up;
  /// num / max(den, 1e-4).
  double eval(double x, double white) {
    final v = math.min(white, x);
    final c = v - cutoff >= 0 ? shoulder : toe;
    return (v * c.x + c.y) / math.max(v * c.z + c.w, 1e-4);
  }
}

double _lum(Vector3 c) => 0.3 * c.x + 0.59 * c.y + 0.11 * c.z;

/// S1's FX_PostColor (effect 22, ps 4072–4149) for one scene: the features
/// 0x66e040 selects and the BufferPost constants 0x97dac0 fills from the
/// scene's keys (research/2026-10-14/postfx). It runs once per frame on the
/// glow-composited back buffer (display space), after the glow and before
/// AA, and only while the scene has `After Effects Enabled` (0x4854ee).
///
/// Order in the shader: RGB tonemap → luminance tonemap (linear, intensity,
/// or with Type 2 the filmic curve per channel) → vignette (toward tint ×
/// the luminance taken before the luminance tonemap) → levels; the RGBA8
/// back buffer saturates the result.
class PostColor {
  PostColor._({
    required this.tonemap,
    required this.tonemapIntensity,
    required this.tonemapFilmic,
    required this.tonemapRgb,
    required this.levels,
    required this.vignette,
    required this.tonemapParams,
    required this.rgb,
    required this.filmic,
    required this.rgbWhite,
    required this.levelScalar,
    required this.levelAdder,
    required this.levelIntensity,
    required this.vignetteStart,
    required this.vignetteRange,
    required this.vignetteFalloff,
    required this.vignetteTint,
  });

  factory PostColor.of(PostKeys k) {
    // sTonemapParams (BufferPost[16], 0x97db3c–0x97dc02): with Intensity I >
    // 0.01, ((1/I + W)/(W − B), (1/I + W) − x·W, 0, 1/I); else the linear
    // remap (−B, −B, −B, 1)/(W − B).
    final i = k.tonemapIntensity, w = k.tonemapWhite, b = k.tonemapBlack;
    final Vector4 tp;
    if (i > 0.01) {
      final x = (1 / i + w) / (w - b);
      tp = Vector4(x, (1 / i + w) - x * w, 0, 1 / i);
    } else {
      final d = 1 / (w - b);
      tp = Vector4(-b * d, -b * d, -b * d, d);
    }
    // POST_LEVELS only off the identity (0x66e0f8–0x66e13b).
    final levels =
        k.levelsEnabled &&
        (k.levelsWhite != 1 || k.levelsBlack != 0 || k.levelsIntensity != 1);
    final scalar = 1 / (k.levelsWhite - k.levelsBlack);
    final li = k.levelsIntensity;
    return PostColor._(
      tonemap: k.tonemapEnabled,
      tonemapFilmic: k.tonemapEnabled && k.tonemapType == 2,
      tonemapIntensity: k.tonemapEnabled && k.tonemapType != 2 && i > 0.01,
      tonemapRgb: k.rgbEnabled,
      levels: levels,
      vignette: k.vignetteEnabled,
      tonemapParams: tp,
      rgb: [
        for (var c = 0; c < 3; c++)
          FilmicCurve.fromKeys(
            black: k.rgbBlack[c],
            white: k.rgbWhite[c],
            pivot: k.rgbPivot[c],
            shoulder: k.rgbShoulder[c],
            toe: k.rgbToe[c],
            negative: k.rgbNegative[c],
          ),
      ],
      // POST_TONEMAP_FILMIC (ps 4084, 4100, 4136): one curve for all three
      // channels from the luminance tonemap's keys (0x97dca3 → 0x9f2880 on
      // the post struct +0x18: Black, White, Filmic Pivot, Shoulder, Toe,
      // Sign), BufferPost c5 = toe, c6 = shoulder − toe, c9.x = cutoff
      // [ORACLE 2026-10-31: Ep106 swamp c5 (0.1815, 0, −0.3, 0.2), c6
      // (0.6889, −0.0704, 0.8, 0.1), c9.x 0.2].
      filmic: FilmicCurve.fromKeys(
        black: b,
        white: w,
        pivot: k.filmicPivot,
        shoulder: k.filmicShoulder,
        toe: k.filmicToe,
        negative: k.filmicNegative,
      ),
      // sTonemapRGBWhitePoint is the luminance tonemap's White Point
      // (0x97de03–0x97de21), not the RGB White Points.
      rgbWhite: w,
      levelScalar: scalar,
      levelAdder: -scalar * k.levelsBlack,
      levelIntensity: 1 / (li - 0.01 >= 0 ? li : 0.01),
      // sVignetteStart = Center, Range = max(Corners − Center, 0),
      // Falloff (0x97e41c–0x97e44c).
      vignetteStart: k.vignetteCenter,
      vignetteRange: math.max(k.vignetteCorners - k.vignetteCenter, 0.0),
      vignetteFalloff: k.vignetteFalloff,
      vignetteTint: k.vignetteTint.clone(),
    );
  }

  /// POST_TONEMAP, POST_TONEMAP_INTENSITY, POST_TONEMAP_FILMIC (Type 2:
  /// Ep103 TheEndMansion, its Ep104 recap copy, Ep106 SwampTile),
  /// POST_TONEMAP_RGB, POST_LEVELS, POST_VIGNETTE_TINT.
  final bool tonemap,
      tonemapIntensity,
      tonemapFilmic,
      tonemapRgb,
      levels,
      vignette;
  final Vector4 tonemapParams;
  final List<FilmicCurve> rgb;

  /// The Type 2 tonemap's curve, applied to each channel after the RGB
  /// curves, clamped at the White Point first (c37.w).
  final FilmicCurve filmic;
  final double rgbWhite;
  final double levelScalar, levelAdder, levelIntensity;
  final double vignetteStart, vignetteRange, vignetteFalloff;
  final Vector4 vignetteTint;

  /// Whether the pass changes anything (the variant without features is
  /// the RGBM decode and the back buffer's saturate).
  bool get any => tonemap || tonemapRgb || levels || vignette;

  /// The shader's maths on one display-space colour at screen [u], [v]
  /// (0..1), saturated as the RGBA8 back buffer stores it.
  Vector3 apply(Vector3 c, double u, double v) {
    var x = c.clone();
    if (tonemapRgb) {
      x = Vector3(
        rgb[0].eval(x.x, rgbWhite),
        rgb[1].eval(x.y, rgbWhite),
        rgb[2].eval(x.z, rgbWhite),
      );
    }
    final l = _lum(x);
    if (tonemapFilmic) {
      // ps 4084: per channel x = min(White, c); c5 + step(cutoff)·c6.
      x = Vector3(
        filmic.eval(x.x, rgbWhite),
        filmic.eval(x.y, rgbWhite),
        filmic.eval(x.z, rgbWhite),
      );
    } else if (tonemap) {
      final p = tonemapParams;
      if (tonemapIntensity) {
        // ps 4080: (c·P.x + P.y) / (lum + P.w).
        final d = l + p.w;
        x = Vector3(
          (x.x * p.x + p.y) / d,
          (x.y * p.x + p.y) / d,
          (x.z * p.x + p.y) / d,
        );
      } else {
        // ps 4076: c·P.w + P.xyz.
        x = Vector3(x.x * p.w + p.x, x.y * p.w + p.y, x.z * p.w + p.z);
      }
    }
    if (vignette) {
      // ps 4124: q = uv·2 − 1, r = ½|q|², v = (start + range·sat(r^f))·a.
      final qx = u * 2 - 1, qy = v * 2 - 1;
      final r = 0.5 * (qx * qx + qy * qy);
      final pw = (r > 0 ? libm.dpow(r, vignetteFalloff) : 0.0).clamp(0.0, 1.0);
      final k = (vignetteStart + vignetteRange * pw) * vignetteTint.w;
      final t = vignetteTint;
      x = Vector3(
        x.x + k * (t.x * l - x.x),
        x.y + k * (t.y * l - x.y),
        x.z + k * (t.z * l - x.z),
      );
    }
    if (levels) {
      double lv(double y) => math
          .pow((y * levelScalar + levelAdder).clamp(0.0, 1.0), levelIntensity)
          .toDouble();
      x = Vector3(lv(x.x), lv(x.y), lv(x.z));
    }
    return Vector3(
      x.x.clamp(0.0, 1.0),
      x.y.clamp(0.0, 1.0),
      x.z.clamp(0.0, 1.0),
    );
  }

  /// The size of [uniforms] in vec4s.
  static const uniformVec4s = 18;

  /// The `PostColorInfo` uniform block of `tt_post_color.frag` (std140,
  /// [uniformVec4s] vec4s): flags (rgb, tonemap, intensity, vignette),
  /// (levels, filmic, 0, 0), sTonemapParams, the RGB toe c0..c3 and shoulder
  /// c0..c3 per channel (xyz = r, g, b), (cutoffs, white), the vignette tint
  /// and (start, range, falloff, 0), the levels (scalar, adder, intensity,
  /// 0), then the filmic toe c0..c3, shoulder c0..c3 and (cutoff, 0, 0, 0).
  Float32List uniforms() {
    final f = Float32List(uniformVec4s * 4);
    var o = 0;
    void put(double x, double y, double z, double w) {
      f[o++] = x;
      f[o++] = y;
      f[o++] = z;
      f[o++] = w;
    }

    double b(bool v) => v ? 1 : 0;
    put(
      b(tonemapRgb),
      b(tonemap && !tonemapFilmic),
      b(tonemapIntensity),
      b(vignette),
    );
    put(b(levels), b(tonemapFilmic), 0, 0);
    put(tonemapParams.x, tonemapParams.y, tonemapParams.z, tonemapParams.w);
    for (var i = 0; i < 4; i++) {
      put(rgb[0].toe[i], rgb[1].toe[i], rgb[2].toe[i], 0);
    }
    for (var i = 0; i < 4; i++) {
      put(rgb[0].shoulder[i], rgb[1].shoulder[i], rgb[2].shoulder[i], 0);
    }
    put(rgb[0].cutoff, rgb[1].cutoff, rgb[2].cutoff, rgbWhite);
    put(vignetteTint.x, vignetteTint.y, vignetteTint.z, vignetteTint.w);
    put(vignetteStart, vignetteRange, vignetteFalloff, 0);
    put(levelScalar, levelAdder, levelIntensity, 0);
    put(filmic.toe.x, filmic.toe.y, filmic.toe.z, filmic.toe.w);
    put(
      filmic.shoulder.x,
      filmic.shoulder.y,
      filmic.shoulder.z,
      filmic.shoulder.w,
    );
    put(filmic.cutoff, 0, 0, 0);
    return f;
  }
}

/// The pass for [scene] this frame, or null when it doesn't run: no After
/// Effects (the whole post path is skipped, 0x4854ee) or nothing to change.
PostColor? postColorFor(SceneLook scene) {
  if (!scene.afterEffectsEnabled) return null;
  final p = PostColor.of(scene.post);
  return p.any ? p : null;
}
