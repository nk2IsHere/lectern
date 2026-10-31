import 'dart:io';

// The .fmat emitter (0.24.3, vendored).
// ignore: implementation_imports
import 'package:flutter_scene/src/fmat/fmat.dart' show compileFmat;
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart' show TtShadows;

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

/// [path]'s source as impellerc compiles it: each `#include <…>` (resolved
/// from the package root, the manifest's directory) inlined.
String source(String path) => File(path).readAsStringSync().replaceAllMapped(
  RegExp(r'^#include <([^>]+)>', multiLine: true),
  (m) => source(m[1]!),
);

Set<String> samplers(String glsl) => {
  for (final m in RegExp(r'uniform sampler2D (\w+)').allMatches(glsl)) m[1]!,
};

void main() {
  // TtMesh's shadow depth surface is replaced by tt_shadow_caster.frag
  // (materials.dart), and for the occlusion pass by tt_shadow_occlusion.frag
  // (shadows.dart). TtShadows binds their inputs itself (perf plan D): the
  // TtDepthParams members gathered from the material's MaterialParams block,
  // the material's diffuse map, and for the occlusion the atlas, the caster
  // and projector rows, sRandomLookup and the projector texture.
  const fmat = 'assets/materials/tt_mesh.fmat';
  String tt() =>
      compileFmat(File(fmat).readAsStringSync(), fileName: fmat).glsl;
  const surfaces = {
    'shaders/tt_shadow_caster.frag': {'diffuse_map'},
    'shaders/tt_shadow_occlusion.frag': {
      'diffuse_map',
      'tt_shadow_atlas',
      'tt_shadow_info',
      'random_lookup',
      'tt_gobo_map',
      'tt_shadow_tiles',
    },
    // The exe's layout (Metal), and its merged pass's variant (the same
    // body, plus the prepass's depth).
    'shaders/tt_shadow_occlusion8.frag': {
      'diffuse_map',
      'tt_shadow_atlas',
      'tt_shadow_info',
      'random_lookup',
      'tt_gobo_map',
      'tt_shadow_tiles',
    },
    'shaders/tt_shadow_occlusion8_depth.frag': {
      'diffuse_map',
      'tt_shadow_atlas',
      'tt_shadow_info',
      'random_lookup',
      'tt_gobo_map',
      'tt_shadow_tiles',
    },
  };
  for (final MapEntry(key: surface, value: own) in surfaces.entries) {
    test('$surface declares TtDepthParams as TtShadows gathers it (vec4 '
        'members of TtMesh\'s MaterialParams, in order)', () {
      final ours = blockMembers(source(surface), 'TtDepthParams');
      expect(ours, [for (final n in TtShadows.depthParams) 'vec4 $n']);
      final material = {
        for (final m in blockMembers(tt(), 'MaterialParams'))
          m.replaceFirst('highp ', ''),
      };
      expect(material, containsAll(ours));
    });

    test('$surface takes only its own inputs', () {
      final glsl = source(surface);
      expect(samplers(glsl), own);
      expect(blockMembers(glsl, 'MaterialParams'), isEmpty);
      expect(glsl.contains('FragmentKeepAlive'), isFalse);
    });
  }

  test('TtMesh no longer declares the occlusion pass\'s own samplers; the '
      'depth surfaces\' diffuse map is its own', () {
    final s = samplers(tt());
    expect(s, isNot(contains('tt_shadow_atlas')));
    expect(s, isNot(contains('tt_shadow_info')));
    expect(s, isNot(contains('random_lookup')));
    expect(s, contains('diffuse_map'));
  });

  test('the occlusion pass reads the shadow members the receivers set', () {
    expect(
      TtShadows.depthParams,
      containsAll(['shadow', 'shadow_light', 'shadow_screen']),
    );
  });

  test('the atlas layout: 3 × 3 up to 9 maps, else ⌈√n⌉ columns and the '
      'rows needed, up to 8 × 8', () {
    expect(TtShadows.layoutFor(0), (3, 3));
    expect(TtShadows.layoutFor(9), (3, 3));
    expect(TtShadows.layoutFor(10), (4, 3));
    expect(TtShadows.layoutFor(13), (4, 4));
    expect(TtShadows.layoutFor(17), (5, 4));
    expect(TtShadows.layoutFor(21), (5, 5));
    expect(TtShadows.layoutFor(26), (6, 5));
    expect(TtShadows.layoutFor(64), (8, 8));
    expect(TtShadows.layoutFor(90), (8, 8));
  });
}

