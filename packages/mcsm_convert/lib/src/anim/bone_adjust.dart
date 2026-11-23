import 'dart:math';

import 'package:prismarine_math/libm.dart' as libm;
import 'package:telltale/telltale.dart';

/// `q * v` for unit quaternion q = (x, y, z, w): v + w·t + u×t with t = 2·(u×v),
/// as the exe rotates (see formats/telltale/visual/meshes.md "How the exe
/// draws a local-transform palette set").
List<double> quatRotate(List<double> q, double x, double y, double z) {
  final ux = q[0], uy = q[1], uz = q[2], w = q[3];
  final tx = 2 * (uy * z - uz * y);
  final ty = 2 * (uz * x - ux * z);
  final tz = 2 * (ux * y - uy * x);
  return [
    x + w * tx + (uy * tz - uz * ty),
    y + w * ty + (uz * tx - ux * tz),
    z + w * tz + (ux * ty - uy * tx),
  ];
}

/// Per-bone map from an animation's stored (bone-normalised) translation to the
/// bone's local translation: `R·(S·Ts)` (see formats/telltale/visual/
/// animation.md "Animation → bone transforms").
class BoneAdjust {
  const BoneAdjust(this.scale, this.rotation);

  factory BoneAdjust.of(Joint j) {
    final p = j.localPos, a = j.animTranslationScale;
    final l = sqrt(p[0] * p[0] + p[1] * p[1] + p[2] * p[2]);
    // Zero-length bones (e.g. Jesse's eyes) keep the stored translation: S = 1, not 0.
    if (!(l > 1e-6)) return const BoneAdjust(1, _identity);
    final n = [p[0] / l, p[1] / l, p[2] / l];
    final d0 = n[0] / a[0], d1 = n[1] / a[1], d2 = n[2] / a[2];
    final dl = sqrt(d0 * d0 + d1 * d1 + d2 * d2);
    final m = [d0 / dl, d1 / dl, d2 / dl];
    final dot = n[0] * m[0] + n[1] * m[1] + n[2] * m[2];
    // Rotation taking m (the authoring proportions' direction) onto n.
    final cx = m[1] * n[2] - m[2] * n[1];
    final cy = m[2] * n[0] - m[0] * n[2];
    final cz = m[0] * n[1] - m[1] * n[0];
    final cl = sqrt(cx * cx + cy * cy + cz * cz);
    if (!(dot < 1) || cl < 1e-12) return BoneAdjust(l, _identity);
    final half = libm.acos(min(dot, 1.0)) / 2;
    final s = libm.sin(half) / cl;
    return BoneAdjust(l, [cx * s, cy * s, cz * s, libm.cos(half)]);
  }

  static const _identity = [0.0, 0.0, 0.0, 1.0];

  /// S: |localPos|, or 1 for a zero-length bone.
  final double scale;

  /// R as (x, y, z, w); identity when the anim translation scale is uniform.
  final List<double> rotation;

  /// R·(S·v).
  List<double> apply(double x, double y, double z) =>
      quatRotate(rotation, scale * x, scale * y, scale * z);
}
