import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

/// T3Texture chore resources (kinds 0x10–0x1f, 0x6a71a0): PAMA's faces (on
/// the fixture's skeleton-less Reuben).
void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  const tex = 'obj_screenBadlandsTown_default.d3dtx';

  /// A face chore as Ep107 ships them: one T3Texture resource with all
  /// fifteen kinds named by the texture, only the texture kind keyed.
  Map<String, Object?> face(String to, {double at = 0.06}) => resource(
    resName: '18524da50bdae906',
    file: tex,
    typeCrc: '3e249e7e6f38cce2',
    priority: 1,
    values: [
      kv('bool', tex, const [], flags: 0x17100000),
      for (final k in [0x11, 0x12, 0x13, 0x14, 0x1e, 0x1f, 0x18, 0x19])
        kv('float', tex, const [], flags: k << 24 | 0x100000),
      kv('String', tex, [sample(at, to, 1)], flags: 0x16100000),
    ],
  );

  ChoreEngine engine() => ChoreEngine(SliceIndex(fx.path));

  List<TextureValue> step(ChoreEngine e, double dt) {
    e.advance(dt);
    e.evaluate();
    return e.textureValues['Reuben'] ?? const [];
  }

  test('a texture value reaches the agent by kind, named by the texture', () {
    fx.chore(
      'sad.chore',
      chore(
        'sad.chore',
        1,
        [face('obj_screenBadlandsTown_sad.d3dtx')],
        [
          ('Reuben', [0]),
        ],
      ),
    );
    final e = engine()..play('sad.chore', priority: -600);
    final v = step(e, 1 / 30);
    expect(v, hasLength(1));
    expect(v.single.kind, textureKindTexture);
    expect(v.single.texture, tex);
    expect(v.single.value, 'obj_screenBadlandsTown_sad.d3dtx');
    expect(v.single.coverage, closeTo(1, 1e-9));
  });

  test('the higher priority face wins; nothing once both end', () {
    fx
      ..chore(
        'sad.chore',
        chore(
          'sad.chore',
          1,
          [face('obj_screenBadlandsTown_sad.d3dtx')],
          [
            ('Reuben', [0]),
          ],
        ),
      )
      ..chore(
        'irritated.chore',
        chore(
          'irritated.chore',
          1,
          [face('obj_screenBadlandsTown_irritated.d3dtx')],
          [
            ('Reuben', [0]),
          ],
        ),
      );
    final e = engine()
      ..play('sad.chore', priority: -600)
      ..play('irritated.chore', priority: -599);
    expect(
      step(e, 1 / 30).single.value,
      'obj_screenBadlandsTown_irritated.d3dtx',
    );
    for (var i = 0; i < 40; i++) {
      e.advance(1 / 30);
    }
    expect(step(e, 1 / 30), isEmpty);
  });
}
