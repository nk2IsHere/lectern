import 'dart:io';

import 'package:mcsm_look/src/render/builder/effect_programs.dart';
import 'package:mcsm_look/src/render/builder/particle_draws.dart';
import 'package:mcsm_look/src/render/tables/effect_table.g.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

void main() {
  String read(String stage) =>
      File('$effectsDir/particle/particle.$stage').readAsStringSync();

  Set<String> blocks(String source) => {
    for (final m in RegExp(
      r'#include "bodies/buffer_(\w+)\.glsl"',
    ).allMatches(source))
      File(
        '$effectsDir/bodies/buffer_${m[1]}.glsl',
      ).readAsStringSync().split('uniform ')[1].split(' ').first,
  };

  void textures(String source, List<String> names) {
    expect({
      for (final m in RegExp(
        r'uniform \w*texture\w* (\w+);',
      ).allMatches(source))
        m[1],
    }, names.toSet());
    for (final m in RegExp(r'#define (\w+)_S s(\d+)').allMatches(source)) {
      expect(names.indexOf(m[1]!), int.parse(m[2]!), reason: m[1]);
    }
  }

  test("the builder's tables are particle.vert's interface", () {
    final vs = read('vert');
    expect([
      for (final m in RegExp(
        r'layout\(location = (\d+)\) in \w+ vsi\1_([A-Z]+)(\d+);',
      ).allMatches(vs))
        (m[2], int.parse(m[3]!)),
    ], particleInputs);
    expect(blocks(vs), particleVertexBlocks.toSet());
    textures(vs, particleVertexTextures);
  });

  test("the builder's tables are particle.frag's interface", () {
    final ps = read('frag');
    // A look's block has the name of the scene's.
    expect(blocks(ps), particlePixelBlocks.toSet());
    textures(ps, particleAirTextures);
  });

  test("the effect's constants share their ids across the stages", () {
    final forms = EffectForms(effectTable['particle/particle']!);
    final p = forms.program(const [], const [0, 0, 1, 0, 1, 1, 0, 1, 0, 1]);
    expect(p.vertex, 'particle/particle.vert');
    expect(p.pixel, 'particle/particle.frag');
    expect(p.constants, [0, 0, 1, 0, 1, 1, 0, 1, 0, 1]);
  });
}
