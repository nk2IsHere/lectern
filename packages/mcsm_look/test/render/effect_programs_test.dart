import 'dart:io';

import 'package:mcsm_look/src/render/builder/effect_programs.dart';
import 'package:mcsm_look/src/render/tables/effect_table.g.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

void main() {
  test('the table holds the effects folder as it is', () {
    // Without the layout and the trailing commas of dart format.
    String bare(String s) =>
        s.replaceAll(RegExp(r'\s+'), '').replaceAll(RegExp(r',(?=[\])}])'), '');
    expect(
      bare(effectTableSource(effectsDir)),
      bare(File(tableFile).readAsStringSync()),
      reason: 'run dart run tool/effect_table.dart',
    );
  });

  test("the effects' blocks are the slice's", () {
    final block = RegExp(r'uniform (\w+) \{[^}]*\} \w+;');
    final slice = {
      for (final m in block.allMatches(
        File('../mcsm_convert/lib/effects/buffers.glsl').readAsStringSync(),
      ))
        m[1]: m[0],
    };
    final files = Directory('$effectsDir/bodies')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.split('/').last.startsWith('buffer_'));
    expect(files, isNotEmpty);
    for (final f in files) {
      final m = block.firstMatch(f.readAsStringSync())!;
      expect(m[0], slice[m[1]], reason: f.path);
    }
  });

  test('a program takes its forms by static values and its constants', () {
    const info = EffectInfo(
      'post/screen.vert',
      'post/grade.frag',
      statics: [
        (name: 'SKINNED', values: [0, 1], vertex: true, pixel: false),
        (name: 'PASS', values: [0, 1, 2], vertex: true, pixel: true),
      ],
      constants: [(name: 'RANGE', id: 0), (name: 'MODE', id: 2)],
      flags: ['ALPHA_TEST', 'TINT'],
    );
    final forms = EffectForms(info);
    final plain = forms.program();
    expect(plain.vertex, 'post/screen.vert');
    expect(plain.pixel, 'post/grade.frag');
    expect(plain.constants, [0, 0, 0]);
    final p = forms.program(const [1, 2], const [1, 3]);
    expect(p.vertex, 'post/screen.SKINNED_1.PASS_2.vert');
    expect(p.pixel, 'post/grade.PASS_2.frag');
    expect(p.constants, [1, 0, 3]);
    expect(identical(forms.program(const [1, 2], const [1, 3]), p), isTrue);
    expect(forms.flag('TINT'), 2);
    expect(() => forms.flag('NONE'), throwsArgumentError);
  });

  test('final_resolve is the effect of the back buffer with its range', () {
    final forms = EffectForms(effectTable['post/final_resolve']!);
    expect(forms.program().pixel, 'post/final_resolve.frag');
    expect(forms.program(const [], const [1]).constants, [1]);
    expect(
      EffectForms(const EffectInfo('a.vert', 'a.frag')).program().constants,
      isNull,
    );
  });

  test('every value of every feature makes its own form', () {
    // mesh_clustered has seventeen features, more than a key of one hex
    // digit each holds in 64 bits.
    final forms = EffectForms(effectTable['mesh/mesh_clustered']!);
    final n = effectTable['mesh/mesh_clustered']!.statics.length;
    final plain = [for (var i = 0; i < n; i++) i == 6 ? 1 : 0];
    final skinned = [1, ...plain.skip(1)];
    final a = forms.program(plain, const [1, 0, 0, 0, 0, 1]);
    final b = forms.program(skinned, const [1, 0, 0, 0, 0, 1]);
    expect(a.vertex, isNot(contains('SKINNED_1')));
    expect(b.vertex, contains('SKINNED_1'));
    expect(() => forms.program([2, ...plain.skip(1)]), throwsArgumentError);
  });

  test('an effect whose features need more than 63 key bits is refused', () {
    final wide = EffectInfo(
      'a.vert',
      'a.frag',
      constants: [for (var i = 0; i < 16; i++) (name: 'C$i', id: i)],
    );
    expect(() => EffectForms(wide), throwsStateError);
  });
}
