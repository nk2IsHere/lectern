import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:mcsm_convert/mcsm_convert.dart';

import 'material_surface.dart';

/// A standard material's values function, the GLSL file
/// `surfaces/<hash>.glsl` that computes [fields] from the parameter block's
/// [members] (formats/port/material-extension.md "Standard and custom
/// surfaces").
class ValuesFunction {
  ValuesFunction._(this.hash, this.text, this.fields, this.members);

  /// The first 16 hex digits of the SHA-256 of the file's text with the hash
  /// left out.
  final String hash;
  final String text;

  /// The standard values that the function sets, such as `emissiveFactor`.
  final List<String> fields;

  /// The parameter block's members.
  final List<SurfaceMember> members;

  /// The file's path in a game folder.
  String get path => 'surfaces/$hash.glsl';

  /// The function as `MCSM_material.values.function` holds it.
  String get uri => '$path#values_$hash';
}

/// Makes the values function of the standard values [fields], each the
/// lanes of a standard surface's value, from the Mesh body's pre-shader
/// [values] (the text before the effect) and the compiled [slot]
/// (materialRecord). [name] gives a key's name or null. Throws [LaneError]
/// when a value reads a scalar that no parameter of the slot holds, and
/// [FormatException] when a pre-shader does.
ValuesFunction valuesFunction(
  String values,
  Map<String, List<Lane>> fields,
  Map<String, Object?> slot,
  String? Function(String key) name,
) {
  final members = surfaceMembers(slot, name);
  final byScalar = <(int, int), (SurfaceMember, int)>{};
  for (final m in members) {
    for (final (i, s) in m.scalars.indexed) {
      byScalar.putIfAbsent(s, () => (m, i));
    }
  }
  final used = <SurfaceMember>{};
  Lane member((int, int) s, String what) {
    final hit = byScalar[s];
    if (hit == null) throw LaneError('$what reads no parameter');
    used.add(hit.$1);
    return LaneLeaf(hit.$1.name, hit.$1.scalars.length == 1 ? -1 : hit.$2);
  }

  final pre = <String>{};
  Lane bind(Lane n) => switch (n) {
    LaneNum() => n,
    LaneLeaf(:final name, :final component) when name == 'B' || name == 'M' =>
      member((name == 'B' ? 0 : 1, component), n.key),
    LaneLeaf(:final name) when name.startsWith('pre') => () {
      pre.add(name);
      return n;
    }(),
    LaneOp(:final op, :final args) => LaneOp(op, [
      for (final a in args) bind(a),
    ]),
    _ => throw LaneError('a value reads ${n.key}'),
  };

  const h = '@HASH@';
  final sets = <String>[];
  final types = <String, int>{};
  for (final MapEntry(key: field, value: lanes) in fields.entries) {
    sets.add('  ${field}_$h = ${_vector([for (final l in lanes) bind(l)])};');
    types[field] = lanes.length;
  }
  final lines = bodyPreShaders(values, slot, (i) {
    try {
      return laneGlsl(member((2, i), 'pre-shader input $i'));
    } on LaneError catch (e) {
      throw FormatException(e.why);
    }
  }, only: pre);

  final out = StringBuffer();
  final kept = [
    for (final m in members)
      if (used.contains(m)) m,
  ];
  if (kept.isNotEmpty) {
    out.writeln('uniform Material_$h {');
    for (final m in kept) {
      out.writeln('  ${m.type} ${m.name};');
    }
    out.writeln('};');
  }
  for (final MapEntry(key: field, value: n) in types.entries) {
    out.writeln('${n == 1 ? 'float' : 'vec$n'} ${field}_$h;');
  }
  out.writeln('void values_$h() {');
  for (final (n, e) in lines) {
    out.writeln('  vec4 $n = $e;');
  }
  sets.forEach(out.writeln);
  out.writeln('}');
  final text = out.toString();
  final hash = sha256.convert(utf8.encode(text)).toString().substring(0, 16);
  return ValuesFunction._(hash, text.replaceAll(h, hash), [
    ...fields.keys,
  ], kept);
}

/// [lanes] as one GLSL value: a swizzle where they read the components of
/// one vector in order, else a constructor.
String _vector(List<Lane> lanes) {
  if (lanes.length == 1) return laneGlsl(lanes.single);
  final first = lanes.first;
  if (first is LaneLeaf &&
      lanes.every(
        (l) => l is LaneLeaf && l.name == first.name && l.component >= 0,
      )) {
    return '${first.name}.'
        '${lanes.map((l) => 'xyzw'[(l as LaneLeaf).component]).join()}';
  }
  return 'vec${lanes.length}(${lanes.map(laneGlsl).join(', ')})';
}
