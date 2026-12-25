import 'dart:io';

import 'package:mcsm_look/src/render/builder/clustered_effect.dart';
import 'package:mcsm_look/src/render/builder/sky_effect.dart';
import 'package:mcsm_look/src/render/builder/water_effect.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

/// [text] with the `#if` and `#elif` lines of the static features in
/// [values] resolved, as the program forms define them, and the library's
/// parts left out.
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
            if (t.startsWith('!')) return int.parse(t.substring(1).trim()) == 0;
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
    // The library's defines, which only an episode's cook sets.
    final library = RegExp(
      r'^#if(n?)def (MESH_LIBRARY|LIBRARY_\w+)$',
    ).firstMatch(s);
    if (library != null) {
      final v = library[1] == 'n';
      stack.add([true, v, v]);
      continue;
    }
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
    for (var form = 0; form < 64; form++) {
      final v = {
        'SKINNED': form & 1,
        'TANGENT': form >> 1 & 1,
        'UV1': form >> 2 & 1,
        'ENLIGHTEN': form >> 3 & 1,
        'LIGHTMAP': form >> 4 & 1,
        'CIN_LIGHTING': form >> 5 & 1,
        'PULLED': 0,
      };
      final interface = clusteredVertexInterface(
        skinned: v['SKINNED'] == 1,
        tangent: v['TANGENT'] == 1,
        uv1: v['UV1'] == 1,
        enlighten: v['ENLIGHTEN'] == 1,
        lightmap: v['LIGHTMAP'] == 1,
        cinematic: v['CIN_LIGHTING'] == 1,
      );
      final resolved = _resolve(vs, v);
      expect(
        _input.allMatches(resolved).map((m) => m[0]).toList(),
        _input.allMatches(interface).map((m) => m[0]).toList(),
        reason: '$v',
      );
      expect(_blocks(resolved), _blocks(interface), reason: '$v');
    }
  });

  test("the builder's pixel interface is mesh_clustered.frag's", () {
    final fs = File('$effectsDir/mesh/mesh_clustered.frag').readAsStringSync();
    for (var form = 0; form < 64; form++) {
      final v = {
        'LIGHTMAP': form & 1,
        'ENLIGHTEN': form >> 1 & 1,
        'ENV_LIGHTING': form >> 2 & 1,
        'CIN_LIGHTING': form >> 3 & 1,
        'LINE_DEPTH': form >> 4 & 1,
        'MAPS': form >> 5 & 1,
        'PULLED': 0,
        'GLOW': 1,
      };
      final resolved = _resolve(fs, v);
      final interface = clusteredPixelInterface(
        lightmap: v['LIGHTMAP'] == 1,
        enlighten: v['ENLIGHTEN'] == 1,
        environment: v['ENV_LIGHTING'] == 1,
        cinematic: v['CIN_LIGHTING'] == 1,
        lineDepth: v['LINE_DEPTH'] == 1,
        maps: v['MAPS'] == 1,
      );
      expect(_blocks(resolved), _blocks(interface), reason: '$v');
      expect(_resources(resolved), _resources(interface), reason: '$v');
    }
  });

  test("the pixel interface of a lit draw is mesh_lit.frag's", () {
    final fs = File('$effectsDir/mesh/mesh_lit.frag').readAsStringSync();
    for (var form = 0; form < 128; form++) {
      final v = {
        'LIGHTMAP': form & 1,
        'ENLIGHTEN': form >> 1 & 1,
        'MAPS': form >> 2 & 1,
        'CIN_LIGHTING': form >> 3 & 1,
        'AIR': form >> 4 & 1,
        'GLASS': form >> 5 & 1,
        'BOUNCE': form >> 6 & 1,
        'PULLED': 0,
      };
      final resolved = _resolve(fs, v);
      final interface = clusteredPixelInterface(
        lightmap: v['LIGHTMAP'] == 1,
        enlighten: v['ENLIGHTEN'] == 1,
        environment: true,
        cinematic: v['CIN_LIGHTING'] == 1,
        cascadeDepth: true,
        lineDepth: v['AIR'] == 1,
        maps: v['MAPS'] == 1,
        air: v['AIR'] == 1,
        glass: v['GLASS'] == 1,
        bounce: v['BOUNCE'] == 1,
      );
      expect(_blocks(resolved), _blocks(interface), reason: '$v');
      expect(_resources(resolved), _resources(interface), reason: '$v');
    }
  });

  test("the pixel interfaces of the sky are their stages'", () {
    final fs = File('$effectsDir/mesh/mesh_sky.frag').readAsStringSync();
    for (var form = 0; form < 4; form++) {
      final v = {
        'CIN_LIGHTING': form & 1,
        'ENV_LIGHTING': form >> 1 & 1,
        'PULLED': 0,
        'LIGHTMAP': 0,
        'ENLIGHTEN': 0,
        'MAPS': 0,
      };
      final resolved = _resolve(fs, v);
      final interface = skyPixelInterface(
        cinematic: v['CIN_LIGHTING'] == 1,
        environment: v['ENV_LIGHTING'] == 1,
      );
      // The body of the sky declares a block of its own.
      expect(resolved, contains('bodies/look_sky.glsl'));
      expect(
        {..._blocks(resolved), 'LookSky'},
        _blocks(interface),
        reason: '$v',
      );
      expect(_resources(resolved), _resources(interface), reason: '$v');
    }
    final cloud = _resolve(
      File('$effectsDir/mesh/mesh_sky_cloud.frag').readAsStringSync(),
      const {},
    );
    expect(cloud, contains('bodies/look_sky.glsl'));
    expect({..._blocks(cloud), 'LookSky'}, _blocks(skyCloudInterface));
    expect(_resources(cloud), _resources(skyCloudInterface));
  });

  test("a dome's program has the lights of its draw", () {
    String of({bool cinematic = false, bool environment = false}) =>
        skyDomeProgram(cinematic: cinematic, environment: environment).pixel;
    expect(of(), 'mesh/mesh_sky.frag');
    expect(of(environment: true), 'mesh/mesh_sky.ENV_LIGHTING_1.frag');
    expect(of(cinematic: true), 'mesh/mesh_sky.CIN_LIGHTING_1.frag');
  });

  test("the pixel interface of water is mesh_water.frag's", () {
    final fs = File('$effectsDir/mesh/mesh_water.frag').readAsStringSync();
    for (var form = 0; form < 96; form++) {
      final v = {
        'LIGHTMAP': form & 1,
        'ENLIGHTEN': form >> 1 & 1,
        'CIN_LIGHTING': form >> 2 & 1,
        'AIR': form >> 3 & 1,
        'DATA': (form >> 4) % 3,
        'BOUNCE': form ~/ 48,
      };
      final resolved = _resolve(fs, v);
      final interface = waterPixelInterface(
        lightmap: v['LIGHTMAP'] == 1,
        enlighten: v['ENLIGHTEN'] == 1,
        cinematic: v['CIN_LIGHTING'] == 1,
        air: v['AIR'] == 1,
        bounce: v['BOUNCE'] == 1,
      );
      expect(_blocks(resolved), _blocks(interface), reason: '$v');
      expect(_resources(resolved), _resources(interface), reason: '$v');
    }
  });
}

/// The uniform blocks that [text] declares, those of its included buffer
/// bodies and the standard block among them.
Set<String> _blocks(String text) => {
  for (final m in RegExp(r'uniform (\w+) \{').allMatches(text)) m[1]!,
  for (final m in RegExp(
    r'#include "bodies/buffer_(\w+)\.glsl"',
  ).allMatches(text))
    File(
      '$effectsDir/bodies/buffer_${m[1]}.glsl',
    ).readAsStringSync().split('uniform ')[1].split(' ').first,
  if (text.contains('#include "bodies/look_values.glsl"')) 'BufferScene',
  if (text.contains('#include "Gi/bodies/probe_block.glsl"')) 'Probes',
  if (text.contains('#include "bodies/look_water.glsl"')) ...[
    'BufferWater',
    'BufferMaterialMain',
  ],
  if (text.contains('#include "bodies/standard_block.glsl"'))
    'BufferMaterialBase',
};

/// The textures, samplers and their pairs that [text] declares.
Set<String> _resources(String text) => {
  for (final m in RegExp(
    r'^(uniform \w*(?:texture|sampler)\w* \w+;|#define \w+_S s\d+)$',
    multiLine: true,
  ).allMatches(text))
    m[1]!,
};
