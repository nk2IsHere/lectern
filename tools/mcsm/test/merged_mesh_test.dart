import 'dart:convert';
import 'dart:io';

import 'package:mcsm_tool/src/cook/merged_mesh.dart';
import 'package:mcsm_tool/src/slice/shader_native.dart' show effectsFile;
import 'package:test/test.dart';

/// The line before a body's material part and the first after it, as the
/// checkout's effect files have them.
(String, String) _around(String file, {String prefix = ''}) {
  final text = '$prefix${effectsFile(file).readAsStringSync()}';
  final at = text.indexOf('// SURFACE');
  return (
    text.substring(0, at).trimRight().split('\n').last,
    text
        .substring(at + '// SURFACE'.length)
        .split('\n')
        .firstWhere((l) => l.trim().isNotEmpty),
  );
}

String _frag(String register, String body) =>
    '''
#version 460 core
precision highp float;
uniform BufferCamera { vec4 a; } Camera;
uniform BufferMaterialMain { uvec4 data[${register == 'cb2' ? 3 : 5}]; } $register;
uniform texture2D Sampler_sMaterialInput0; // t0
uniform sampler s${register == 'cb2' ? 0 : 1};
uvec4 v0;
layout(location = 0) in vec4 psi0; // TEXCOORD0(r0)
uvec4 o0 = uvec4(0u);
layout(location = 0) out vec4 pso0; // SV_Target0(r0)
#define ALLOW_HBAO
#define BufferCamera_B cb0
#define BufferMaterialMain_B $register
#define Sampler_sMaterialInput0_S s${register == 'cb2' ? 0 : 1}
#define IN_TEXCOORD0 psi0
#include "Mesh/bodies/$body.glsl"

void main() {
  v0 = floatBitsToUint(psi0);
  shaderMain();
  pso0 = uintBitsToFloat(o0);
}
''';

String _vert(String body) =>
    '''
#version 460 core
precision highp float;
uniform BufferCamera { vec4 a; } Camera;
uvec4 v0;
layout(location = 0) in vec4 vsi0_POSITION0; // POSITION0(r0)
uvec4 o0 = uvec4(0u);
layout(location = 0) out vec4 vso0; // TEXCOORD0(r0)
uvec4 o1 = uvec4(0u);
#define ALLOW_HBAO
#define BufferCamera_B cb0
#define IN_POSITION0 vsi0_POSITION0
#define V_TEXCOORD0 o0
#define V_POSITION o1
#include "Mesh/bodies/$body.glsl"

void main() {
  v0 = floatBitsToUint(vsi0_POSITION0);
  shaderMain();
  vso0 = uintBitsToFloat(o0);
  gl_Position = uintBitsToFloat(o1);
}
''';

/// Writes a slice's Mesh tree of two specular materials of one key into
/// [dir], one with a normal map and its material buffer in another
/// register, with [eol] as the line end of every file.
void _twoMaterials(String dir, {String eol = '\n'}) {
  final (fragLast, fragFirst) = _around('mesh.glsl');
  final (vertLast, vertFirst) = _around('mesh_vertex.glsl');
  void write(String rel, String text) => File('$dir/Mesh/$rel')
    ..createSync(recursive: true)
    ..writeAsStringSync(text.replaceAll('\n', eol));
  write(
    'bodies/a.glsl',
    'framework\n$fragLast\n#define SURFACE_SPECULAR\n'
        'void surface(SurfaceIn s, inout SurfaceOut o) {\n'
        '  o.albedo = vec3(1.0);\n}\n$fragFirst\nrest\n',
  );
  write(
    'bodies/b.glsl',
    'vec4 pre0, pre1;\nvoid materialValues() {\n'
        '  pre0 = vec4(uintBitsToFloat(cb4.data[3].x));\n}\n'
        'framework\n$fragLast\n#define SURFACE_SPECULAR\n'
        'vec3 surfaceNormal(SurfaceIn s) {\n  return vec3(0.0, 0.0, 1.0);\n}\n'
        'void surface(SurfaceIn s, inout SurfaceOut o) {\n'
        '  o.albedo = pre0.xyz;\n}\n$fragFirst\nrest\n',
  );
  write(
    'bodies/v.glsl',
    'framework\n$vertLast\nvec4 surfaceUv() {\n  return vec4(0.0);\n}\n'
        '$vertFirst\nrest\n',
  );
  const key = 'q0.s0000000000100.d00000008.p0';
  write('0/aaaa.$key.frag', _frag('cb2', 'a'));
  write('0/aaaa.$key.vert', _vert('v'));
  write('0/bbbb.$key.frag', _frag('cb4', 'b'));
  write('0/bbbb.$key.vert', _vert('v'));
}

void main() {
  test('two materials of a key merge into one program', () {
    final dir = Directory.systemTemp.createTempSync('merged_mesh');
    addTearDown(() => dir.deleteSync(recursive: true));
    _twoMaterials(dir.path);
    const key = 'q0.s0000000000100.d00000008.p0';
    final r = mergeSliceMesh(dir.path);
    expect(r.refused, isEmpty);
    expect(r.programs, hasLength(1));
    final p = r.programs.single;
    expect(p.members.keys, ['aaaa.$key', 'bbbb.$key']);
    final (surface, flags, samplers, _) = p.members['bbbb.$key']!;
    expect(surface, 1);
    expect(flags & (1 << mergedFlagBits.indexOf('SPECULAR')), isNonZero);
    expect(p.members['aaaa.$key']!.$2 & 1, 1);
    // The merged slot of each texture's sampler and the member's own.
    expect(samplers, {0: 1});
    expect(p.frag, contains('#define Sampler_sMaterialInput0_S s0'));
    // The material buffer by its merged name, as large as the largest.
    expect(
      p.frag,
      contains('uniform BufferMaterialMain { uvec4 data[5]; } mergedMain;'),
    );
    expect(p.frag, contains('#define BufferMaterialMain_B mergedMain'));
    expect(p.frag, contains('#define IN_TEXCOORD0 psi0'));
    // Each member's code renamed and reached by its surface index; a
    // function only one has returns zero for the other.
    expect(p.fragBody, contains('void surface_0(SurfaceIn s'));
    expect(p.fragBody, contains('case 1u: surface_1(s, o); return;'));
    expect(p.fragBody, contains('case 1u: return surfaceNormal_1(s);'));
    expect(p.fragBody, contains('return vec3(0.0);'));
    expect(p.fragBody, contains('pre0 = vec4(uintBitsToFloat(mergedMain.data'));
    expect(p.fragBody, contains('#define SURFACE_SPECULAR'));
    expect(p.fragBody, contains('    mergedRowsBufferMaterialMain = 5u;'));
    expect(p.vertBody, contains('case 0u: return surfaceUv_0();'));
    final index = jsonDecode(mergedIndex(r.programs)) as Map;
    expect((index['bbbb.$key'] as Map)['program'], p.name);
  });

  test('a Mesh tree with CRLF line ends merges as with LF', () {
    final lfDir = Directory.systemTemp.createTempSync('merged_lf');
    final crlfDir = Directory.systemTemp.createTempSync('merged_crlf');
    addTearDown(() {
      lfDir.deleteSync(recursive: true);
      crlfDir.deleteSync(recursive: true);
    });
    _twoMaterials(lfDir.path);
    _twoMaterials(crlfDir.path, eol: '\r\n');
    final lf = mergeSliceMesh(lfDir.path), crlf = mergeSliceMesh(crlfDir.path);
    expect(crlf.programs, hasLength(1));
    expect(crlf.refused, lf.refused);
    expect(crlf.programs.single.frag, lf.programs.single.frag);
    expect(crlf.programs.single.fragBody, lf.programs.single.fragBody);
    expect(crlf.programs.single.vertBody, lf.programs.single.vertBody);
  });

  test('materials of other surface flags get programs of their own', () {
    final dir = Directory.systemTemp.createTempSync('merged_mesh');
    addTearDown(() => dir.deleteSync(recursive: true));
    final (fragLast, fragFirst) = _around('mesh.glsl');
    final (vertLast, vertFirst) = _around('mesh_vertex.glsl');
    void write(String rel, String text) => File('${dir.path}/Mesh/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    for (final (name, flag) in [('a', ''), ('b', '#define SURFACE_SHEEN\n')]) {
      write(
        'bodies/$name.glsl',
        'framework\n$fragLast\n$flag'
            'void surface(SurfaceIn s, inout SurfaceOut o) {\n}\n'
            '$fragFirst\nrest\n',
      );
    }
    write(
      'bodies/v.glsl',
      'framework\n$vertLast\nvec4 surfaceUv() {\n  return vec4(0.0);\n}\n'
          '$vertFirst\nrest\n',
    );
    const key = 'q0.s0000000000100.d00000008.p0';
    write('0/aaaa.$key.frag', _frag('cb2', 'a'));
    write('0/aaaa.$key.vert', _vert('v'));
    write('0/bbbb.$key.frag', _frag('cb2', 'b'));
    write('0/bbbb.$key.vert', _vert('v'));
    expect(mergeSliceMesh(dir.path).programs, hasLength(2));
  });

  test('a material part read short is refused', () {
    final (fragLast, _) = _around('mesh.glsl');
    final part = MaterialPart.of(
      'x\n$fragLast\nconst float k = 1.0;\nvoid surface() {\n}\n',
      fragLast,
      {'#ifndef SURF'},
    );
    expect(part, isNull);
  });
}
