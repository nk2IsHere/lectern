import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show readText;
import 'package:prismarine_shaders/prismarine_shaders.dart';

import '../slice/shader_bundle.dart';
import 'pulled_tt_program.dart' show ttMeshStage;

/// One of S1's programs in the effect form (the renderer merge's design,
/// M1a): [emitted], a program of mcsm_look_scene's `shaders/tt_mesh` (S1's
/// materials in flutter_scene's material form), as the shader index
/// reflects and the runner binds it, its arithmetic unchanged.
/// Includes are inlined and conditionals resolved but the backend's, so the
/// index sees exactly what is compiled; a `uniform sampler2D` becomes a
/// texture and a sampler paired by `#define <texture>_S s<n>`; vertex inputs
/// take the indexed form, copied into globals of their old names (also
/// struct fields'); the instance attributes come from the block `S1Object`;
/// the keep-alive terms (a zero uniform keeping unread inputs bound) are a
/// test that never passes.
String ttProgram(
  String emitted, {
  required List<String> includeDirs,
  bool vertex = false,
}) {
  final lines = <String>[];
  _preprocess(emitted, <String>{}, lines, includeDirs);
  var text = _keepAlive(_samplers(lines.join('\n')));
  // A texture's size or texel read without its sampler (the pairs above
  // split them) needs the samplerless functions, as S2's programs declare.
  if (RegExp(r'\b(textureSize|texelFetch)\(').hasMatch(text)) {
    text = text.contains(RegExp(r'^#version', multiLine: true))
        ? text.replaceFirstMapped(
            RegExp(r'^(#version[^\n]*\n)', multiLine: true),
            (m) => '${m[1]}$_samplerless\n',
          )
        : '$_samplerless\n$text';
  }
  // The position is invariant: the compiler computes it alike in every
  // program with the same expression, so the pulled form of a stage
  // (pulled_tt_program.dart), whose inputs come from storage, places each
  // vertex on the same bits as the stage itself.
  return vertex ? 'invariant gl_Position;\n${_vertexInputs(text)}' : text;
}

/// The emitted programs of [emittedDir] and S1's own shaders ([sources]:
/// a program's name to its GLSL file, `.vert` or `.frag` by [stages]) in
/// the effect form. The stages that draw meshes ([ttMeshStage]) draw in
/// pulled form only: they are returned by name, for cookTtPulled. The rest
/// go under `<out>/shaders/programs/S1/` (flat: the bundler shards them,
/// each shard a folder the shader index reads), compiled with [impellerc]
/// into `<out>/shaders/bundle/` when given. Returns the programs written,
/// the compile report and the mesh stages.
Future<(int, ShaderBundleReport?, Map<String, String>)> cookTtPrograms(
  String emittedDir,
  String out, {
  required List<String> includeDirs,
  Map<String, String> sources = const {},
  Map<String, String> stages = const {},
  String? impellerc,
}) async {
  final dst = Directory('$out/shaders/programs/S1');
  if (dst.existsSync()) dst.deleteSync(recursive: true);
  dst.createSync(recursive: true);
  var n = 0;
  final mesh = <String, String>{};
  void add(String name, String glsl) {
    final text = ttProgram(
      glsl,
      includeDirs: includeDirs,
      vertex: name.endsWith('.vert'),
    );
    if (ttMeshStage(name)) {
      mesh[name] = text;
    } else {
      File('${dst.path}/$name').writeAsStringSync(text);
      n++;
    }
  }

  for (final f in Directory(emittedDir).listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    if (!name.endsWith('.vert') && !name.endsWith('.frag')) continue;
    add(name, readText(f));
  }
  for (final MapEntry(key: name, value: file) in sources.entries) {
    add('$name.${stages[name] ?? 'frag'}', readText(File(file)));
  }
  // The shader index reads the slice's buffer declarations beside the tree;
  // S1's blocks are its programs' own.
  File('$out/shaders/buffers.glsl')
    ..createSync(recursive: true)
    ..writeAsStringSync('');
  // Every program is written again, so its bundles start afresh.
  final bundle = Directory('$out/shaders/bundle');
  if (bundle.existsSync()) bundle.deleteSync(recursive: true);
  bundle.createSync(recursive: true);
  final report = impellerc == null
      ? null
      : await buildEffectShaderBundle(
          out,
          impellerc: impellerc,
          effects: {'S1'},
          cacheDir: defaultShaderShardCache(),
        );
  return (n, report, mesh);
}

/// The vertex inputs by name and their semantics (the type is the
/// declaration's: the fullscreen stage's position is a vec2).
const _samplerless =
    '#extension GL_EXT_samplerless_texture_functions : require';

const _attributes = {
  'position': 'POSITION0',
  'normal': 'NORMAL0',
  'texture_coords': 'TEXCOORD0',
  'texture_coords_1': 'TEXCOORD1',
  'color': 'COLOR0',
  'tangent': 'TANGENT0',
  'joints': 'BLENDINDICES0',
  'weights': 'BLENDWEIGHT0',
};

const _instance = [
  'model_transform_0',
  'model_transform_1',
  'model_transform_2',
  'model_transform_3',
  'instance_color',
];

String _samplers(String text) {
  final names = [
    for (final m in RegExp(
      r'^uniform sampler2D (\w+);',
      multiLine: true,
    ).allMatches(text))
      m[1]!,
  ];
  for (final (i, name) in names.indexed) {
    text = text
        .replaceAll(
          RegExp('^uniform sampler2D $name;', multiLine: true),
          'uniform texture2D $name;\nuniform sampler s$i;\n'
          '#define ${name}_S s$i',
        )
        .replaceAllMapped(
          RegExp(
            r'\b(texture|textureLod|textureGrad)\('
            '$name,',
          ),
          (m) => '${m[1]}(sampler2D($name, ${name}_S),',
        );
  }
  return text;
}

String _keepAlive(String text) => text
    .replaceAll(
      RegExp(r'uniform (Vertex|Fragment)KeepAlive \{[^}]*\}\s*\w+;\n?'),
      '',
    )
    // Never true, but not foldable: the compiler keeps every resource the
    // source declares, which the shader index reflects.
    .replaceAll(
      RegExp(r'\bvertex_keep_alive\.keep_alive\.x\b'),
      '(gl_VertexIndex < 0 ? 1.0 : 0.0)',
    )
    .replaceAll(
      RegExp(r'\bfragment_keep_alive\.keep_alive\.x\b'),
      '(gl_FragCoord.x < -1.0 ? 1.0 : 0.0)',
    );

String _vertexInputs(String text) {
  var loc = 0;
  final copies = <String>[];
  String indexed(String ty, String name, String semantic) {
    final at = loc++;
    copies.add('  $name = vsi${at}_$semantic;');
    return 'layout(location = $at) in $ty vsi${at}_$semantic;\n$ty $name;';
  }

  for (final MapEntry(key: name, value: sem) in _attributes.entries) {
    text = text.replaceAllMapped(
      RegExp('^in (\\w+) $name;', multiLine: true),
      (m) => indexed(m[1]!, name, sem),
    );
  }
  // flutter_scene's instance attributes come from a block of S1's own.
  if (RegExp(r'^in vec4 model_transform_0;', multiLine: true).hasMatch(text)) {
    for (final n in _instance) {
      text = text.replaceAll(RegExp('^in vec4 $n;\n', multiLine: true), '');
    }
    text =
        'uniform S1Object {\n'
        '${_instance.map((n) => '  vec4 $n;\n').join()}'
        '}\ns1_object;\n'
        '${_instance.map((n) => '#define $n s1_object.$n\n').join()}'
        '$text';
  }
  // Any other input (the instanced stages' own per-instance attributes):
  // the indexed form too, so no location is left to the compiler to clash.
  var k = 0;
  text = text.replaceAllMapped(
    RegExp(r'^in (\w+) ((?!vsi\d)\w+);', multiLine: true),
    (m) => indexed(m[1]!, m[2]!, 'INSTANCE${k++}'),
  );
  if (copies.isNotEmpty) {
    text = text.replaceFirst(
      RegExp(r'^void main\(\) \{', multiLine: true),
      'void main() {\n${copies.join('\n')}',
    );
  }
  return text;
}

/// A conditional's value, or null when it names the backend (kept as is).
bool? _evaluate(String expr, Set<String> defined) {
  if (expr.contains('IMPELLER_')) return null;
  // `defined(X)`, `!`, `&&` and `||`: all flutter_scene's conditionals use.
  bool term(String t) {
    t = t.trim();
    if (t.startsWith('!')) return !term(t.substring(1));
    final m = RegExp(r'^defined\s*\(\s*(\w+)\s*\)$').firstMatch(t);
    if (m != null) return defined.contains(m[1]);
    throw FormatException('conditional not understood: $expr');
  }

  return expr.split('||').any((a) => a.split('&&').every(term));
}

void _preprocess(
  String text,
  Set<String> defined,
  List<String> out,
  List<String> includeDirs,
) {
  // (active, an earlier branch taken, kept for the backend)
  final stack = <(bool, bool, bool)>[];
  bool activeIn(Iterable<(bool, bool, bool)> s) => s.every((e) => e.$1);
  for (final line in text.replaceAll('\\\n', ' ').split('\n')) {
    final d = line.trim();
    final active = activeIn(stack);
    final m = RegExp(
      r'^#\s*(ifdef|ifndef|if|elif|else|endif)\b\s*(.*)$',
    ).firstMatch(d);
    if (m != null) {
      final expr = m[2]!.split('//').first.trim();
      switch (m[1]) {
        case 'ifdef' || 'ifndef' || 'if':
          final v = switch (m[1]) {
            'ifdef' => _evaluate('defined($expr)', defined),
            'ifndef' => _evaluate('!defined($expr)', defined),
            _ => _evaluate(expr, defined),
          };
          stack.add((v ?? true, v ?? false, v == null));
          if (v == null && active) out.add(line);
        case 'elif':
          final (_, taken, kept) = stack.removeLast();
          if (kept) {
            stack.add((true, true, true));
            if (activeIn(stack)) out.add(line);
          } else {
            final v = !taken && (_evaluate(expr, defined) ?? false);
            stack.add((v, taken || v, false));
          }
        case 'else':
          final (_, taken, kept) = stack.removeLast();
          stack.add((kept || !taken, true, kept));
          if (kept && activeIn(stack.take(stack.length - 1))) out.add(line);
        default:
          final (_, _, kept) = stack.removeLast();
          if (kept && activeIn(stack)) out.add(line);
      }
      continue;
    }
    if (!active) continue;
    final inc = RegExp(r'^#\s*include\s*[<"]([\w./]+)[>"]').firstMatch(d);
    if (inc != null) {
      final name = inc[1]!;
      // Each include once (all of flutter_scene's are guarded).
      if (defined.add('include:$name')) {
        final file = includeDirs
            .map((dir) => File('$dir/$name'))
            .firstWhere(
              (f) => f.existsSync(),
              orElse: () => throw StateError('no include $name'),
            );
        out.add('// ---- $name ----');
        _preprocess(readText(file), defined, out, includeDirs);
        out.add('// ---- end $name ----');
      }
      continue;
    }
    if (RegExp(r'^#\s*define\s+(\w+)').firstMatch(d) case final dm?) {
      defined.add(dm[1]!);
    }
    if (RegExp(r'^#\s*undef\s+(\w+)').firstMatch(d) case final um?) {
      defined.remove(um[1]!);
    }
    out.add(line);
  }
}
