import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show listSlashed;

import '../slice/shader_native.dart' show effectsFile;

/// The Mesh effect's programs merged per lighting key (the one-builder spec,
/// G1): one program holds the framework once and each material's own code
/// (its pre-shader values and surface), chosen by the surface index and
/// flag bits a draw's material row carries. The slice's programs of one
/// material each stay as the merged ones' reference.
///
/// A group is a key (features, pass), the surface flags (a program's
/// registers are its heaviest member's: the treasure room's main pass at
/// 30 s 0.88 ms merged so, 1.28 by key alone), HAS_O1 and the vertex
/// inputs, which a pool binds per bucket. Its members' buffer, sampler and
/// varying slots differ: the merged program declares each by name, its
/// varyings at canonical locations.

/// The flags read at run time, by bit (`SURF(X)` in effects/mesh.glsl).
const mergedFlagBits = [
  'SPECULAR',
  'DIELECTRIC',
  'SHEEN',
  'REFLECTS',
  'NORMAL',
  'UNTINTED',
  'IN_TEXCOORD5',
  'IN_COLOR0',
  'IN_COLOR1',
  'TWO_SIDED',
  'NO_CLAMP',
  'HAS_HBAO',
  'ALPHA_LAYER',
];

/// The frame textures whose presence is a member's flag or follows one, so
/// they don't split a group: HBAO (HAS_HBAO), the transparent layer's depth
/// (ALPHA_LAYER) and the environment map (read by specular materials only).
const _flaggedTextures = {
  'Sampler_HBAO',
  'Sampler_sAlphaMeshLinearDepth',
  'Sampler_sEnvironmentMap',
};

/// The defines a program of one material sets from its interface, which a
/// merged program reads as flags or sets per material.
const _interfaceDefines = {'TWO_SIDED', 'NO_CLAMP', 'HAS_HBAO', 'HAS_O1'};

/// Canonical varying order: the locations a merged program's stages agree
/// on.
const _varyingOrder = [
  'TEXCOORD0',
  'TEXCOORD1',
  'TEXCOORD2',
  'TEXCOORD3',
  'TEXCOORD4',
  'TEXCOORD5',
  'TEXCOORD6',
  'TEXCOORD7',
  'COLOR0',
  'COLOR1',
];

/// One stage of a slice program, read into the parts a merge needs.
class MeshStage {
  MeshStage._(
    this.preamble,
    this.blocks,
    this.textures,
    this.samplers,
    this.inputs,
    this.outputs,
    this.helpers,
    this.defines,
    this.body,
    this.mainLines,
    this.declarations,
  );

  /// Up to the first declaration: version, extensions, precision.
  final String preamble;

  /// Uniform blocks by name: (declaration, instance).
  final Map<String, (String, String)> blocks;

  /// Textures and texel buffers by name: their type.
  final Map<String, String> textures;

  /// Sampler slots by the texture they sample (`<tex>_S sN`).
  final Map<String, String> samplers;

  /// Varyings in by semantic: their GLSL name (psiN, vsiN_SEM); vertex
  /// inputs with their declaration lines.
  final Map<String, String> inputs;

  /// Varyings out by semantic: the register they are written from (oN).
  final Map<String, String> outputs;

  /// Helper functions the translation declares, one a line.
  final List<String> helpers;

  /// `#define` lines: name → value ('' when none), in order.
  final Map<String, String> defines;

  /// The include's path (`Mesh/bodies/<hash>.glsl`).
  final String body;

  /// The lines of main before `shaderMain();` (vertex inputs).
  final List<String> mainLines;

  /// Declaration lines kept as they are (vertex inputs, invariants).
  final List<String> declarations;

  static final _block = RegExp(
    r'^uniform (\w+) \{[^}]*\} (\w+);',
    multiLine: true,
  );

  /// [glsl] read, or null when it is not a program the merge takes: no
  /// body, or a varying packed behind another's register.
  static MeshStage? parse(String glsl) {
    final include = RegExp(
      r'^#include "([^"]+)"$',
      multiLine: true,
    ).firstMatch(glsl);
    if (include == null) return null;
    final firstUniform = glsl.indexOf('\nuniform ');
    if (firstUniform < 0) return null;
    final preamble = glsl.substring(0, firstUniform + 1);
    final blocks = <String, (String, String)>{
      for (final m in _block.allMatches(glsl)) m[1]!: (m[0]!, m[2]!),
    };
    final textures = <String, String>{
      for (final m in RegExp(
        r'^uniform (\w*texture\w*|\w*sampler\w+) (\w+);',
        multiLine: true,
      ).allMatches(glsl))
        if (m[1] != 'sampler') m[2]!: m[1]!,
    };
    final defines = <String, String>{};
    for (final m in RegExp(
      r'^#define (\w+)(?: (.*))?$',
      multiLine: true,
    ).allMatches(glsl.substring(firstUniform))) {
      defines[m[1]!] = m[2] ?? '';
    }
    final samplers = <String, String>{
      for (final e in defines.entries)
        if (e.key.endsWith('_S') && RegExp(r'^s\d+$').hasMatch(e.value))
          e.key.substring(0, e.key.length - 2): e.value,
    };
    final inputs = <String, String>{};
    final declarations = <String>[];
    for (final m in RegExp(
      r'^(layout\(location = \d+\) in \w+ (\w+); // (\w+)\(r\d+\)( \w+\(r\d+\))?)$',
      multiLine: true,
    ).allMatches(glsl)) {
      // Two varyings in one register (_packedPosition's case).
      if (m[4] != null) return null;
      inputs[m[3]!] = m[2]!;
      declarations.add(m[1]!);
    }
    final outputs = <String, String>{};
    for (final m in RegExp(
      r'^layout\(location = (\d+)\) out vec4 (?:vso|pso)\d+; // (\w+)\(r\d+\)( \w+\(r\d+\))?$',
      multiLine: true,
    ).allMatches(glsl)) {
      if (m[3] != null) return null;
      outputs[m[2]!] = 'o${m[1]}';
    }
    final helpers = [
      for (final m in RegExp(
        r'^\w+ dx\w+\([^\n]*\) \{[^\n]*\}$',
        multiLine: true,
      ).allMatches(glsl))
        m[0]!,
    ];
    final main = glsl.indexOf('void main() {');
    final mainLines = <String>[];
    if (main >= 0) {
      for (final line in glsl.substring(main).split('\n').skip(1)) {
        if (line.trim() == 'shaderMain();') break;
        mainLines.add(line);
      }
    }
    for (final line in const ['invariant gl_Position;']) {
      if (glsl.contains('\n$line\n')) declarations.add(line);
    }
    return MeshStage._(
      preamble,
      blocks,
      textures,
      samplers,
      inputs,
      outputs,
      helpers,
      defines,
      include[1]!,
      mainLines,
      declarations,
    );
  }
}

/// A material's own code in a body: its pre-shader values (declaration and
/// `materialValues`), its surface flags and its functions.
class MaterialPart {
  MaterialPart(this.pre, this.values, this.flags, this.functions);

  /// How many `pre` values it declares.
  final int pre;

  /// `materialValues`'s statements; empty when it has none.
  final String values;

  /// Its `SURFACE_X` defines.
  final Set<String> flags;

  /// Its functions by name: (return type, parameters, whole text).
  final Map<String, (String, String, String)> functions;

  static final _fn = RegExp(r'^(\w+) (\w+)\(([^)]*)\) \{$');

  /// The part of [body] after [headLast], the framework head's last line:
  /// surface defines and whole functions up to the first other line, which
  /// must be one of [tailFirst], a first line of the framework's tail (a
  /// part read short would leave a dispatcher's case out).
  static MaterialPart? of(String body, String headLast, Set<String> tailFirst) {
    var pre = 0;
    var values = '';
    final preDecl = RegExp(
      r'^vec4 (pre\d+(?:, pre\d+)*);$',
      multiLine: true,
    ).firstMatch(body);
    if (preDecl != null) pre = preDecl[1]!.split(', ').length;
    final mv = RegExp(
      r'^void materialValues\(\) \{\n([\s\S]*?)^\}$',
      multiLine: true,
    ).firstMatch(body);
    if (mv != null) values = mv[1]!;
    final at = body.indexOf('\n$headLast\n');
    if (at < 0) return null;
    final lines = body.substring(at + headLast.length + 2).split('\n');
    final flags = <String>{};
    final functions = <String, (String, String, String)>{};
    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      if (line.trim().isEmpty) {
        i++;
        continue;
      }
      final flag = RegExp(r'^#define (SURFACE_\w+)$').firstMatch(line);
      if (flag != null) {
        flags.add(flag[1]!);
        i++;
        continue;
      }
      final fn = _fn.firstMatch(line);
      if (fn == null) {
        if (!tailFirst.contains(line)) return null;
        break;
      }
      final text = StringBuffer();
      var depth = 0;
      do {
        final l = lines[i];
        text.writeln(l);
        depth += '{'.allMatches(l).length - '}'.allMatches(l).length;
        i++;
      } while (depth > 0 && i < lines.length);
      functions[fn[2]!] = (fn[1]!, fn[3]!, text.toString());
    }
    return MaterialPart(pre, values, flags, functions);
  }
}

/// One slice program of the Mesh effect: its file stem and stages.
class MeshMember {
  MeshMember(this.stem, this.frag, this.vert, this.fragPart, this.vertPart);
  final String stem;
  final MeshStage frag, vert;
  final MaterialPart fragPart, vertPart;

  /// The flags this member's merged program reads at run time.
  int get flagBits {
    var bits = 0;
    final on = {
      for (final f in fragPart.flags) f.replaceFirst('SURFACE_', ''),
      for (final d in frag.defines.keys)
        if (d.startsWith('IN_') || _interfaceDefines.contains(d)) d,
      if (frag.textures.containsKey('Sampler_sAlphaMeshLinearDepth'))
        'ALPHA_LAYER',
    };
    for (var i = 0; i < mergedFlagBits.length; i++) {
      if (on.contains(mergedFlagBits[i])) bits |= 1 << i;
    }
    return bits;
  }

  /// The group: key, compile-time flags and vertex inputs.
  String get group {
    final p = stem.split('.');
    final split = [
      ...({
          ...fragPart.flags,
          ...vertPart.flags,
        }.map((f) => f.replaceFirst('SURFACE_', '').toLowerCase()).toList()
        ..sort()),
      if (frag.defines.containsKey('HAS_O1')) 'o1',
    ];
    // The vertex inputs (a bucket binds one pool's streams) and the frame
    // textures (`#ifdef <name>_S` chooses code in the framework).
    final ins = [
      ...(vert.inputs.keys.toList()..sort()),
      '|',
      ...(frag.textures.keys
          .where(
            (t) =>
                !t.startsWith('Sampler_sMaterialInput') &&
                !_flaggedTextures.contains(t),
          )
          .toList()
        ..sort()),
    ].join(',');
    final h = sha1.convert(utf8.encode(ins)).toString().substring(0, 8);
    return [p[1], p[2], p[3], p[4], ...split, h].join('.');
  }
}

/// [body] with each function of [part] and its pre-shader values renamed
/// for member [i], its material buffer registers read by their merged
/// names ([registers]: cbN → name).
String _renamed(
  String text,
  Iterable<String> names,
  int i,
  Map<String, String> registers,
) {
  var out = text;
  for (final n in names) {
    out = out.replaceAll(RegExp('\\b$n\\('), '${n}_$i(');
  }
  registers.forEach((from, to) {
    out = out.replaceAll(RegExp('\\b$from\\.data'), '$to.data');
  });
  return out;
}

/// The zero of a GLSL return type, for a dispatcher's default.
String _zero(String type) => switch (type) {
  'float' => '0.0',
  'int' => '0',
  'uint' => '0u',
  _ => '$type(0.0)',
};

/// The merged names of the material buffers.
const mergedBlocks = {
  'BufferMaterialBase': 'mergedBase',
  'BufferMaterialMain': 'mergedMain',
};

/// A merged program: its stages and body in slice form, and what each
/// member's draws carry.
class MergedProgram {
  MergedProgram(
    this.name,
    this.frag,
    this.vert,
    this.fragBody,
    this.vertBody,
    this.members,
  );
  final String name;
  final String frag, vert, fragBody, vertBody;

  /// Member stem → (surface index, flag bits, sampler slots of the pixel
  /// and the vertex stage: merged → own).
  final Map<String, (int, int, Map<int, int>, Map<int, int>)> members;
}

/// The checkout's framework of a stage, split where a material's code goes:
/// (head, tail), the head's last line, which a body carries before its
/// material part, and the tail's first line.
(String, String, String, String) _framework(String file, {String prefix = ''}) {
  final text = effectsFile(file).readAsStringSync();
  final at = text.indexOf('// SURFACE');
  final head = '$prefix${text.substring(0, at)}';
  final tail = text.substring(at + '// SURFACE'.length);
  return (
    head,
    tail,
    head.trimRight().split('\n').last,
    tail.split('\n').firstWhere((l) => l.trim().isNotEmpty),
  );
}

/// The first line of the pixel framework's tail before the surface flags
/// were read at run time: the bodies of slices made before (G1.2).
const _legacyPixelTail = '#ifdef SURFACE_UNLIT';

/// The merged form of [members], all of one group.
MergedProgram mergeMesh(String name, List<MeshMember> members) {
  final (fragHead, fragTail, _, _) = _framework('mesh.glsl');
  final common = effectsFile('common.glsl').readAsStringSync();
  final (vertHead, vertTail, _, _) = _framework(
    'mesh_vertex.glsl',
    prefix: '$common\n',
  );
  final fragSampled = _sampled(members.map((m) => m.frag));
  final vertSampled = _sampled(members.map((m) => m.vert));
  Map<int, int> slots(MeshStage s, List<String> sampled) => {
    for (final e in s.samplers.entries)
      sampled.indexOf(e.key): int.parse(e.value.substring(1)),
  };
  final out = <String, (int, int, Map<int, int>, Map<int, int>)>{};
  for (final (i, m) in members.indexed) {
    out[m.stem] = (
      i,
      m.flagBits,
      slots(m.frag, fragSampled),
      slots(m.vert, vertSampled),
    );
  }
  // The varyings both stages agree on.
  final semantics =
      {
          for (final m in members) ...m.frag.inputs.keys,
          for (final m in members) ...m.vert.outputs.keys,
        }.where(_varyingOrder.contains).toList()
        ..sort((a, b) => _varyingOrder.indexOf(a) - _varyingOrder.indexOf(b));
  return MergedProgram(
    name,
    _stage(members, (m) => m.frag, semantics, fragment: true, body: name),
    _stage(members, (m) => m.vert, semantics, fragment: false, body: name),
    _body(members, (m) => m.fragPart, (m) => m.frag, fragHead, fragTail),
    _body(members, (m) => m.vertPart, (m) => m.vert, vertHead, vertTail),
    out,
  );
}

/// The textures the [stages] sample, sorted: a merged stage's sampler
/// slots in order.
List<String> _sampled(Iterable<MeshStage> stages) =>
    {for (final s in stages) ...s.samplers.keys}.toList()..sort();

/// A merged stage's declarations, defines and main in slice form.
String _stage(
  List<MeshMember> members,
  MeshStage Function(MeshMember) stageOf,
  List<String> semantics, {
  required bool fragment,
  required String body,
}) {
  final stages = members.map(stageOf).toList();
  final first = stages.first;
  final o = StringBuffer(first.preamble);
  final blocks = <String, String>{};
  final rows = <String, int>{};
  for (final s in stages) {
    s.blocks.forEach((name, b) {
      final merged = mergedBlocks[name];
      if (merged == null) {
        blocks.putIfAbsent(name, () => b.$1);
        return;
      }
      final n = int.parse(RegExp(r'data\[(\d+)\]').firstMatch(b.$1)![1]!);
      if (n > (rows[name] ?? 0)) rows[name] = n;
    });
  }
  blocks.values.forEach(o.writeln);
  rows.forEach((name, n) {
    o.writeln('uniform $name { uvec4 data[$n]; } ${mergedBlocks[name]};');
  });
  final textures = <String, String>{};
  for (final s in stages) {
    textures.addAll(s.textures);
  }
  textures.forEach((n, type) => o.writeln('uniform $type $n;'));
  // The samplers numbered over the textures they sample, as the shader
  // index reads slots (`s<n>`).
  final sampled = _sampled(stages);
  for (var i = 0; i < sampled.length; i++) {
    o.writeln('uniform sampler s$i;');
  }
  if (fragment) {
    for (final (l, sem) in semantics.indexed) {
      o.writeln('layout(location = $l) in vec4 psi$l; // $sem(r$l)');
    }
    for (final reg in first.outputs.values) {
      final n = reg.substring(1);
      o
        ..writeln('uvec4 $reg = uvec4(0u);')
        ..writeln('layout(location = $n) out vec4 pso$n; // SV_Target$n(r$n)');
    }
  } else {
    // The inputs are the group's, the same for every member.
    final registers = <String>{
      for (final l in first.mainLines)
        ?RegExp(r'^\s*(v\d+) = ').firstMatch(l)?[1],
    };
    for (final r in registers) {
      o.writeln('uvec4 $r;');
    }
    first.declarations.where((d) => d.startsWith('layout')).forEach(o.writeln);
    for (final (l, sem) in semantics.indexed) {
      o
        ..writeln('uvec4 o$l = uvec4(0u);')
        ..writeln('layout(location = $l) out vec4 vso$l; // $sem(r$l)');
    }
    o
      ..writeln('uvec4 oPosition = uvec4(0u);')
      ..writeln('invariant gl_Position;');
  }
  stages.expand((s) => s.helpers).toSet().forEach(o.writeln);
  // The key's features: the same in every member.
  first.defines.forEach((k, v) {
    if (v.isEmpty && !_interfaceDefines.contains(k)) o.writeln('#define $k');
  });
  for (final d in _interfaceDefines) {
    if (stages.any((s) => s.defines.containsKey(d))) o.writeln('#define $d');
  }
  final defined = <String>{};
  for (final s in stages) {
    for (final k in s.defines.keys.where((k) => k.endsWith('_B'))) {
      final block = k.substring(0, k.length - 2);
      if (!defined.add(k)) continue;
      final merged = mergedBlocks[block];
      o.writeln('#define $k ${merged ?? s.blocks[block]?.$2 ?? block}');
    }
  }
  for (final (i, t) in sampled.indexed) {
    o.writeln('#define ${t}_S s$i');
  }
  if (fragment) {
    for (final (l, sem) in semantics.indexed) {
      o.writeln('#define IN_$sem psi$l');
    }
  } else {
    first.defines.forEach((k, v) {
      if (k.startsWith('IN_') && v.isNotEmpty) o.writeln('#define $k $v');
    });
    for (final (l, sem) in semantics.indexed) {
      o.writeln('#define V_$sem o$l');
    }
    o.writeln('#define V_POSITION oPosition');
  }
  if (members.any((m) => m.frag.defines.containsKey('LOBE_POWER'))) {
    o.writeln('#define LOBE_POWER mergedLobePower');
  }
  o
    ..writeln(
      '#include "Mesh/bodies/merged_$body.${fragment ? 'frag' : 'vert'}.glsl"',
    )
    ..writeln()
    ..writeln('void main() {');
  if (!fragment) first.mainLines.forEach(o.writeln);
  o.writeln('  shaderMain();');
  if (fragment) {
    for (final reg in first.outputs.values) {
      o.writeln('  pso${reg.substring(1)} = uintBitsToFloat($reg);');
    }
  } else {
    for (var l = 0; l < semantics.length; l++) {
      o.writeln('  vso$l = uintBitsToFloat(o$l);');
    }
    o.writeln('  gl_Position = uintBitsToFloat(oPosition);');
  }
  o.writeln('}');
  return o.toString();
}

/// A merged stage's body: the members' parts renamed, their dispatchers and
/// the checkout's framework around them.
String _body(
  List<MeshMember> members,
  MaterialPart Function(MeshMember) partOf,
  MeshStage Function(MeshMember) stageOf,
  String head,
  String tail,
) {
  // A flag every member has, or none, is a constant, so the compiler folds
  // its blocks as in a program of one material; only the flags the members
  // differ in are read at run time (perf: Ep201's merged main pass 1.10 ms
  // against 0.78 from its records, its flagged blocks kept both ways).
  final all = members.fold(-1, (a, m) => a & m.flagBits);
  final any = members.fold(0, (a, m) => a | m.flagBits);
  final o = StringBuffer()
    ..writeln('uint mergedSurface, mergedFlags;')
    ..writeln('#define SURF(X) SURF_##X');
  for (final (i, f) in mergedFlagBits.indexed) {
    final bit = 1 << i;
    o.writeln(
      '#define SURF_$f ${all & bit != 0
          ? 'true'
          : any & bit == 0
          ? 'false'
          : '((mergedFlags & ${bit}u) != 0u)'}',
    );
  }
  final parts = members.map(partOf).toList();
  final pre = parts.fold(0, (a, p) => p.pre > a ? p.pre : a);
  if (pre > 0) {
    o.writeln('vec4 ${[for (var i = 0; i < pre; i++) 'pre$i'].join(', ')};');
  }
  o.writeln('float mergedLobePower;');
  // The rows of each material buffer the member's copy takes.
  o.writeln('uint ${mergedBlocks.keys.map((b) => 'mergedRows$b').join(', ')};');
  final cases = StringBuffer();
  for (final (i, m) in members.indexed) {
    final s = stageOf(m);
    final registers = {
      for (final b in mergedBlocks.keys)
        if (s.blocks[b] case final d?) d.$2: mergedBlocks[b]!,
    };
    final lobe = s.defines['LOBE_POWER'];
    o
      ..writeln('void materialValues_$i() {')
      ..write(_renamed(parts[i].values, const [], i, registers));
    if (lobe != null && lobe.isNotEmpty) {
      o.writeln(
        '  mergedLobePower = ${_renamed(lobe, const [], i, registers)};',
      );
    }
    o.writeln('}');
    cases.writeln('  case ${i}u:');
    for (final b in mergedBlocks.keys) {
      final d = s.blocks[b];
      final n = d == null
          ? 0
          : int.parse(RegExp(r'data\[(\d+)\]').firstMatch(d.$1)![1]!);
      cases.writeln('    mergedRows$b = ${n}u;');
    }
    cases.writeln('    break;');
  }
  o
    ..writeln('void materialValues() {')
    ..writeln('  switch (mergedSurface) {');
  for (var i = 0; i < members.length; i++) {
    o.writeln('  case ${i}u: materialValues_$i(); break;');
  }
  o
    ..writeln('  }')
    ..writeln('}')
    ..writeln('// The draw\'s material: its surface, flags and rows.')
    ..writeln('void mergedBegin(uvec4 header) {')
    ..writeln('  mergedSurface = header.x;')
    ..writeln('  mergedFlags = header.y;')
    ..writeln('  switch (mergedSurface) {')
    ..write(cases)
    ..writeln('  }')
    ..writeln('}')
    ..write(head);
  // The flags some member has; the compile-time ones are the group's.
  for (final f in {for (final p in parts) ...p.flags}) {
    o.writeln('#define $f');
  }
  // Each function the members define: theirs renamed, then one that calls
  // the draw's.
  final signatures = <String, (String, String)>{};
  for (final (i, p) in parts.indexed) {
    final names = p.functions.keys.toList();
    for (final MapEntry(key: n, value: (type, params, text))
        in p.functions.entries) {
      signatures.putIfAbsent(n, () => (type, params));
      o.write(_renamed(text, names, i, const {}));
    }
  }
  signatures.forEach((n, sig) {
    final (type, params) = sig;
    final args = params.trim().isEmpty
        ? ''
        : params.split(',').map((p) => p.trim().split(' ').last).join(', ');
    o
      ..writeln('$type $n($params) {')
      ..writeln('  switch (mergedSurface) {');
    for (final (i, p) in parts.indexed) {
      if (!p.functions.containsKey(n)) continue;
      o.writeln(
        type == 'void'
            ? '  case ${i}u: ${n}_$i($args); return;'
            : '  case ${i}u: return ${n}_$i($args);',
      );
    }
    o.writeln('  }');
    if (type != 'void') o.writeln('  return ${_zero(type)};');
    o.writeln('}');
  });
  o.write(
    tail.replaceFirst(
      'void shaderMain() {\n',
      'void shaderMain() {\n  materialValues();\n',
    ),
  );
  return o.toString();
}

/// The Mesh programs of a slice's shader tree [src] (`shaders/programs`)
/// merged per group; the stems refused keep only their own programs.
({List<MergedProgram> programs, List<String> refused}) mergeSliceMesh(
  String src,
) {
  final (_, _, fragLast, fragFirst) = _framework('mesh.glsl');
  final common = effectsFile('common.glsl').readAsStringSync();
  final (_, _, vertLast, vertFirst) = _framework(
    'mesh_vertex.glsl',
    prefix: '$common\n',
  );
  final stems = <String, Map<String, String>>{};
  final dir = Directory('$src/Mesh');
  for (final f in listSlashed(dir, recursive: true).whereType<File>()) {
    if (f.path.contains('/bodies/')) continue;
    final name = f.uri.pathSegments.last;
    final dot = name.lastIndexOf('.');
    (stems[name.substring(0, dot)] ??= {})[name.substring(dot + 1)] = f.path;
  }
  final bodies = <String, String>{};
  String body(String rel) =>
      bodies[rel] ??= File('$src/$rel').readAsStringSync();
  final groups = SplayTreeMap<String, List<MeshMember>>();
  final refused = <String>[];
  for (final stem in stems.keys.toList()..sort()) {
    final s = stems[stem]!;
    final fragPath = s['frag'], vertPath = s['vert'];
    final frag = fragPath == null
        ? null
        : MeshStage.parse(File(fragPath).readAsStringSync());
    final vert = vertPath == null
        ? null
        : MeshStage.parse(File(vertPath).readAsStringSync());
    // A clip distance (a cascade's) has no canonical slot yet.
    if (frag == null || vert == null || vert.defines.containsKey('V_CLIP')) {
      refused.add(stem);
      continue;
    }
    final fp = MaterialPart.of(body(frag.body), fragLast, {
      fragFirst,
      _legacyPixelTail,
    });
    final vp = MaterialPart.of(body(vert.body), vertLast, {vertFirst});
    if (fp == null || vp == null) {
      refused.add(stem);
      continue;
    }
    final m = MeshMember(stem, frag, vert, fp, vp);
    (groups[m.group] ??= []).add(m);
  }
  return (
    programs: [for (final e in groups.entries) mergeMesh(e.key, e.value)],
    refused: refused,
  );
}

/// What draws of [programs] carry, for the renderer: each member stem's
/// merged program, surface index, flag bits and sampler slots.
String mergedIndex(List<MergedProgram> programs) {
  final out = SplayTreeMap<String, Object?>();
  for (final p in programs) {
    p.members.forEach((stem, m) {
      final (surface, flags, pixel, vertex) = m;
      Map<String, int> named(Map<int, int> s) =>
          SplayTreeMap.of({for (final e in s.entries) '${e.key}': e.value});
      out[stem] = {
        'program': p.name,
        'surface': surface,
        'flags': flags,
        'pixelSamplers': named(pixel),
        'vertexSamplers': named(vertex),
      };
    });
  }
  return const JsonEncoder.withIndent(' ').convert(out);
}
