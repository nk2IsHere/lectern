import 'dart:io';

/// The hand-written Mesh effect and its surfaces, spliced into a translated
/// pixel shader so it runs behind the same bindings
/// (docs/superpowers/specs/2026-11-07-s2-native-graphics-design.md, N2).
///
/// The translated shader's declarations stay; only its body is replaced, so a
/// slice can mix native and translated shaders, and a material without a
/// surface file keeps its translation.
class NativeMesh {
  NativeMesh._(this._effect, this._surfaces);

  /// Reads `<dir>/mesh.glsl` and `<dir>/surfaces/<crc>.glsl`.
  factory NativeMesh.load(String dir) =>
      NativeMesh._(File('$dir/mesh.glsl').readAsStringSync(), {
        for (final f in Directory('$dir/surfaces').listSync().whereType<File>())
          if (f.path.endsWith('.glsl'))
            f.uri.pathSegments.last.split('.').first: f.readAsStringSync(),
      });

  final String _effect;
  final Map<String, String> _surfaces;

  /// How many shaders took the effect, by material.
  final used = <String, int>{};

  /// [translated] with the effect in place of its body, or null when the
  /// material [crc] has no surface.
  String? fragment(String translated, String crc, List<String> features) {
    final surface = _surfaces[crc];
    if (surface == null) return null;
    final start = translated.indexOf('void shaderMain() {');
    final end = translated.indexOf('void main() {');
    if (start < 0 || end < start) return null;
    used[crc] = (used[crc] ?? 0) + 1;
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
      r'sampler2D\w*\((Sampler_\w+), (s\d+)\)',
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
