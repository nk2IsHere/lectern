import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

/// The WalkAnimator plays its chores with the owner's `Idle Agent Remap`,
/// then `default` → owner; names match case-sensitively (see
/// formats/telltale/chore.md, "Animations owned by props").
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

  test('Original Game Fixes: a chore whose agent no scene has drives the '
      'owner', () {
    fx.chore('eyes.chore', face('BeaconPerson'));
    fx.json('manifest.json', {
      'agents': [
        npc('BeaconPerson9', [
          ['BeaconPerson', 'BeaconPerson'],
        ]),
      ],
    });
    // What the eyes look at has a place of its own, which moves nobody.
    fx.chore('target.chore', face('obj_lookAtBeaconPerson'));
    for (final (fixes, file) in [
      (false, 'eyes.chore'),
      (true, 'eyes.chore'),
      (true, 'target.chore'),
    ]) {
      final rt = Runtime(SliceIndex(fx.path, fixes: fixes));
      final value = {
        'mhChore': {'file': file},
      };
      rt.startBaseLayer(
        'BeaconPerson9',
        'Walk Animation - Eyes',
        value,
        remap: Runtime.walkAnimatorRemap('BeaconPerson9', {
          'BeaconPerson': 'BeaconPerson',
        }),
      );
      expect(rt.engine.playing, hasLength(1));
      final drives = fixes && file == 'eyes.chore';
      expect(driven(rt), drives ? ['BeaconPerson9'] : isEmpty);
    }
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

  // The WalkAnimator's key callbacks with an animation (mhAnim) value: the
  // same looping controller the chore would get (flags 0x40, length = the
  // clip's), at the priority set before the branch — Idle −1000, Idle Face
  // −1001, Eyes −1000 unless Ver2 (−548) — added to the owner's
  // AnimationManager with flags −1: no remap, the owner itself.
  group('animation-valued base layers', () {
    Map<String, Object?> anim(String file) => {
      r'$type': 'AnimOrChore',
      'mhAnim': {r'$handle': '1111111111111111', 'file': file},
      'mhChore': {r'$handle': '0000000000000000'},
    };
    void pig(Map<String, Object?> keys) => fx.json('manifest.json', {
      'agents': [
        {
          'name': 'Pig01',
          'kind': 'character',
          'skeleton': 'skM1_jesse.skl',
          'keys': keys,
        },
      ],
    });

    test('the clip loops on the owner at the key\'s priority, no warning', () {
      fx.clip('stand', x: 2, length: 2);
      fx.clip('face', joints: [1], length: 3);
      pig({
        'Walk Animation - Idle': anim('stand.anm'),
        'Walk Animation - Idle Face': anim('face.anm'),
        'Walk Animation - Eyes': anim('face.anm'),
        'Idle Agent Remap': {
          r'$map': [
            ['Pig01', 'Other'],
          ],
        },
      });
      final rt = Runtime(SliceIndex(fx.path));
      final keys = <String>[];
      final hs = rt.startBaseLayersFor(
        rt.slice.agent('Pig01')!,
        started: (k, _) => keys.add(k),
      );
      expect(keys, Runtime.baseLayerKeys);
      expect(
        [for (final h in hs) h.file],
        ['stand.anm', 'face.anm', 'face.anm'],
      );
      expect([for (final h in hs) h.priority], [-1000, -1001, -1000]);
      expect([for (final h in hs) h.length], [2, 3, 3]);
      expect(hs.every((h) => h.loop && h.controller.looping), isTrue);
      expect(rt.engine.playing, isEmpty);
      expect(
        [for (final l in rt.engine.clipLayers) (l.agent, l.anm, l.mover)],
        [
          ('Pig01', 'stand.anm', true),
          ('Pig01', 'face.anm', true),
          ('Pig01', 'face.anm', true),
        ],
      );
      expect(rt.log.lines.where((l) => l['type'] == 'warning'), isEmpty);
    });

    test('it advances and wraps with the frame, poses the owner, and leaves '
        'on kill', () async {
      fx.clip('stand', x: 2, length: 2);
      pig({'Walk Animation - Idle': anim('stand.anm')});
      final rt = Runtime(SliceIndex(fx.path));
      final h = rt.startBaseLayer(
        'Pig01',
        'Walk Animation - Idle',
        rt.slice.agentValue('Pig01', 'Walk Animation - Idle'),
      )!;
      await rt.tick(1 / 30); // the play frame
      expect(h.time, 0);
      for (var i = 0; i < 75; i++) {
        await rt.tick(1 / 30);
      }
      expect(h.time, closeTo(0.5, 1e-6));
      expect(rt.states['Pig01']!.pose['root']!.translation.x, closeTo(2, 1e-6));
      h.kill();
      expect(rt.engine.clipLayers, isEmpty);
    });

    test('an explicit priority (the session\'s Ver2) wins; a clip missing '
        'from the slice warns and plays nothing', () {
      fx.clip('stand');
      pig({});
      final rt = Runtime(SliceIndex(fx.path));
      final h = rt.startBaseLayer(
        'Pig01',
        'Walk Animation - Eyes',
        anim('stand.anm'),
        priority: -548,
      )!;
      expect(h.priority, -548);
      expect(
        rt.startBaseLayer('Pig01', 'Walk Animation - Idle', anim('gone.anm')),
        isNull,
      );
      expect(
        [for (final l in rt.log.lines) l['what']],
        ['Pig01: Walk Animation - Idle gone.anm not in the slice'],
      );
    });

    test('baseLayerFile: the animation, else the chore', () {
      expect(Runtime.baseLayerFile(anim('a.anm')), 'a.anm');
      expect(
        Runtime.baseLayerFile({
          'mhAnim': {'file': ''},
          'mhChore': {'file': 'c.chore'},
        }),
        'c.chore',
      );
      expect(Runtime.baseLayerFile(null), isNull);
    });
  });
}
