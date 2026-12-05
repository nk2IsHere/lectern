import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A material's custom surface. It holds the GLSL file `surfaces/<hash>.glsl`
/// and the names that the file gives the material's values and textures.
class CustomSurface {
  CustomSurface._(this.hash, this.text, this.flags, this.members, this.roles);

  /// The first 16 hex digits of the SHA-256 of the file's text with the hash
  /// left out.
  final String hash;

  /// The GLSL file.
  final String text;

  /// The surface's flags by name, such as `specular` for SURFACE_SPECULAR.
  final List<String> flags;

  /// The parameter block's members, each with the material's scalars it
  /// takes as (buffer, scalar) and its parameter's key.
  final List<SurfaceMember> members;

  /// The sampler of each material texture input, by its role name.
  final Map<int, String> roles;

  /// The file's path in a game folder.
  String get path => 'surfaces/$hash.glsl';

  /// The surface function as `MCSM_material.surface` holds it.
  String get uri => '$path#surface_$hash';
}

/// A member of a custom surface's parameter block.
class SurfaceMember {
  SurfaceMember(this.name, this.key, this.scalars);

  /// The member's GLSL name.
  final String name;

  /// The material parameter it holds (16 hex digits), or the prefix of a UV
  /// transform with `#0` or `#1` for its first four or last two scalars.
  final String key;

  /// The scalars it reads, (0, i) and (1, i) for Base and Main scalar i and
  /// (2, i) for pre-shader input i.
  final List<(int, int)> scalars;

  /// The GLSL type of the member.
  String get type => scalars.length == 1 ? 'float' : 'vec${scalars.length}';
}

/// Makes the custom surface of a material from the Mesh body's pre-shader
/// [values] (the text before the effect, possibly empty) and its material
/// [part] (the `SURFACE_` defines, `surfaceNormal` and `surface`), with the
/// compiled [slot] (materialRecord) that gives the parameters and textures.
/// [name] gives a key's name, such as `Material - Diffuse Color`, or null.
/// The Mesh vertex stage's [vertexBody] gives the UV functions
/// `uv_<hash>` and `uv1_<hash>` from its `surfaceUv` and `surfaceUv1`, the
/// TEXCOORD0 and TEXCOORD1 that the pixel stage reads as `s.uv0`, `s.uv1`
/// and `s.vertexData`, over the vertex's UV sets 0 to 2 and its colour.
/// Throws [FormatException] when the body reads a scalar that no parameter,
/// transform or pre-shader input of the slot holds.
CustomSurface customSurface(
  String values,
  String part,
  Map<String, Object?> slot,
  String? Function(String key) name, {
  String? vertexBody,
}) {
  final members = surfaceMembers(slot, name);
  final byScalar = <(int, int), (SurfaceMember, int)>{};
  for (final m in members) {
    for (final (i, s) in m.scalars.indexed) {
      byScalar.putIfAbsent(s, () => (m, i));
    }
  }
  final used = <SurfaceMember>{};
  String member((int, int) s, String what) {
    final hit = byScalar[s];
    if (hit == null) throw FormatException('$what reads no parameter');
    used.add(hit.$1);
    return hit.$1.scalars.length == 1
        ? hit.$1.name
        : '${hit.$1.name}.${'xyzw'[hit.$2]}';
  }

  String scalars(String text) {
    final out = text.replaceAllMapped(
      RegExp(r'MATERIAL_(BASE|MAIN)\((\d+)\)\.([xyzw]+)'),
      (m) {
        final buffer = m[1] == 'BASE' ? 0 : 1;
        final row = int.parse(m[2]!) * 4;
        final lanes = [
          for (final c in m[3]!.split(''))
            member((buffer, row + 'xyzw'.indexOf(c)), m[0]!),
        ];
        return lanes.length == 1
            ? lanes.single
            : 'vec${lanes.length}(${lanes.join(', ')})';
      },
    );
    if (out.contains('MATERIAL_')) {
      throw const FormatException('a whole material row');
    }
    return out;
  }

  var code = scalars(part);
  final uvs = vertexBody == null ? '' : _uvFunctions(vertexBody, scalars);

  final pre = bodyPreShaders(
    values,
    slot,
    (i) => member((2, i), 'pre-shader input $i'),
  );
  final lines = [for (final (n, e) in pre) '  $n = $e;'];
  final names = [for (final (n, _) in pre) n];

  final roles = <int, String>{};
  final textures = (slot['textures'] as List? ?? const []).cast<Map>();
  code = code.replaceAllMapped(RegExp(r'TEX\((\d+)\), '), (m) {
    final input = int.parse(m[1]!);
    final role = roles[input] ??= () {
      final t = textures.where((t) => t['input'] == input).firstOrNull;
      return t == null
          ? 'emptyInput$input'
          : _glslName(name(t['key'] as String), t['key'] as String);
    }();
    return 'texture($role, ';
  });

  final flags = <String>[];
  final body = StringBuffer();
  for (final line in code.split('\n')) {
    final f = RegExp(r'^#define SURFACE_(\w+)$').firstMatch(line.trim());
    if (f != null) {
      flags.add(_camel(f[1]!.toLowerCase().split('_')));
      continue;
    }
    if (line.trim().isEmpty) continue;
    body.writeln(line);
  }
  const h = '@HASH@';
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
  for (final role in {...roles.values}) {
    out.writeln('uniform sampler2D $role;');
  }
  String own(String text) {
    var t = text;
    for (final n in names) {
      t = t.replaceAll(RegExp('\\b$n\\b'), '${n}_$h');
    }
    return t;
  }

  if (lines.isNotEmpty) {
    out
      ..writeln('vec4 ${names.map((n) => '${n}_$h').join(', ')};')
      ..writeln('void values_$h() {');
    for (final l in lines) {
      out.writeln(own(l));
    }
    out.writeln('}');
  }
  var functions = own(body.toString())
      .replaceFirst(
        'vec3 surfaceNormal(SurfaceIn s) {',
        'vec3 surfaceNormal_$h(SurfaceIn s) {',
      )
      .replaceFirst(
        'void surface(SurfaceIn s, inout SurfaceOut o) {',
        'void surface_$h(in SurfaceIn s, inout SurfaceOut o) {',
      );
  if (lines.isNotEmpty) {
    functions = functions.replaceAllMapped(
      RegExp(
        r'^(vec3 surfaceNormal_\S+\(SurfaceIn s\) \{|void surface_\S+\(in SurfaceIn s, inout SurfaceOut o\) \{)$',
        multiLine: true,
      ),
      (m) => '${m[1]}\n  values_$h();',
    );
  }
  // A UV function that reads a pre-shader value computes the values first.
  final uvText = own(uvs.replaceAll('@UVHASH@', h)).replaceAllMapped(
    RegExp(
      r'^(vec4 uv1?_\S+\([^\n]*\) \{)\n(.*?)^\}$',
      multiLine: true,
      dotAll: true,
    ),
    (m) => RegExp(r'\bpre\d+_').hasMatch(m[2]!)
        ? '${m[1]}\n  values_$h();\n${m[2]}}'
        : m[0]!,
  );
  out
    ..write(functions)
    ..write(uvText);
  final text = out.toString();
  final hash = sha256.convert(utf8.encode(text)).toString().substring(0, 16);
  return CustomSurface._(hash, text.replaceAll(h, hash), flags, [
    for (final m in kept) m,
  ], roles);
}

/// The UV functions of a Mesh vertex stage's [body], its `surfaceUv` and
/// `surfaceUv1` as `uv_@UVHASH@` and `uv1_@UVHASH@` over the vertex's UV
/// sets and colour, with the material's scalars through [scalars] and the
/// body's pre-shader values by their names. Throws [FormatException] for a
/// function that reads another input of the stage.
String _uvFunctions(String body, String Function(String) scalars) {
  final out = StringBuffer();
  for (final m in RegExp(
    r'^vec4 (surfaceUv1?)\(\) \{\n(.*?)^\}$',
    multiLine: true,
    dotAll: true,
  ).allMatches(body)) {
    final name = m[1] == 'surfaceUv' ? 'uv' : 'uv1';
    final text = scalars(m[2]!)
        .replaceAllMapped(
          RegExp(r'\bIN_TEXCOORD([012])\b'),
          (t) => 'inTexcoord${t[1]}',
        )
        .replaceAll(RegExp(r'\bIN_COLOR0\b'), 'inColor');
    final other = RegExp(r'\bIN_\w+').firstMatch(text);
    if (other != null) {
      throw FormatException('${m[1]} reads ${other[0]}');
    }
    out
      ..writeln(
        'vec4 ${name}_@UVHASH@(vec2 inTexcoord0, vec2 inTexcoord1, '
        'vec2 inTexcoord2, vec4 inColor) {',
      )
      ..write(text)
      ..writeln('}');
  }
  return out.toString();
}

/// The pre-shader values of a Mesh body's [values] (the text before its
/// effect) as their names and GLSL, in order. Each read of the material's
/// input scalar i is [input] of i, and a read past the inputs is
/// `Object.sObjectMaterialTime`. [only] keeps the values of those names and
/// the values they read, and null keeps every value. Throws
/// [FormatException] for a read outside the inputs and the time.
List<(String, String)> bodyPreShaders(
  String values,
  Map<String, Object?> slot,
  String Function(int input) input, {
  Set<String>? only,
}) {
  if (values.trim().isEmpty) return const [];
  final all = [
    for (final m in RegExp(
      r'^  (pre\d+) = (.*);$',
      multiLine: true,
    ).allMatches(values))
      (m[1]!, m[2]!),
  ];
  final keep = only == null ? null : {...only};
  if (keep != null) {
    for (final (n, e) in all.reversed) {
      if (!keep.contains(n)) continue;
      for (final r in RegExp(r'\b(pre\d+)\b').allMatches(e)) {
        keep.add(r[1]!);
      }
    }
  }
  final read = RegExp(r'uintBitsToFloat\(cb\d+\.data\[(\d+)\]\.([xyzw])\)');
  final inputs = slot['inputs'] as int;
  final rows = (slot['rows'] as List).cast<int>().toSet();
  FormatException? last;
  // The inputs follow the material's rows, and the rows' size is the one
  // that reads every input inside them.
  for (final size in rows) {
    final first = (size + 3) ~/ 4 * 4;
    try {
      return [
        for (final (n, e) in all)
          if (keep == null || keep.contains(n))
            (
              n,
              e.replaceAllMapped(read, (r) {
                final i = int.parse(r[1]!) * 4 + 'xyzw'.indexOf(r[2]!) - first;
                if (i == inputs) return 'Object.sObjectMaterialTime';
                if (i < 0 || i > inputs) {
                  throw const FormatException('a read outside the inputs');
                }
                return input(i);
              }),
            ),
      ];
    } on FormatException catch (e) {
      last = e;
    }
  }
  if (last != null) throw last;
  return const [];
}

/// The parameters and UV transforms of [slot] as members, each with the
/// scalars it fills. [name] gives a key's name or null.
List<SurfaceMember> surfaceMembers(
  Map<String, Object?> slot,
  String? Function(String key) name,
) {
  final out = <SurfaceMember>[];
  final taken = <String>{};
  String unique(String n) {
    var u = n;
    for (var i = 2; !taken.add(u); i++) {
      u = '$n$i';
    }
    return u;
  }

  for (final p in (slot['parameters'] as List? ?? const []).cast<Map>()) {
    final key = p['key'] as String;
    final width = switch (p['value'] as int) {
      0 => 1,
      1 => 2,
      2 => 3,
      _ => 4,
    };
    final buffer = (p['flags'] as int) & 2 != 0 ? 0 : 1;
    final row = p['row'] as int, input = p['input'] as int;
    final n = unique(_glslName(name(key), key));
    if (row >= 0) {
      out.add(
        SurfaceMember(n, key, [
          for (var i = 0; i < width; i++) (buffer, row + i),
        ]),
      );
    }
    if (input >= 0) {
      out.add(
        SurfaceMember(row >= 0 ? unique('${n}Input') : n, key, [
          for (var i = 0; i < width; i++) (2, input + i),
        ]),
      );
    }
  }
  for (final t in (slot['transforms'] as List? ?? const []).cast<Map>()) {
    final prefix = t['prefix'] as String;
    final buffer = (t['flags'] as int) & 2 != 0 ? 0 : 1;
    final base = _glslName(name(prefix), prefix);
    final rows = (t['rows'] as List).cast<int>();
    final ins = (t['inputs'] as List).cast<int>();
    for (final (k, n) in const [(0, 4), (1, 2)]) {
      if (rows[k] >= 0) {
        out.add(
          SurfaceMember(unique('${base}Uv$k'), '$prefix#$k', [
            for (var i = 0; i < n; i++) (buffer, rows[k] + i),
          ]),
        );
      }
      if (ins[k] >= 0) {
        out.add(
          SurfaceMember(unique('${base}Uv${k}Input'), '$prefix#$k', [
            for (var i = 0; i < n; i++) (2, ins[k] + i),
          ]),
        );
      }
    }
  }
  return out;
}

/// Returns a GLSL name for a key. The name is the key's name without the
/// `Material - ` prefix in lower camel case, as `diffuseColor`, or `p` and the
/// key's first eight hex digits. A name that starts with a digit or is a word
/// of GLSL, such as Ep205's `Texture`, has `p` before it.
String _glslName(String? name, String key) {
  if (name == null) return 'p${key.substring(0, 8)}';
  final words = name
      .replaceFirst(RegExp(r'^Material - ', caseSensitive: false), '')
      .split(RegExp(r'[^A-Za-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return 'p${key.substring(0, 8)}';
  final n = _camel(words);
  if (_glslWords.contains(n)) return 'p${n[0].toUpperCase()}${n.substring(1)}';
  return RegExp(r'^[0-9]').hasMatch(n) ? 'p$n' : n;
}

/// The GLSL keywords and built-in functions that a parameter's name could
/// take, which a member or a sampler of that name would hide or break.
const _glslWords = {
  'abs',
  'clamp',
  'cos',
  'cross',
  'distance',
  'dot',
  'exp',
  'exp2',
  'filter',
  'flat',
  'floor',
  'fract',
  'input',
  'length',
  'log',
  'log2',
  'max',
  'min',
  'mix',
  'mod',
  'normalize',
  'out',
  'output',
  'pow',
  'reflect',
  'refract',
  'sample',
  'sampler',
  'sign',
  'sin',
  'smooth',
  'smoothstep',
  'sqrt',
  'step',
  'tan',
  'texture',
  'uniform',
};

String _camel(List<String> words) => [
  words.first.toLowerCase(),
  for (final w in words.skip(1))
    w.isEmpty ? '' : '${w[0].toUpperCase()}${w.substring(1)}',
].join();
