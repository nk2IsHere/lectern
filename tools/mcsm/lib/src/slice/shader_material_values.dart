import 'dart:convert';

import 'package:mcsm_convert/mcsm_convert.dart';

/// Moves a material's pre-shaders into its generated shaders: reads of the rows
/// they write become their GLSL, computed from the raw inputs the renderer
/// appends after the material buffer, then the material time (S2MaterialBuffers).
class MaterialValues {
  /// [slots] are the compiled slots of a slice's material records
  /// (s2MaterialRecord), whichever material they come from.
  MaterialValues(Iterable<Map<String, Object?>> slots) {
    for (final t in slots) {
      for (final p in (t['passes'] as List).cast<Map>()) {
        _byCrc[p['crc'] as String] ??= t;
      }
    }
  }

  final _byCrc = <String, Map>{};

  static final _read = RegExp(r'MATERIAL_(BASE|MAIN)\((\d+)\)(?:\.([xyzw]+))?');

  /// [head] and [body] of a shader of material [crc], with what its pre-shaders
  /// write computed in place; as they came when it reads none of it.
  (String, String) apply(String crc, String head, String body) {
    final t = _byCrc[crc];
    if (t == null || !body.contains('MATERIAL_')) return (head, body);
    final programs = (t['preShaders'] as List).cast<Map>();
    if (programs.isEmpty) return (head, body);

    final inputs = t['inputs'] as int;
    final declared = _declaredBuffer(head);
    if (declared == null) return (head, body);
    final (name, register, rows) = declared;
    final size =
        (t['rows'] as List)[name == 'BufferMaterialBase' ? 0 : 1] as int;
    final first = (size + 3) ~/ 4;
    String scalar(int i) =>
        'uintBitsToFloat($register.data[${first + i ~/ 4}].${'xyzw'[i % 4]})';

    final code = base64Decode(t['preShaderCode'] as String? ?? '');
    final g = preShaderGlsl(
      code,
      [for (final p in programs) p['at'] as int],
      (i) => i < inputs ? scalar(i) : '0.0',
      time: scalar(inputs),
    );
    if (g == null) return (head, body);

    // The last writer of a scalar wins, as in the interpreter's run.
    final written = <(String, int), String>{};
    for (var k = 0; k < programs.length; k++) {
      final p = programs[k];
      final at = p['row'] as int;
      if (at < 0) continue;
      final type = p['value'] as int;
      final buffer = (p['flags'] as int) & 2 != 0 ? 'BASE' : 'MAIN';
      for (var l = 0; l < (type < 4 ? type + 1 : 4); l++) {
        written[(buffer, at + l)] = '${g.results[k]}.${'xyzw'[l]}';
      }
    }

    var used = false;
    final named = body.replaceAllMapped(_read, (m) {
      final row = int.parse(m[2]!);
      final lanes = (m[3] ?? 'xyzw').split('');
      final parts = [
        for (final l in lanes)
          written[(m[1]!, row * 4 + 'xyzw'.indexOf(l))] ??
              'MATERIAL_${m[1]}($row).$l',
      ];
      if (!parts.any((p) => p.startsWith('pre'))) return m[0]!;
      used = true;
      return parts.length == 1
          ? parts.single
          : 'vec${parts.length}(${parts.join(', ')})';
    });
    if (!used) return (head, body);

    final needed = first + (inputs + 1 + 3) ~/ 4;
    final grown = head.replaceFirst(
      'uniform $name { uvec4 data[$rows]; } $register;',
      'uniform $name { uvec4 data[${needed > rows ? needed : rows}]; } $register;',
    );
    final names = [
      for (final l in g.lines) RegExp(r'^vec4 (\w+) = ').firstMatch(l)![1]!,
    ];
    final values = StringBuffer()
      ..writeln('vec4 ${names.join(', ')};')
      ..writeln('void materialValues() {');
    for (final l in g.lines) {
      values.writeln('  ${l.substring('vec4 '.length)}');
    }
    values.writeln('}');
    return (
      grown,
      '$values${named.replaceFirst('void shaderMain() {', 'void shaderMain() {\n  materialValues();')}',
    );
  }

  /// The material buffer a shader declares, Main first: name, register, rows.
  static (String, String, int)? _declaredBuffer(String head) {
    for (final name in const ['BufferMaterialMain', 'BufferMaterialBase']) {
      final m = RegExp(
        'uniform $name \\{ uvec4 data\\[(\\d+)\\]; \\} (cb\\d+);',
      ).firstMatch(head);
      if (m != null) return (name, m[2]!, int.parse(m[1]!));
    }
    return null;
  }
}
