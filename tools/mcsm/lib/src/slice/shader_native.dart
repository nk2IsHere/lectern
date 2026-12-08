import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

import 'shader_material_values.dart';

/// Hand-written effects spliced into translated pixel shaders so they run
/// behind the same bindings (the S2 native graphics spec, N2 and N3): Mesh
/// with each material's generated surface, and the files `effects.txt` names.
///
/// The translated shader's varyings, textures and material buffers stay and
/// its frame buffers become `buffers.glsl`'s, bound by the same names, so a
/// slice can mix native and translated shaders; what has no file, or a material
/// the generator refuses, keeps its translation.
/// Around a native shader's body, for the slice to keep it once.
const bodyBegin = '// BODY BEGIN', bodyEnd = '// BODY END';

class NativeMesh {
  NativeMesh._(
    this._effect,
    this._references,
    this._enlightened,
    this._common,
    this._files,
    this._handled,
    this._meshVertex,
    this._buffers,
    this._values,
  );

  /// Finds each material's reference shader in [packs].
  factory NativeMesh.load(
    List<FxPack> packs, {
    Iterable<Map<String, Object?>> slots = const [],
  }) {
    String read(String path) => readText(effectsFile(path));
    final references = <String, (FxPack, FxProgramKey, int)>{};
    // The reference key wherever a pack holds it, for a material whose
    // first pack has only keys the generator refuses (Xara's house:
    // fb615163e8465a9f's first pack holds no Enlighten key, and without one
    // the position is packed into TEXCOORD0's register).
    final enlightened = <String, (FxPack, FxProgramKey, int)>{};
    for (final pack in packs) {
      for (final p in pack.programs) {
        final k = p.key;
        final i = p.passes.first.pixel;
        if (k.effect != meshEffect || k.quality != 0 || i < 0) continue;
        if (_reference(k)) {
          enlightened.putIfAbsent(k.crcHex, () => (pack, k, i));
        }
      }
    }
    for (final pack in packs) {
      final found = <String, (FxPack, FxProgramKey, int)>{};
      for (final p in pack.programs) {
        final k = p.key;
        final i = p.passes.first.pixel;
        if (k.effect != meshEffect || k.quality != 0 || i < 0) continue;
        if (references.containsKey(k.crcHex)) continue;
        final b = found[k.crcHex];
        if (b == null || _better(pack, k, i, b.$2, b.$3)) {
          found[k.crcHex] = (pack, k, i);
        }
      }
      references.addAll(found);
    }
    final files = <String, String>{};
    final handled = <String, Set<String>>{};
    for (final line in read('effects.txt').split('\n')) {
      final f = line.split('#').first.trim().split(RegExp(r'\s+'));
      // A third column is defines choosing the effect's variant of the file.
      if (f.length >= 2) {
        final defines = f.length > 2
            ? f[2]
                  .split(',')
                  .map((d) => '#define ${d.replaceFirst('=', ' ')}\n')
                  .join()
            : '';
        final text = read(f[1]);
        files[f[0]] = '$defines$text';
        // `// Features: A B …`: the program features the file implements,
        // each checked on its A/B against the translated programs.
        for (final m in RegExp(
          r'^// Features:(.*)$',
          multiLine: true,
        ).allMatches(text)) {
          (handled[f[0]] ??= {}).addAll(
            m[1]!.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty),
          );
        }
      }
    }
    return NativeMesh._(
      read('mesh.glsl'),
      references,
      enlightened,
      read('common.glsl'),
      files,
      handled,
      read('mesh_vertex.glsl'),
      EffectBuffers.parse(read('buffers.glsl')),
      MaterialValues(slots),
    );
  }

  /// The Mesh effect's id.
  static const meshEffect = 0;

  final String _effect;
  final Map<String, (FxPack, FxProgramKey, int)> _references, _enlightened;
  final String _common, _meshVertex;
  final EffectBuffers _buffers;
  final MaterialValues _values;

  /// Effect name → its source.
  final Map<String, String> _files;

  /// Effect name → the features its file declares it implements.
  final Map<String, Set<String>> _handled;
  final _surfaces = <String, String?>{};

  /// Materials the generator refused.
  Iterable<String> get refused =>
      _surfaces.entries.where((e) => e.value == null).map((e) => e.key);

  /// The material's reference key: ALLOW_HBAO with Enlighten, the plainest
  /// lit form, else its shortest shader.
  static bool _reference(FxProgramKey k) {
    final n = s2FeatureNames(k.staticFeatures, k.dynamicFeatures);
    return n.length == 2 &&
        n.contains('ALLOW_HBAO') &&
        n.contains('ENL_TEXTURE');
  }

  static bool _better(
    FxPack pack,
    FxProgramKey key,
    int shader,
    FxProgramKey otherKey,
    int other,
  ) {
    if (_reference(otherKey)) return false;
    return _reference(key) ||
        pack.shaders[shader].size < pack.shaders[other].size;
  }

  String? _surface(String crc) => _surfaces.putIfAbsent(crc, () {
    String? from((FxPack, FxProgramKey, int)? r) {
      if (r == null) return null;
      final (pack, _, shader) = r;
      final blob = pack.shaderBlob(shader);
      return generateSurface(
        translateDxbc(blob.dxbc, blob.bindings, exact: false).source,
      );
    }

    final r = _references[crc];
    final e = _enlightened[crc];
    return from(r) ?? (e == null || e == r ? null : from(e));
  });

  /// A translated vertex shader of [effect], native where it can be: Mesh as
  /// `mesh_vertex.glsl` around the material's UVs, an effect with its own
  /// vertex file (which declares its features) from it, the rest printed
  /// whole.
  String? vertex(
    String translated,
    int effect,
    String name,
    String crc,
    List<String> features,
  ) {
    if (effect == meshEffect) {
      final uv = generateVertexUv(translated);
      if (uv != null) {
        final body = _meshVertex.replaceFirst('// SURFACE', uv);
        return _splice(translated, '$_common\n$body', crc, features);
      }
    }
    // A hand-written vertex stage: `<effect>.vertex` in effects.txt.
    final file = _files['$name.vertex'];
    if (file != null) {
      return (_handled['$name.vertex'] ?? const {}).containsAll(features)
          ? _splice(translated, '$_common\n$file', crc, features)
          : null;
    }
    final whole = generatePassShader(translated);
    return whole == null
        ? null
        : _splice(translated, '$_common\n$whole', crc, features);
  }

  /// [translated] with the file of [effect] in place of its body, or null
  /// when it has none.
  /// A file implements only the features it declares (`// Features:`),
  /// and an absent one would compile and quietly not apply, so a variant
  /// with any other feature stays translated. [checked]: for a file that
  /// declares none, whether it was checked on this variant. [pass]: the
  /// program's pass the shader draws, as `PASS`. [folder]: the effect's
  /// folder name, which effects.txt may name instead of the effect.
  String? effectFragment(
    String translated,
    String effect,
    String crc,
    List<String> features, {
    bool checked = true,
    int pass = 0,
    String? folder,
  }) {
    // Effects that share a name (the new glow's sizes) are told apart by
    // their folder, `<name>.<id>`.
    final key = _files.containsKey(folder) ? folder! : effect;
    final file = _files[key];
    if (file != null) {
      final handled = _handled[key];
      if (handled == null ? !checked : !handled.containsAll(features)) {
        return null;
      }
      // PASS: which of the program's passes, for an effect whose passes
      // draw differently with the same features.
      return _splice(
        translated,
        '#define PASS $pass\n$_common\n$file',
        crc,
        features,
      );
    }
    // A scene pass is a material's alpha test around a fixed output, so its
    // body comes from the material, as a surface does.
    if (!effect.startsWith('Scene')) return null;
    final whole = generatePassShader(translated);
    return whole == null
        ? null
        : _splice(translated, '$_common\n$whole', crc, features);
  }

  /// [translated] with the effect in place of its body, or null when the
  /// material [crc] has no surface.
  String? fragment(String translated, String crc, List<String> features) {
    final surface = _surface(crc);
    if (surface == null) return null;
    // A key can drop the position its material's other keys have, and the
    // effect needs it, for fog at the least; packed behind another varying
    // it is still there (_packedPosition).
    if (!translated.contains(' TEXCOORD6(')) return null;
    return _splice(
      translated,
      _effect.replaceFirst('// SURFACE', surface),
      crc,
      features,
    );
  }

  String? _splice(
    String translated,
    String body,
    String crc,
    List<String> features,
  ) {
    final start = translated.indexOf('void shaderMain() {');
    final end = translated.indexOf('void main() {');
    if (start < 0 || end < start) return null;
    var head = translated
        .substring(0, start)
        .replaceAllMapped(
          _bufferDeclaration,
          (m) => _buffers.declarations[m[1]] ?? m[0]!,
        );
    // A compute effect may choose its own thread group (`// local_size: x
    // y z`) for the same work per group in another shape; the dispatch's
    // group counts are the exe's either way.
    if (_localSizeComment.firstMatch(body) case final m?) {
      head = head.replaceFirst(
        _localSizeLayout,
        'layout(local_size_x = ${m[1]}, local_size_y = ${m[2]}, '
        'local_size_z = ${m[3]}) in;',
      );
    }
    final (grown, valued) = _values.apply(crc, head, body);
    // The body is the effect's code, the same for every program of a material
    // and effect: a slice keeps it once (writeEffectShaders).
    return _namedInputs(
      _packedPosition(
        '$grown'
        '${_defines(translated, features).join('\n')}\n'
        '$bodyBegin\n${_buffers.named(valued)}\n$bodyEnd\n'
        '${translated.substring(end)}',
      ),
    );
  }

  /// [glsl] with a three-wide varying packed behind another's x in one
  /// register (Xara's house's material: `TEXCOORD0(r0) TEXCOORD6(r0)`, its
  /// one-wide TEXCOORD0 with the position, and with Enlighten
  /// `TEXCOORD0(r0) COLOR0(r0)`, with the vertex light) read and written
  /// apart: the pixel stage's IN_ name is the register's yzw, and the
  /// vertex stage writes the position into a register of its own that
  /// main() packs behind the other's x.
  static String _packedPosition(String glsl) {
    final pixel = _packedPixelInput.firstMatch(glsl);
    final vertex = _packedVertexOutput.firstMatch(glsl);
    if (pixel == null && vertex == null) return glsl;
    final at = glsl.indexOf(bodyBegin);
    if (at < 0) return glsl;
    if (pixel != null) {
      return glsl.replaceRange(
        at,
        at,
        '#define IN_${pixel[2]} vec4(${pixel[1]}.yzw, 0.0)\n',
      );
    }
    final n = vertex![1]!;
    return glsl
        .replaceRange(
          at,
          at,
          'uvec4 mcsmPackedPosition = uvec4(0u);\n'
          '#define V_TEXCOORD6 mcsmPackedPosition\n',
        )
        .replaceFirst(
          'vso$n = uintBitsToFloat(o$n);',
          'vso$n = vec4(uintBitsToFloat(o$n).x, '
              'uintBitsToFloat(mcsmPackedPosition).xyz);',
        );
  }

  /// [glsl] with each vertex input named by its register and semantic
  /// (`vsi3` → `vsi3_TEXCOORD0`), as its declaration's comment gives them, so
  /// the name says what feeds it.
  static String _namedInputs(String glsl) {
    final names = {
      for (final m in _vertexInputSemantic.allMatches(glsl)) m[1]!: m[2]!,
    };
    if (names.isEmpty) return glsl;
    return glsl.replaceAllMapped(_vertexInput, (m) {
      final semantic = names[m[1]];
      return semantic == null ? m[0]! : 'vsi${m[1]}_$semantic';
    });
  }

  /// What the effect needs to know of this shader's interface.
  static List<String> _defines(String t, List<String> features) {
    final d = <String>{for (final f in features) '#define $f'};
    for (final m in _bufferBinding.allMatches(t)) {
      d.add('#define ${m[1]}_B ${m[2]}');
    }
    for (final m in _samplerBinding.allMatches(t)) {
      d.add('#define ${m[1]}_S ${m[2]}');
    }
    for (final m in _inputSemantic.allMatches(t)) {
      d.add('#define IN_${m[2]} ${m[1]}');
    }
    for (final m in _outputSemantic.allMatches(t)) {
      d.add('#define V_${m[2]} o${m[1]}');
    }
    final position = _positionOutput.firstMatch(t);
    if (position != null) d.add('#define V_POSITION ${position[1]}');
    final clip = _clipOutput.firstMatch(t);
    if (clip != null) d.add('#define V_CLIP ${clip[1]}');
    final instance = _instanceInput.firstMatch(t);
    if (instance != null) d.add('#define IN_INSTANCE ${instance[1]}');
    // A sheen's lobe power is a material parameter, read where a form has it.
    final lobe = _lobePower.firstMatch(t);
    if (lobe != null) d.add('#define LOBE_POWER uintBitsToFloat(${lobe[1]})');
    if (!t.contains('vec3(4.0, 4.0, 4.0)')) d.add('#define NO_CLAMP');
    if (t.contains('Sampler_HBAO')) d.add('#define HAS_HBAO');
    if (t.contains('gl_FrontFacing')) d.add('#define TWO_SIDED');
    if (t.contains('uvec4 o1 ')) d.add('#define HAS_O1');
    return d.toList();
  }
}

/// mcsm_convert's effects file [path]: through the package's URI where it
/// resolves (`dart run`), else under [mcsmRoot], the release or the
/// repository that the tool runs from (a compiled `mcsm` has no package
/// configuration).
File effectsFile(String path) {
  final uri = Isolate.resolvePackageUriSync(
    Uri.parse('package:mcsm_convert/effects/$path'),
  );
  if (uri != null) return File.fromUri(uri);
  final root = mcsmRoot();
  if (root != null) {
    final f = File('$root/packages/mcsm_convert/lib/effects/$path');
    if (f.existsSync()) return f;
  }
  throw StateError(
    'no mcsm_convert effects file $path: run under dart run, from the mcsm '
    'repository or from a release',
  );
}

// The patterns of the translated shaders that the splice reads.
final _bufferDeclaration = RegExp(r'uniform (\w+) \{[^}]*\} cb\d+;');
final _localSizeComment = RegExp(
  r'^// local_size: (\d+) (\d+) (\d+)$',
  multiLine: true,
);
final _localSizeLayout = RegExp(
  r'layout\(local_size_x = \d+, local_size_y = \d+, '
  r'local_size_z = \d+\) in;',
);
final _packedPixelInput = RegExp(
  r'in vec4 (psi\d+); // \w+\(r\d+\) (TEXCOORD6|COLOR0)\(r\d+\)',
);
final _packedVertexOutput = RegExp(
  r'out vec4 vso(\d+); // \w+\(r\d+\) TEXCOORD6\(r\d+\)',
);
final _vertexInputSemantic = RegExp(r'in \w+ vsi(\d+); // ([A-Z]+\d+)\(');
final _vertexInput = RegExp(r'\bvsi(\d+)\b');
final _bufferBinding = RegExp(r'uniform (\w+) \{[^}]*\} (cb\d+);');
final _samplerBinding = RegExp(r'sampler(?:2D\w*|Cube)\((\w+), (s\d+)\)');
final _inputSemantic = RegExp(r'in \w+ ([pv]si\d+); // (\w+)\(');
final _outputSemantic = RegExp(r'out vec\d vso(\d+); // (\w+)\(');
final _positionOutput = RegExp(r'gl_Position = [^\n]*?\b(o\d+)\b');
final _clipOutput = RegExp(r'gl_ClipDistance\[0\] = [^\n]*?\b(o\d+)\.');
final _instanceInput = RegExp(r'(v\d+) = uvec4\(uint\(gl_InstanceIndex');
final _lobePower = RegExp(
  r'fma\(uintBitsToFloat\((cb\d+\.data\[\d+\]\.\w)\), uintBitsToFloat\(r\d+\.\w\), \(-uintBitsToFloat\(\1\)\)\)',
);
