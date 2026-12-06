import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'material_surface.dart';

/// A material's vertex function, the GLSL file `surfaces/<hash>.glsl` whose
/// `vec3 vertex_<hash>(vec4 inPosition, vec3 inNormal, vec4 inColor)`
/// returns the world position of a vertex that the material moves
/// (formats/port/material-extension.md "Vertex functions").
class VertexFunction {
  VertexFunction._(this.hash, this.text, this.members);

  /// The first 16 hex digits of the SHA-256 of the file's text with the hash
  /// left out.
  final String hash;
  final String text;

  /// The parameter block's members.
  final List<SurfaceMember> members;

  /// The file's path in a game folder.
  String get path => 'surfaces/$hash.glsl';

  /// The function as `MCSM_material.vertex` holds it.
  String get uri => '$path#vertex_$hash';
}

/// The vertex and pixel stages of a material's depth programs at their plain
/// key, each the program file and the body that it includes.
typedef DepthStages = ({
  String vertex,
  String vertexBody,
  String? pixel,
  String? pixelBody,
});

final _position = RegExp(
  r'^  OUT\(o\d+, \(fma\(vec4\((.+)\), vec4\(Camera\.sViewProjectionMatrix\[2\]\), '
  r'vec4\(fma\(vec4\((.+)\), vec4\(Camera\.sViewProjectionMatrix\[0\]\), '
  r'vec4\(\((.+) \* Camera\.sViewProjectionMatrix\[1\]\)\)\)\)\) \+ '
  r'Camera\.sViewProjectionMatrix\[3\]\)\);$',
  multiLine: true,
);
final _statement = RegExp(r'^  float (t\d+) = (.*);$', multiLine: true);
final _temp = RegExp(r'\bt\d+\b');
final _moves = RegExp(
  r'MATERIAL_|\bpre\d+\b|sObjectMaterialTime|sMaterialSceneTime',
);

/// Makes the vertex function of a material from the translated vertex [body]
/// of its depth programs at their plain key and the compiled [slot]
/// (materialRecord). [name] gives a key's name or null. With [skinnedBody],
/// the vertex stage at their skinned key, the file also holds
/// `vec3 vertexSkinned_<hash>(vec3 inWorld, vec3 inNormal, vec4 inColor)`,
/// the moved position of a vertex that the frame's skinning put in the
/// world at `inWorld`. Returns null when the world position reads no value
/// of the material and no time. Throws [FormatException] when the position
/// reads an input other than the position, the normal and the colour, or a
/// scalar that no parameter or pre-shader input of the slot holds.
VertexFunction? vertexFunction(
  String body,
  Map<String, Object?> slot,
  String? Function(String key) name, {
  String? skinnedBody,
}) {
  final members = surfaceMembers(slot, name);
  final byScalar = <(int, int), (SurfaceMember, int)>{};
  for (final m in members) {
    for (final (i, s) in m.scalars.indexed) {
      byScalar.putIfAbsent(s, () => (m, i));
    }
  }
  final used = <SurfaceMember>{};
  final plain = _positionSteps(body, slot, byScalar, used, skinned: false);
  if (plain == null) return null;
  final skinned = skinnedBody == null
      ? null
      : _positionSteps(skinnedBody, slot, byScalar, used, skinned: true);

  const h = '@HASH@';
  final out = StringBuffer();
  final block = [
    for (final m in members)
      if (used.contains(m)) m,
  ];
  if (block.isNotEmpty) {
    out.writeln('uniform Material_$h {');
    for (final m in block) {
      out.writeln('  ${m.type} ${m.name};');
    }
    out.writeln('};');
  }
  out.writeln('vec3 vertex_$h(vec4 inPosition, vec3 inNormal, vec4 inColor) {');
  plain.forEach(out.writeln);
  out.writeln('}');
  if (skinned != null) {
    out.writeln(
      'vec3 vertexSkinned_$h(vec3 inWorld, vec3 inNormal, vec4 inColor) {',
    );
    skinned.forEach(out.writeln);
    out.writeln('}');
  }
  final text = out.toString();
  final hash = sha256.convert(utf8.encode(text)).toString().substring(0, 16);
  return VertexFunction._(hash, text.replaceAll(h, hash), block);
}

/// The steps of the translated vertex stage [body] that its world position
/// reads, as the lines of a function that returns it, the members that they
/// read added to [used]. A [skinned] stage reads the world position of the
/// frame's skinning as `inWorld`. Null for a plain stage whose position reads
/// no value of the material and no time.
List<String>? _positionSteps(
  String body,
  Map<String, Object?> slot,
  Map<(int, int), (SurfaceMember, int)> byScalar,
  Set<SurfaceMember> used, {
  required bool skinned,
}) {
  final at = body.indexOf('void shaderMain() {');
  if (at < 0) throw const FormatException('no shaderMain');
  final main = body.substring(at);
  final position = _position.firstMatch(main);
  if (position == null) throw const FormatException('no world position');
  final z = position[1]!, x = position[2]!, y = position[3]!;
  final statements = {
    for (final m in _statement.allMatches(main)) m[1]!: m[2]!,
  };
  // The statements that the world position reads, in the body's order.
  final need = <String>{};
  void reach(String e) {
    for (final t in _temp.allMatches(e)) {
      if (need.add(t[0]!)) reach(statements[t[0]!] ?? '');
    }
  }

  for (final e in [x, y, z]) {
    reach(e);
  }
  final kept = [
    for (final MapEntry(:key, :value) in statements.entries)
      if (need.contains(key)) (key, value),
  ];
  final all = [for (final (_, e) in kept) e, x, y, z].join('\n');
  if (!skinned && !_moves.hasMatch(all)) return null;
  final inputs = skinned
      ? const {'TEXCOORD7', 'NORMAL0', 'COLOR0'}
      : const {'POSITION0', 'NORMAL0', 'COLOR0'};
  for (final m in RegExp(r'\bIN_(\w+)').allMatches(all)) {
    if (!inputs.contains(m[1])) {
      throw FormatException('the position reads IN_${m[1]}');
    }
  }
  if (RegExp(r'\bIN_NORMAL0\b(?!\.[xyz]+\b)').hasMatch(all)) {
    throw const FormatException('the position reads the normal whole');
  }

  String member((int, int) s, String what) {
    final hit = byScalar[s];
    if (hit == null) throw FormatException('$what reads no parameter');
    used.add(hit.$1);
    return hit.$1.scalars.length == 1
        ? hit.$1.name
        : '${hit.$1.name}.${'xyzw'[hit.$2]}';
  }

  String own(String e) {
    if (RegExp(r'MATERIAL_(BASE|MAIN)\(\d+\)(?!\.)').hasMatch(e)) {
      throw const FormatException('a whole material row');
    }
    return e
        .replaceAllMapped(RegExp(r'MATERIAL_(BASE|MAIN)\((\d+)\)\.([xyzw]+)'), (
          m,
        ) {
          final buffer = m[1] == 'BASE' ? 0 : 1;
          final row = int.parse(m[2]!) * 4;
          final lanes = [
            for (final c in m[3]!.split(''))
              member((buffer, row + 'xyzw'.indexOf(c)), m[0]!),
          ];
          return lanes.length == 1
              ? lanes.single
              : 'vec${lanes.length}(${lanes.join(', ')})';
        })
        .replaceAll('IN_POSITION0', 'inPosition')
        .replaceAll('IN_TEXCOORD7', 'inWorld')
        .replaceAll('IN_NORMAL0', 'inNormal')
        .replaceAll('IN_COLOR0', 'inColor');
  }

  final pre = {for (final m in RegExp(r'\b(pre\d+)\b').allMatches(all)) m[1]!};
  return [
    for (final (n, e) in bodyPreShaders(
      body.substring(0, at),
      slot,
      (i) => member((2, i), 'pre-shader input $i'),
      only: pre,
    ))
      '  vec4 $n = $e;',
    for (final (t, e) in kept) '  float $t = ${own(e)};',
    '  return vec3(${own(x)}, ${own(y)}, ${own(z)});',
  ];
}

/// Whether the alpha test of a material's depth [stages] takes the vertex
/// colour's alpha: the pixel stage's test reads the alpha of a varying that
/// the vertex stage fills from the vertex colour.
bool alphaTakesVertexColor(DepthStages stages) {
  final pixel = stages.pixelBody;
  if (pixel == null) return false;
  final at = pixel.indexOf('void shaderMain() {');
  final cut = pixel.indexOf('discard;', at);
  if (at < 0 || cut < 0) return false;
  final test = pixel.substring(at, cut);
  final outputs = {
    for (final m in RegExp(
      r'^#define V_(\w+) (o\d+)$',
      multiLine: true,
    ).allMatches(stages.vertex))
      m[2]!: m[1]!,
  };
  for (final m in RegExp(
    r'^  OUT\((o\d+), IN_COLOR0\.[xyzw]*\);$',
    multiLine: true,
  ).allMatches(stages.vertexBody)) {
    final varying = outputs[m[1]];
    if (varying == null) continue;
    if (RegExp('\\bIN_$varying\\.[xyz]*w').hasMatch(test)) return true;
  }
  return false;
}
