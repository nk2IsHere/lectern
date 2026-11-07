import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

/// The hand-written Mesh effect with each material's generated surface,
/// spliced into a translated pixel shader so it runs behind the same bindings
/// (docs/superpowers/specs/2026-11-07-s2-native-graphics-design.md, N2).
///
/// The translated shader's declarations stay; only its body is replaced, so a
/// slice can mix native and translated shaders, and a material the generator
/// refuses keeps its translation.
class NativeMesh {
  NativeMesh._(this._effect, this._references);

  /// Finds each material's reference shader in [packs].
  factory NativeMesh.load(List<FxPack> packs) {
    final uri = Isolate.resolvePackageUriSync(
      Uri.parse('package:mcsm_convert/effects/mesh.glsl'),
    );
    final references = <String, (FxPack, FxProgramKey, int)>{};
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
    return NativeMesh._(File.fromUri(uri!).readAsStringSync(), references);
  }

  /// The Mesh effect's id.
  static const meshEffect = 0;

  final String _effect;
  final Map<String, (FxPack, FxProgramKey, int)> _references;
  final _surfaces = <String, String?>{};

  /// Materials the generator refused.
  Iterable<String> get refused =>
      _surfaces.entries.where((e) => e.value == null).map((e) => e.key);

  /// The material's reference key: ALLOW_HBAO with Enlighten, the plainest
  /// lit form, else its shortest shader.
  static bool _better(
    FxPack pack,
    FxProgramKey key,
    int shader,
    FxProgramKey otherKey,
    int other,
  ) {
    bool reference(FxProgramKey k) {
      final n = s2FeatureNames(k.staticFeatures, k.dynamicFeatures);
      return n.length == 2 &&
          n.contains('ALLOW_HBAO') &&
          n.contains('ENL_TEXTURE');
    }

    if (reference(otherKey)) return false;
    return reference(key) ||
        pack.shaders[shader].size < pack.shaders[other].size;
  }

  String? _surface(String crc) => _surfaces.putIfAbsent(crc, () {
    final r = _references[crc];
    if (r == null) return null;
    final (pack, _, shader) = r;
    final blob = pack.shaderBlob(shader);
    return generateSurface(
      translateDxbc(blob.dxbc, blob.bindings, exact: false).source,
    );
  });

  /// [translated] with the effect in place of its body, or null when the
  /// material [crc] has no surface.
  String? fragment(String translated, String crc, List<String> features) {
    final surface = _surface(crc);
    if (surface == null) return null;
    final start = translated.indexOf('void shaderMain() {');
    final end = translated.indexOf('void main() {');
    if (start < 0 || end < start) return null;
    // A key can drop the position its material's other keys have, and the
    // effect needs it, for fog at the least.
    if (!translated.contains('// TEXCOORD6(')) return null;
    final body = _effect.replaceFirst('// SURFACE', surface);
    return '${translated.substring(0, start)}'
        '${_defines(translated, features).join('\n')}\n'
        '$body\n${translated.substring(end)}';
  }

  /// What the effect needs to know of this shader's interface.
  static List<String> _defines(String t, List<String> features) {
    final d = <String>{for (final f in features) '#define $f'};
    for (final m in RegExp(r'uniform (\w+) \{[^}]*\} (cb\d+);').allMatches(t)) {
      d.add('#define ${m[1]}_B ${m[2]}');
    }
    for (final m in RegExp(
      r'sampler(?:2D\w*|Cube)\((Sampler_\w+), (s\d+)\)',
    ).allMatches(t)) {
      d.add('#define ${m[1]}_S ${m[2]}');
    }
    for (final m in RegExp(r'in vec4 (psi\d+); // (\w+)\(').allMatches(t)) {
      d.add('#define IN_${m[2]} ${m[1]}');
    }
    if (!t.contains('vec3(4.0, 4.0, 4.0)')) d.add('#define NO_CLAMP');
    if (t.contains('Sampler_HBAO')) d.add('#define HAS_HBAO');
    if (t.contains('gl_FrontFacing')) d.add('#define TWO_SIDED');
    if (t.contains('uvec4 o1 ')) d.add('#define HAS_O1');
    return d.toList();
  }
}
