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
    this.folded,
  );
  final List<LightSlot> slots;
  final List<Vector3> sh;
  final Vector3 shMin;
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
        final d2 = (l.position - center).length2;
        if (d2 < ambientD2) {
          ambientD2 = d2;
          ambient = l;
        }
      case LightKind.shadow:
        shadow = l;
      case LightKind.point || LightKind.other:
        final d = (center - l.position).length;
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
  final min = Vector3.zero();
  var folded = false;
  void track(Vector3 c) {
    min.x = math.min(min.x, c.x);
    min.y = math.min(min.y, c.y);
    min.z = math.min(min.z, c.z);
  }

  void fold(Vector3 dir, Vector3 c, double w) {
    folded = true;
    track(c);
    acc[0].addScaled(c, 4 / 17 * (1 + w / 2));
    final len = dir.length;
    if (len < 1e-12) return; // a light at the centre: DC only
    final d = dir / len;
    final k1 = 12 / 17 * (2 / 3 - w / 6);
    acc[1].addScaled(c, k1 * d.y);
    acc[2].addScaled(c, k1 * d.z);
    acc[3].addScaled(c, k1 * d.x);
    final k = (1 - w) / 4;
    acc[4].addScaled(c, 60 / 17 * k * d.x * d.y);
    acc[5].addScaled(c, 60 / 17 * k * d.y * d.z);
    acc[7].addScaled(c, 60 / 17 * k * d.x * d.z);
    // The CPU projects 3z² − 1; the shader multiplies c11 by z² only.
    acc[6].addScaled(c, 5 / 17 * k * (3 * d.z * d.z - 1));
    acc[8].addScaled(c, 15 / 17 * k * (d.x * d.x - d.y * d.y));
  }

  bool foldable(TtLight l) => counts(l) && l.diffuseIntensity > 1e-6;

  for (final (c, f) in slots) {
    if (f < 1 && foldable(c.light)) {
      fold(
        c.light.position - center,
        c.light.finalColor.xyz * ((1 - f) * c.light.diffuseIntensity * c.att),
        c.light.wrap,
      );
    }
  }
  for (final c in rest) {
    if (!foldable(c.light)) continue;
    final col = c.light.finalColor.xyz * (c.att * c.light.diffuseIntensity);
    if (c.light.type == 1 || c.light.type == 7) {
      fold(c.light.position - center, col, c.light.wrap);
    } else {
      folded = true;
      track(col);
      acc[0].add(col);
    }
  }
  for (final l in dirs) {
    if (!foldable(l)) continue;
    fold(l.direction, l.finalColor.xyz * l.diffuseIntensity, l.wrap);
  }
  if (lightEnvSh != null) {
    folded = true;
    for (var k = 0; k < 9; k++) {
      acc[k].add(lightEnvSh[k]);
    }
  }
  if (sceneAmbient != null) {
    track(sceneAmbient);
    acc[0].add(sceneAmbient);
  }
  if (ambient != null && counts(ambient)) {
    final a = ambient.finalColor.xyz;
    track(a);
    acc[0].add(a);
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
  );
}
