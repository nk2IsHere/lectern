import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import 'look_material.dart';
import 't3_material.dart';
import 'uv_transform.dart';

/// The rows of the standard block, the effects' `bodies/standard_block.glsl`,
/// which a test keeps equal. They hold the base colour with the opacity, the specular
/// colour with the gloss, the emissive colour with the environment's
/// intensity, the alpha cutoff, normal scale and glow, the field bits and
/// UV sets, and two rows of transform per texture field.
const standardBlockRows = 15;

/// The bits of the block's field word, `STANDARD_<NAME>` in the GLSL.
abstract final class StandardBits {
  static const base = 1 << 0, alphaBase = 1 << 1, alphaTest = 1 << 2;
  static const alphaBlend = 1 << 3, normal = 1 << 4, specular = 1 << 5;
  static const specularRed = 1 << 6, gloss = 1 << 7, glossRed = 1 << 8;
  static const emissive = 1 << 9, environment = 1 << 10;
  static const environmentMask = 1 << 11, environmentEmissive = 1 << 12;
  static const glow = 1 << 13, glowEmissive = 1 << 14, glowAlpha = 1 << 15;
  static const untinted = 1 << 16, normalized = 1 << 17;

  /// The first of the transforms' bits, one per texture field in the order
  /// base, normal, specular, emissive, environment mask.
  static const transformed = 1 << 18;
}

/// The values of [m] that its values function computes, by field. The
/// function [function] run over the block members, each the agent's value
/// from [agent] by member name, converted by the member's entry of
/// `conversions` as the exe converts a parameter, or else the material's
/// own from `parameters`, at material time [time]. Null for a material
/// without a function.
// alloc-cold: once per material's values made.
Map<String, Float32List>? standardValues(
  LookMaterial m,
  ValuesFunctionRun? function, {
  List<double>? Function(String member)? agent,
  double time = 0,
}) {
  if (function == null) return null;
  return function(
    (name) => switch (agent?.call(name)) {
      final v? => convertedParameter(m.conversions[name], v),
      null => _floats(m.parameters[name]),
    },
    time,
  );
}

/// Runs a values function over its members' values and the material time
/// (`ValuesProgram.run`).
typedef ValuesFunctionRun =
    Map<String, Float32List> Function(
      List<double>? Function(String member) member,
      double time,
    );

/// The six scalars of the UV transform [t] as the exe writes them
/// (`uvTransform`), each part the agent's value from [agent] by the part's
/// runtime name, else the material's own. Null while no part has a value.
/// The texture field then keeps its own transform.
/// [formats/s2/materials.md "UV transforms"]
// alloc-cold: once per material's values made.
Float32List? movedTransform(
  MovedTransform t,
  double? Function(String property) agent,
) {
  final parts = Float32List(uvTransformParts.length);
  var any = false;
  for (final (i, name) in uvTransformParts.indexed) {
    final v =
        switch (t.runtime[name]) {
          final rt? => agent(rt),
          null => null,
        } ??
        t.parts[name];
    if (v == null) continue;
    parts[i] = v;
    any = true;
  }
  return any ? uvTransform(parts) : null;
}

/// The standard block of [m] as the effects read it, with the fields that
/// its values function computed in [values] over the description's own and
/// the transforms that agents move in [moved] by texture field, in the
/// block's order of fields, over the fields' own.
// alloc-cold: once per material's values made.
Uint8List standardBlock(
  LookMaterial m, {
  Map<String, Float32List>? values,
  List<Float32List?>? moved,
}) {
  final out = Float32List(standardBlockRows * 4);
  final bits = out.buffer.asUint32List();
  List<double>? field(String name, List<double>? own) => values?[name] ?? own;
  final base = field('baseColorFactor', m.baseColorFactor);
  out
    ..setAll(0, _lanes(base, 3, 1))
    ..[3] = _scalar(field('opacity', null)) ?? _at(m.baseColorFactor, 3) ?? 1
    ..setAll(4, _lanes(field('specularFactor', m.specularFactor), 3, 1))
    ..setAll(8, _lanes(field('emissiveFactor', m.emissiveFactor), 3, 0))
    ..[11] =
        _scalar(field('environmentFactor', null)) ??
        m.environment?.intensity ??
        0;
  final gloss = _scalar(field('gloss', null)) ?? _num(m.gloss);
  out[7] = gloss ?? 0;
  final cutoff = _scalar(field('alphaCutoff', null)) ?? m.alphaCutoff;
  out
    ..[12] = cutoff ?? 0
    ..[13] = _scalar(field('normalScale', null)) ?? m.normalScale ?? 1
    ..[14] = _scalar(field('glow', null)) ?? _num(m.glow?['factor']) ?? 1;
  var b = 0, sets = 0;
  // An empty base input reads the black that the draw binds for it.
  final sampled = m.base != null || m.emptyBase;
  if (sampled) b |= StandardBits.base;
  if (sampled && m.alphaFromBase) b |= StandardBits.alphaBase;
  if (cutoff != null) b |= StandardBits.alphaTest;
  if (m.blendMode == 1) b |= StandardBits.alphaBlend;
  if (m.normal != null) b |= StandardBits.normal;
  if (m.specular != null) b |= StandardBits.specular;
  if (m.specular?.swizzle == 'xxx') b |= StandardBits.specularRed;
  if (gloss != null) b |= StandardBits.gloss;
  if (m.gloss == 'specularRed') b |= StandardBits.gloss | StandardBits.glossRed;
  if (m.emissive != null) b |= StandardBits.emissive;
  final env = m.environment;
  if (env != null) b |= StandardBits.environment;
  if (env?.mask != null) b |= StandardBits.environmentMask;
  if (env?.emissive ?? false) b |= StandardBits.environmentEmissive;
  if (m.glow case final g?) {
    if (g['factor'] != null || values?['glow'] != null) b |= StandardBits.glow;
    if (g['emissive'] == true) b |= StandardBits.glowEmissive;
    if (g['alpha'] == true) b |= StandardBits.glowAlpha;
  }
  if (m.untinted) b |= StandardBits.untinted;
  if (m.normalized) b |= StandardBits.normalized;
  final coordinates = [
    (m.base?.texCoord, m.base?.transform),
    (m.normal?.texCoord, m.normal?.transform),
    (m.specular?.texCoord, m.specular?.transform),
    (m.emissive?.texCoord, m.emissive?.transform),
    (
      env?.mask?['texCoord'] as int?,
      (env?.mask?['transform'] as Map?)?.cast<String, Object?>(),
    ),
  ];
  for (final (i, (set, transform)) in coordinates.indexed) {
    sets |= (set ?? 0) << (2 * i);
    if (moved != null && i < moved.length && moved[i] != null) {
      // The exe's six scalars are the block's rows in their order.
      b |= StandardBits.transformed << i;
      out
        ..setAll(20 + i * 8, moved[i]!.sublist(0, 4))
        ..setAll(24 + i * 8, moved[i]!.sublist(4, 6));
      continue;
    }
    final a = textureAffine(transform);
    if (a == null) continue;
    b |= StandardBits.transformed << i;
    out
      ..setAll(20 + i * 8, [a[0], a[3], a[1], a[4]])
      ..setAll(24 + i * 8, [a[2], a[5]]);
  }
  bits
    ..[16] = b
    ..[17] = sets;
  return out.buffer.asUint8List();
}

/// [t], a `KHR_texture_transform`, as the affine map `(a, b, c, d, e, f)`
/// of `u' = a u + b v + c` and `v' = d u + e v + f`, from translation,
/// rotation and scale in the extension's order. Null for none or the identity.
List<double>? textureAffine(Map<String, Object?>? t) {
  if (t == null || t.isEmpty) return null;
  final o = _floats(t['offset']) ?? const [0.0, 0.0];
  final s = _floats(t['scale']) ?? const [1.0, 1.0];
  final r = (t['rotation'] as num?)?.toDouble() ?? 0;
  if (r == 0) return [s[0], 0, o[0], 0, s[1], o[1]];
  final c = math.cos(r), n = math.sin(r);
  return [c * s[0], -n * s[1], o[0], n * s[0], c * s[1], o[1]];
}

List<double> _lanes(List<double>? v, int n, double none) => [
  for (var i = 0; i < n; i++) ucrt.r32(v != null && i < v.length ? v[i] : none),
];

double? _at(List<double>? v, int i) => v != null && i < v.length ? v[i] : null;

double? _scalar(List<double>? v) => v == null || v.isEmpty ? null : v[0];

double? _num(Object? v) => v is num ? v.toDouble() : null;

List<double>? _floats(Object? v) => switch (v) {
  final num n => [n.toDouble()],
  final List l => [for (final x in l) (x as num).toDouble()],
  _ => null,
};
