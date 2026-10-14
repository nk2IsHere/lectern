import 'dart:io';

// The .fmat emitter (0.24.3 is pinned).
// ignore: implementation_imports
import 'package:flutter_scene/src/fmat/fmat.dart' show compileFmat;
import 'package:flutter_test/flutter_test.dart';

/// The members of `uniform <block> { … }` in [glsl], as "type name".
List<String> blockMembers(String glsl, String block) {
  final m = RegExp('uniform $block \\{([^}]*)\\}').firstMatch(glsl);
  if (m == null) return const [];
  return [
    for (final line in m[1]!.split(';'))
      if (RegExp(
            r'(\w+)\s+(\w+)\s*$',
          ).firstMatch(line.replaceAll(RegExp(r'//[^\n]*'), '').trim())
          case final d?)
        '${d[1]} ${d[2]}',
  ];
}

Set<String> samplers(String glsl) => {
  for (final m in RegExp(r'uniform sampler2D (\w+)').allMatches(glsl)) m[1]!,
};

void main() {
  // TtMesh's shadow depth surface is replaced by tt_shadow_caster.frag
  // (materials.dart), and for the occlusion pass by tt_shadow_occlusion.frag
  // (shadows.dart); the material binds either like its own: the whole
  // MaterialParams block and every sampler by name.
  const fmat = 'assets/materials/tt_mesh.fmat';
  for (final surface in [
    'shaders/tt_shadow_caster.frag',
    'shaders/tt_shadow_occlusion.frag',
  ]) {
    test('$surface reads a prefix of TtMesh\'s MaterialParams block (same '
        'members, same order, all vec4)', () {
      final glsl = compileFmat(
        File(fmat).readAsStringSync(),
        fileName: fmat,
      ).glsl;
      final material = [
        for (final m in blockMembers(glsl, 'MaterialParams'))
          m.replaceFirst('highp ', ''),
      ];
      final ours = blockMembers(
        File(surface).readAsStringSync(),
        'MaterialParams',
      );
      expect(ours, isNotEmpty);
      expect(ours.every((m) => m.startsWith('vec4 ')), isTrue);
      expect(material.take(ours.length).toList(), ours);
    });

    test('$surface declares every TtMesh sampler', () {
      final glsl = compileFmat(
        File(fmat).readAsStringSync(),
        fileName: fmat,
      ).glsl;
      expect(samplers(File(surface).readAsStringSync()), samplers(glsl));
    });
  }

  test('the occlusion pass reads the shadow members the receivers set', () {
    final ours = blockMembers(
      File('shaders/tt_shadow_occlusion.frag').readAsStringSync(),
      'MaterialParams',
    );
    expect(
      ours,
      containsAll(['vec4 shadow', 'vec4 shadow_light', 'vec4 shadow_screen']),
    );
  });
}
