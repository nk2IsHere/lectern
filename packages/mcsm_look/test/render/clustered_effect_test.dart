import 'dart:io';

import 'package:mcsm_look/src/render/builder/clustered_effect.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

/// [text] with the `#if` and `#elif` lines of the static features in
/// [values] resolved, as the program forms define them.
String _resolve(String text, Map<String, int> values) {
  bool eval(String e) {
    var x = e;
    for (final MapEntry(:key, :value) in values.entries) {
      x = x.replaceAll(RegExp('\\b$key\\b'), '$value');
    }
    return x
        .split('||')
        .any(
          (or) => or.split('&&').every((and) {
            final t = and.trim();
            final m = RegExp(r'^(.+?) == (\d+)$').firstMatch(t);
            if (m != null) {
              final sum = m[1]!
                  .split('+')
                  .fold(0, (a, b) => a + int.parse(b.trim()));
              return sum == int.parse(m[2]!);
            }
            return int.parse(t) != 0;
          }),
        );
  }

  final out = <String>[];
  final stack = <List<bool>>[]; // ours, taken, any taken
  for (final line in text.split('\n')) {
    final s = line.trim();
    final m = RegExp(r'^#(if|elif) (.+)$').firstMatch(s);
    final names = m == null
        ? <String>{}
        : {for (final n in RegExp(r'[A-Za-z_]\w*').allMatches(m[2]!)) n[0]!};
    final ours = m != null && names.every(values.containsKey);
    if (m != null && m[1] == 'if' && ours) {
      final v = eval(m[2]!);
      stack.add([true, v, v]);
      continue;
    }
    if (m != null && m[1] == 'elif' && stack.isNotEmpty && stack.last[0]) {
      final v = !stack.last[2] && eval(m[2]!);
      stack.last[1] = v;
      stack.last[2] = stack.last[2] || v;
      continue;
    }
    if (s.startsWith('#if')) {
      stack.add([false, true, true]);
    } else if (s == '#else' && stack.isNotEmpty && stack.last[0]) {
      stack.last[1] = !stack.last[2];
      continue;
    } else if (s == '#endif' && stack.isNotEmpty) {
      if (stack.removeLast()[0]) continue;
    }
    if (stack.every((k) => k[1])) out.add(line);
  }
  return out.join('\n');
}

final _input = RegExp(r'layout\(location = \d+\) in \w+ vsi\w+;');

void main() {
  test("the builder's vertex interface is mesh_clustered.vert's", () {
    final vs = File('$effectsDir/mesh/mesh_clustered.vert').readAsStringSync();
    for (var form = 0; form < 32; form++) {
      final v = {
        'SKINNED': form & 1,
        'TANGENT': form >> 1 & 1,
        'UV1': form >> 2 & 1,
        'ENLIGHTEN': form >> 3 & 1,
        'LIGHTMAP': form >> 4 & 1,
        'PULLED': 0,
      };
      final interface = clusteredVertexInterface(
        skinned: v['SKINNED'] == 1,
        tangent: v['TANGENT'] == 1,
        uv1: v['UV1'] == 1,
        enlighten: v['ENLIGHTEN'] == 1,
        lightmap: v['LIGHTMAP'] == 1,
      );
      expect(
        _input.allMatches(_resolve(vs, v)).map((m) => m[0]).toList(),
        _input.allMatches(interface).map((m) => m[0]).toList(),
        reason: '$v',
      );
    }
    final blocks = {
      for (final m in RegExp(
        r'#include "bodies/buffer_(\w+)\.glsl"',
      ).allMatches(vs))
        File(
          '$effectsDir/bodies/buffer_${m[1]}.glsl',
        ).readAsStringSync().split('uniform ')[1].split(' ').first,
      'BufferMaterialBase',
    };
    expect({
      for (final m in RegExp(r'uniform (\w+) \{').allMatches(
        clusteredVertexInterface(
          skinned: false,
          tangent: false,
          uv1: false,
          enlighten: false,
          lightmap: false,
        ),
      ))
        m[1],
    }, blocks);
  });

  test("the builder's pixel interface is mesh_clustered.frag's", () {
    final fs = _resolve(
      File('$effectsDir/mesh/mesh_clustered.frag').readAsStringSync(),
      {'PULLED': 0, 'GLOW': 1},
    );
    for (final line in clusteredPixelInterface.trim().split('\n')) {
      if (line.contains(' {} ') || line.contains('BufferMaterialBase')) {
        final name = line.split(' ')[1];
        final declared =
            fs.contains('uniform $name {') ||
            RegExp(r'#include "bodies/buffer_(\w+)\.glsl"')
                .allMatches(fs)
                .any(
                  (m) => File(
                    '$effectsDir/bodies/buffer_${m[1]}.glsl',
                  ).readAsStringSync().contains('uniform $name {'),
                ) ||
            name == 'BufferMaterialBase' &&
                fs.contains('#include "bodies/standard_block.glsl"');
        expect(declared, isTrue, reason: name);
      } else {
        expect(fs, contains(line));
      }
    }
    expect(
      RegExp(r'uniform \w*texture\w* \w+;').allMatches(fs).length,
      RegExp(
        r'uniform \w*texture\w* \w+;',
      ).allMatches(clusteredPixelInterface).length,
    );
  });
}
