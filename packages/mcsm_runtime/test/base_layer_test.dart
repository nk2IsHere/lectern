import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

/// research/2026-10-14/REPORT-base-layer-remap.md (R7): the WalkAnimator
/// plays its chores with the owner's `Idle Agent Remap`, then `default` →
/// owner (0x6dcde0); names match case-sensitively (0x7dd6ac).
void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  Map<String, Object?> face(String agent) => chore(
    'face.chore',
    1,
    [
      resource(
        resName: '3333333333333333',
        agentResource: true,
        flags: 0x8,
        values: [
          kv('bool', 'Runtime: Visible', [sample(0, true, 1)]),
        ],
      ),
    ],
    [
      (agent, [0]),
    ],
  );

  Map<String, Object?> npc(String name, List<List<String>> remap) => {
    'name': name,
    'kind': 'character',
    'skeleton': null,
    'keys': {
      'Walk Animation - Idle Face': {
        'mhChore': {'file': 'face.chore'},
      },
      'Idle Agent Remap': {r'$map': remap},
    },
  };

  List<String> driven(Runtime rt) => [
    for (final a in rt.engine.playing.last.agents) a.sceneAgent,
  ];

  test('a chore agent named in Idle Agent Remap drives the owner', () {
    fx.chore('face.chore', face('GenericFemale'));
    fx.json('manifest.json', {
      'agents': [
        npc('GenericFemaleFair01', [
          ['GenericFemale', 'GenericFemaleFair01'],
        ]),
      ],
    });
    final rt = Runtime(SliceIndex(fx.path));
    rt.startBaseLayersFor(rt.slice.agent('GenericFemaleFair01')!);
    expect(driven(rt), ['GenericFemaleFair01']);
    expect(
      rt.log.lines.where((l) => '${l['what']}'.contains('drives no agent')),
      isEmpty,
    );
  });

  test('the remap: pairs, then default → owner last; keys case-sensitive', () {
    expect(
      Runtime.walkAnimatorRemap('Jesse', {
        r'$map': [
          ['default', 'Reuben'],
          ['genericfemale', 'X'],
        ],
      }),
      {'default': 'Jesse', 'genericfemale': 'X'},
    );
    expect(Runtime.walkAnimatorRemap('Jesse', null), {'default': 'Jesse'});
  });

  test('no wrong-agent drive: Usher2 drives Usher2, not Usher', () {
    fx.chore('face.chore', face('Usher'));
    fx.json('manifest.json', {
      'agents': [
        npc('Usher', []),
        npc('Usher2', [
          ['Usher', 'Usher2'],
        ]),
      ],
    });
    final rt = Runtime(SliceIndex(fx.path));
    rt.startBaseLayersFor(rt.slice.agent('Usher2')!);
    expect(driven(rt), ['Usher2']);
  });
}
