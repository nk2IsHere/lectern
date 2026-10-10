import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

import 'package:mcsm_chore/testing.dart';

void main() {
  final nested = chore(
    'inner.chore',
    2,
    [
      resource(
        file: 'a.anm',
        typeCrc: TypeCrc.animation,
        values: [
          kv('float', 'Time', [sample(0, 0.0), sample(2, 1.0)]),
        ],
      ),
    ],
    [
      ('Sheep01', [0]),
    ],
  );
  final json = file(
    chore(
      'outer.chore',
      5,
      [
        resource(
          file: 'walk.anm',
          typeCrc: TypeCrc.animation,
          resLength: 1.5,
          priority: 25,
          flags: 1,
          groups: [('AG_Face', -10), ('AG_Root', 1)],
          values: [
            kv('float', 'Time', [sample(0, 0.0), sample(1.5, 1.0)]),
            kv('float', 'contribution', [sample(0, 1.0, 4)]),
          ],
        ),
        resource(
          resName: '2222222222222222',
          file: 'inner.chore',
          typeCrc: TypeCrc.chore,
          priority: 95,
          props: [
            {
              'type': 'Map<String,String>',
              'key': sym('d3f307f7bc0feea8'),
              'value': {
                r'$map': [
                  ['Sheep05', 'Sheep01'],
                ],
              },
            },
          ],
        ),
        resource(
          resName: '3333333333333333',
          agentResource: true,
          flags: 0x8,
          priority: 100000,
          values: [
            kv('String', 'Active Camera', [
              sample(0, 'outer.chore:cam_A', 1),
              sample(2, 'outer.chore:cam_B', 1),
            ]),
            kv('bool', 'Runtime: Visible', [sample(0, true, 1)]),
          ],
        ),
        resource(
          resName: '4444444444444444',
          agentResource: true,
          flags: 0x10,
          values: [
            kv('Transform', 'absoluteNode', [
              sample(0, {
                r'$type': 'Transform',
                'mRot': [0.0, 0.0, 0.0, 1.0],
                'mTrans': [1.0, 2.0, 3.0],
              }),
            ]),
          ],
        ),
        resource(
          resName: '5555555555555555',
          typeCrc: TypeCrc.chore,
          embedded: true,
          embeddedChore: nested,
        ),
        resource(
          resName: '6666666666666666',
          typeCrc: TypeCrc.languageRes,
          enabled: false,
        ),
      ],
      [
        ('Jesse', [0, 2, 3]),
        ('Sheep05', [1, 4]),
        ('Olivia', [5]),
      ],
      agentFlags: {'Olivia': 4},
      attachments: {
        'Jesse': attachment(to: 'Lukas', node: 'wrist_R', pos: [1, 2, 3]),
        'Olivia': attachment(doAttach: false),
      },
    ),
  );

  test('chore, resources and agents are typed', () {
    final c = ChoreData.fromJson(json);
    expect((c.name, c.length, c.endPause), ('outer.chore', 5.0, false));
    expect(c.resources, hasLength(6));
    expect(c.agents.map((a) => a.name), ['Jesse', 'Sheep05', 'Olivia']);
    final walk = c.resources[0];
    expect(walk.kind, ResourceKind.animation);
    expect(
      (walk.file, walk.resLength, walk.priority, walk.flags),
      ('walk.anm', 1.5, 25, 1),
    );
    expect(walk.groupInclude, {'AG_Face': -10.0, 'AG_Root': 1.0});
    expect(walk.handleCrc, '1111111111111111');
    expect(walk.controls['Time']!.floats!.evalFloat(0.75), closeTo(0.5, 1e-9));
    expect(walk.controls['contribution']!.floats!.evalFloat(3), 1.0);
  });

  test('nested chores carry their remap; embedded chores their data', () {
    final c = ChoreData.fromJson(json);
    final inner = c.resources[1];
    expect(inner.kind, ResourceKind.chore);
    expect(inner.file, 'inner.chore');
    expect(inner.remap, {'Sheep05': 'Sheep01'});
    final emb = c.resources[4];
    expect(emb.embedded, isTrue);
    expect(emb.embeddedChore!.name, 'inner.chore');
    expect(emb.embeddedChore!.resources.single.file, 'a.anm');
  });

  test('agent property and blocking tracks; disabled resources', () {
    final c = ChoreData.fromJson(json);
    final props = c.resources[2];
    expect(props.kind, ResourceKind.agentProperties);
    expect(
      props.controls['Active Camera']!.values.step(2.5),
      'outer.chore:cam_B',
    );
    expect(props.controls['Runtime: Visible']!.values.step(0), true);
    final block = c.resources[3];
    expect(block.kind, ResourceKind.blocking);
    final trs = block.controls['absoluteNode']!.values.step(0) as Trs;
    expect(trs.translation, [1.0, 2.0, 3.0]);
    expect(c.resources[5].enabled, isFalse);
    expect(c.resources[5].kind, ResourceKind.languageRes);
  });

  test('agent attachments: only when mbDoAttach', () {
    final c = ChoreData.fromJson(json);
    final a = c.agents[0].attachment!;
    expect((a.to, a.node), ('Lukas', 'wrist_R'));
    expect(a.position, [1.0, 2.0, 3.0]);
    expect(a.rotation, [0.0, 0.0, 0.0, 1.0]);
    expect(c.agents[1].attachment, isNull);
    expect(c.agents.map((a) => a.flags), [0, 0, 4]);
    expect(c.agents[2].attachment, isNull);
  });

  group('Transform controls interpolate (INFERRED until traced)', () {
    Control transformControl(List<Map<String, Object?>> samples) =>
        Control.fromKeyframed(kv('Transform', 'absoluteNode', samples));
    Map<String, Object?> trs(List<double> t, List<double> q) => {
      r'$type': 'Transform',
      'mRot': q,
      'mTrans': t,
    };

    test('linear keys lerp translation; rotation nlerps; ends hold', () {
      final c = transformControl([
        sample(0, trs([0, 0, 0], [0, 0, 0, 1])),
        sample(
          2,
          trs([2, 4, 6], [0, 0, 0.7071067811865476, 0.7071067811865476]),
        ),
      ]);
      final mid = c.transformAt(1)!;
      expect(mid.translation, [1.0, 2.0, 3.0]);
      expect(mid.rotation[2], closeTo(0.3826834, 1e-6));
      expect(mid.rotation[3], closeTo(0.9238795, 1e-6));
      expect(c.transformAt(-1)!.translation, [0.0, 0.0, 0.0]);
      expect(c.transformAt(9)!.translation, [2.0, 4.0, 6.0]);
    });

    test('a stepped key holds', () {
      final c = transformControl([
        sample(0, trs([0, 0, 0], [0, 0, 0, 1]), 1),
        sample(2, trs([2, 0, 0], [0, 0, 0, 1])),
      ]);
      expect(c.transformAt(1.9)!.translation, [0.0, 0.0, 0.0]);
    });

    test('an empty Transform control has no value', () {
      expect(transformControl([]).transformAt(1), isNull);
    });
  });
}
