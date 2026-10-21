import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

import 'light.dart';

/// A light in one of the 4 slots, with its fade (the 4th slot fades as the
/// 5th light catches up). [lit] is false when the slot's colour packs as zero:
/// a lightmapped object and a light without `Dynamic on LightMap`, or no
/// diffuse and colour-correction intensity (REPORT-look-re §2.5).
class LightSlot {
  LightSlot(this.light, this.fade, {required this.lit});
  final TtLight light;
  final double fade;
  final bool lit;
}

/// What GameApp.exe puts in one object's BufferLights (one light group):
/// the slots in buffer order (slot i → SoA component 3 − i), the 9 SH
/// coefficients in shader order (1, y, z, x, xy, yz, z², xz, x² − y²) and
/// sSHMin.
class ObjectLighting {
  ObjectLighting(
    this.slots,
    this.sh,
    this.shMin,
    this.shadowLight,
    this.folded, {
    List<double>? shCc,
    this.shMinCc = 0,
  }) : shCc = shCc ?? List<double>.filled(9, 0);
  final List<LightSlot> slots;
  final List<Vector3> sh;
  final Vector3 shMin;

  /// The SH's alpha channel (the accumulator is 9 × RGBA, REPORT-look-re
  /// §3.3): each folded light's `Light Color Correction` (final.a) with the
  /// same factors as its colour, plus the nearest local ambient's; the scene
  /// Ambient Color adds none (its alpha is zeroed, 0x69d4c2). It and the slot
  /// lanes' alpha make the light term's alpha, which exempts a pixel from FX
  /// Color (`colorCorrect`). [shMinCc] is sSHMin.w (the running minimum of 0
  /// and every folded alpha).
  final List<double> shCc;
  final double shMinCc;
  final TtLight? shadowLight;
  final bool folded;

  /// The fill's feature bits (0x982d86): 1 VAR_DIFFUSE_LIGHT, 4 VAR_SH.
  int get features => (slots.isNotEmpty ? 1 : 0) | (folded ? 4 : 0);

  /// The light in slot 0 (the next frame's ×10 hysteresis).
  TtLight? get slot0 => slots.isEmpty ? null : slots.first.light;
}

class _Candidate {
  _Candidate(this.light, this.weight, this.att);
  final TtLight light;
  final double weight, att;
  bool get key => light.keyLight;
}

/// Sphere merge as 0x999ff0 does it (float32 in the exe): [c]/[r] grow to
/// hold the sphere ([c2], [r2]). A render object's light-group state sphere
/// (state +0x98 centre, +0xa4 radius: the light gather's C and r) is its
/// sets' mBoundingSpheres merged this way in order, from an empty one
/// (0x69d9c0 → 0x69bf00, 0x69b0c0). An empty sphere (radius 0) takes the other
/// one; a sphere that holds the other (with 1.0001 slack) keeps itself.
/// Returns the new radius; [c] is updated in place.
double mergeSphere(Vector3 c, double r, Vector3 c2, double r2) {
  final dx = c2.x - c.x, dy = c2.y - c.y, dz = c2.z - c.z;
  final l = math.sqrt(dx * dx + dy * dy + dz * dz);
  if (r == 0 || r2 * 1.0001 >= l + r) {
    c.setFrom(c2);
    return r2;
  }
  if (r2 == 0 || r * 1.0001 >= l + r2) return r;
  final t = (r2 + l - r) * 0.5 / l;
  c.setValues(c.x + dx * t, c.y + dy * t, c.z + dz * t);
  return (r + l + r2) * 0.5;
}

// [lightObject]'s temporaries, written in place (the same float32 values the
// vector operators' fresh vectors held: `a - b` is a copy of a less b,
// `v / n` a copy of v scaled by 1/n, `c.xyz * s` the xyz scaled by s; perf:
// thousands of vectors a frame). fold reads its direction and colour before
// the next one is written.
final _dir = Vector3.zero();
final _unit = Vector3.zero();
final _col = Vector3.zero();

/// Gathers, ranks, slots and folds [lights] (one group's set) for an object
/// at [center] with [radius], as 0x6b8ee0 → 0x688350 → 0x980f10/0x9f3070 do
/// (REPORT-look-re §3.1–3.3).
ObjectLighting lightObject({
  required Iterable<TtLight> lights,
  required Vector3 center,
  required double radius,
  required bool lightmapped,
  TtLight? previousSlot0,
  bool toon = false,
  Vector3? sceneAmbient,
  List<Vector3>? lightEnvSh,
}) {
  final dirs = <TtLight>[];
  final points = <_Candidate>[];
  final others = <_Candidate>[];
  TtLight? ambient, shadow;
  var ambientD2 = double.infinity;
  for (final l in lights) {
    if (!l.on) continue;
    final f = l.finalColor;
    if (f.x == 0 && f.y == 0 && f.z == 0 && f.w == 0) continue;
    switch (l.kind) {
      case LightKind.directional:
        dirs.add(l);
      case LightKind.localAmbient:
        final d2 =
            (_dir
                  ..setFrom(l.position)
                  ..sub(center))
                .length2;
        if (d2 < ambientD2) {
          ambientD2 = d2;
          ambient = l;
        }
      case LightKind.shadow:
        shadow = l;
      case LightKind.point || LightKind.other:
        final d =
            (_dir
                  ..setFrom(center)
                  ..sub(l.position))
                .length;
        if (d - radius > l.maxDistance) continue;
        final rng = math.max(l.maxDistance - l.minDistance, 0.01);
        final a1 = math.max(
          1 - math.max(d - radius / 2 - l.minDistance, 0) / rng,
          0.0,
        );
        final a2 = math.max(
          1 - math.max(d + radius / 2 - l.minDistance, 0) / rng,
          0.0,
        );
        final att = (a1 * a1 + a2 * a2) / 2;
        final b = l.selectionBrightness;
        if (l.kind == LightKind.point) {
          var w =
              att *
              ((l.specularIntensity + 1) / 2 +
                  (l.wrap >= 0 ? b + l.wrap : 0.01 * b));
          if (identical(l, previousSlot0)) w *= 10;
          points.add(_Candidate(l, w, att));
        } else {
          others.add(_Candidate(l, b, att));
        }
      case LightKind.ignored:
        break;
    }
  }
  // Key lights first, then descending weight (0x6b9cc0); ties by name.
  points.sort((a, b) {
    if (a.key != b.key) return a.key ? -1 : 1;
    final c = b.weight.compareTo(a.weight);
    return c != 0 ? c : a.light.name.compareTo(b.light.name);
  });

  // Slots (0x688350): the 4th fades as the 5th catches up.
  final slots = <(_Candidate, double)>[];
  final rest = <_Candidate>[];
  var prevW = 100000.0;
  var prevKey = true;
  var i = 0;
  while (i < points.length && slots.length < 4) {
    final c = points[i++];
    var f = 1.0;
    if (slots.length == 3 && i < points.length && points[i].key == c.key) {
      final next = points[i];
      final top = prevKey != c.key ? c.weight + 0.1 : prevW;
      if (top - next.weight > 0) {
        f = math.min(f, (c.weight - next.weight) / (top - next.weight));
      }
    }
    if (f > 1e-6) {
      slots.add((c, math.min(f, 1.0)));
    } else {
      rest.add(c);
    }
    prevW = c.weight;
    prevKey = c.key;
  }
  rest
    ..addAll(points.skip(i))
    ..addAll(others);

  // Slot order: toon → Light Toon Priority (descending); otherwise slot 0 stays
  // and slots 1..3 sort by the light agent's name (0x6895df).
  if (toon) {
    slots.sort(
      (a, b) => b.$1.light.toonPriority.compareTo(a.$1.light.toonPriority),
    );
  } else if (slots.length > 2) {
    final tail = slots.sublist(1)
      ..sort((a, b) => a.$1.light.name.compareTo(b.$1.light.name));
    slots.replaceRange(1, slots.length, tail);
  }

  bool counts(TtLight l) => !lightmapped || l.dynamicOnLightmap;

  // SH (0x980f10 + 0x9f3070).
  final acc = [for (var k = 0; k < 9; k++) Vector3.zero()];
  // The accumulator's alpha (Light Color Correction), projected alike.
  final accA = List<double>.filled(9, 0);
  final min = Vector3.zero();
  var minA = 0.0;
  var folded = false;
  void track(Vector3 c, double a) {
    min.x = math.min(min.x, c.x);
    min.y = math.min(min.y, c.y);
    min.z = math.min(min.z, c.z);
    minA = math.min(minA, a);
  }

  void fold(Vector3 dir, Vector3 c, double w, double a) {
    folded = true;
    track(c, a);
    final k0 = 4 / 17 * (1 + w / 2);
    acc[0].addScaled(c, k0);
    accA[0] += a * k0;
    final len = dir.length;
    if (len < 1e-12) return; // a light at the centre: DC only
    final d = _unit
      ..setFrom(dir)
      ..scale(1.0 / len);
    final k1 = 12 / 17 * (2 / 3 - w / 6);
    acc[1].addScaled(c, k1 * d.y);
    acc[2].addScaled(c, k1 * d.z);
    acc[3].addScaled(c, k1 * d.x);
    accA[1] += a * k1 * d.y;
    accA[2] += a * k1 * d.z;
    accA[3] += a * k1 * d.x;
    final k = (1 - w) / 4;
    final f4 = 60 / 17 * k * d.x * d.y, f5 = 60 / 17 * k * d.y * d.z;
    final f7 = 60 / 17 * k * d.x * d.z;
    // The CPU projects 3z² − 1; the shader multiplies c11 by z² only.
    final f6 = 5 / 17 * k * (3 * d.z * d.z - 1);
    final f8 = 15 / 17 * k * (d.x * d.x - d.y * d.y);
    acc[4].addScaled(c, f4);
    acc[5].addScaled(c, f5);
    acc[7].addScaled(c, f7);
    acc[6].addScaled(c, f6);
    acc[8].addScaled(c, f8);
    accA[4] += a * f4;
    accA[5] += a * f5;
    accA[7] += a * f7;
    accA[6] += a * f6;
    accA[8] += a * f8;
  }

  bool foldable(TtLight l) => counts(l) && l.diffuseIntensity > 1e-6;

  for (final (c, f) in slots) {
    if (f < 1 && foldable(c.light)) {
      final s = (1 - f) * c.light.diffuseIntensity * c.att;
      final fc = c.light.finalColor;
      fold(
        _dir
          ..setFrom(c.light.position)
          ..sub(center),
        _col
          ..setValues(fc.x, fc.y, fc.z)
          ..scale(s),
        c.light.wrap,
        fc.w * s,
      );
    }
  }
  for (final c in rest) {
    if (!foldable(c.light)) continue;
    final s = c.att * c.light.diffuseIntensity;
    final fc = c.light.finalColor;
    final col = _col
      ..setValues(fc.x, fc.y, fc.z)
      ..scale(s);
    if (c.light.type == 1 || c.light.type == 7) {
      fold(
        _dir
          ..setFrom(c.light.position)
          ..sub(center),
        col,
        c.light.wrap,
        fc.w * s,
      );
    } else {
      folded = true;
      track(col, fc.w * s);
      acc[0].add(col);
      accA[0] += fc.w * s;
    }
  }
  for (final l in dirs) {
    if (!foldable(l)) continue;
    final fc = l.finalColor;
    fold(
      l.direction,
      _col
        ..setValues(fc.x, fc.y, fc.z)
        ..scale(l.diffuseIntensity),
      l.wrap,
      fc.w * l.diffuseIntensity,
    );
  }
  if (lightEnvSh != null) {
    folded = true;
    for (var k = 0; k < 9; k++) {
      acc[k].add(lightEnvSh[k]);
    }
  }
  // The scene Ambient Color reaches the DC term with its alpha zeroed
  // (0x69d4c2); the local ambient light's final colour keeps its alpha.
  if (sceneAmbient != null) {
    track(sceneAmbient, 0);
    acc[0].add(sceneAmbient);
  }
  if (ambient != null && counts(ambient)) {
    final a = ambient.finalColor;
    track(a.xyz, a.w);
    acc[0].add(a.xyz);
    accA[0] += a.w;
  }

  return ObjectLighting(
    [
      for (final (c, f) in slots)
        LightSlot(
          c.light,
          f,
          lit:
              counts(c.light) &&
              (c.light.diffuseIntensity > 1e-6 ||
                  c.light.colorCorrection > 1e-6),
        ),
    ],
    acc,
    min,
    shadow,
    folded,
    shCc: accA,
    shMinCc: minA,
  );
}
