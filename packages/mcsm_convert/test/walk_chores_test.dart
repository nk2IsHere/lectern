import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/walk_fixtures.dart';

void main() {
  test('nested chore remaps agents to the parent\'s names', () {
    final g = SliceWalk(
      MemSource(
        world(
          files: {
            'a.dlog': dlog(['root.chore']),
            'root.chore': chore(
              agents: [
                ('Jesse', [0, 1]),
              ],
              resources: [
                ('wave.anm', null),
                ('nested.chore', {'Jesse': 'GM'}),
              ],
            ),
            'nested.chore': chore(
              agents: [
                ('GM', [0]),
                ('Olivia', [1]),
              ],
              resources: [('jump.anm', null), ('nod.anm', null)],
            ),
          },
        ),
        extraNames: [...skls, 'wave.anm', 'jump.anm', 'nod.anm'],
      ),
    ).walk('a.scene');
    final b = {
      for (final a in g.animations) (a.animation, a.skeleton, a.agent),
    };
    expect(
      b,
      containsAll([
        ('wave.anm', 'skM1_jesse.skl', 'Jesse'),
        ('jump.anm', 'skM1_jesse.skl', 'Jesse'),
      ]),
    );
    // The parent's Jesse instantiates only the nested GM (narrative.md
    // "Nested chores"): the nested Olivia track never plays.
    expect(b.where((x) => x.$1 == 'nod.anm'), isEmpty);
    expect(
      g.unresolved.where((u) => u.ref == 'GM'),
      isEmpty,
      reason: 'nested chore is not a root',
    );
  });

  test('a nested chore without the parent\'s name plays its default', () {
    final g = SliceWalk(
      MemSource(
        world(
          files: {
            'a.dlog': dlog(['root.chore']),
            'root.chore': chore(
              agents: [
                ('Olivia', [0]),
              ],
              resources: [('nested.chore', null)],
            ),
            'nested.chore': chore(
              agents: [
                ('default', [0]),
                ('Jesse', [1]),
              ],
              resources: [('point.anm', null), ('jump.anm', null)],
            ),
          },
        ),
        extraNames: [...skls, 'point.anm', 'jump.anm'],
      ),
    ).walk('a.scene');
    final b = {
      for (final a in g.animations) (a.animation, a.skeleton, a.agent),
    };
    expect(b, contains(('point.anm', 'skM1_olivia.skl', 'Olivia')));
    expect(b.where((x) => x.$1 == 'jump.anm'), isEmpty);
    expect(g.unresolved.where((u) => u.ref == 'default'), isEmpty);
  });

  test('an animation on two characters binds to both skeletons', () {
    final g = SliceWalk(
      MemSource(
        world(
          files: {
            'a.dlog': dlog(['root.chore']),
            'root.chore': chore(
              agents: [
                ('Jesse', [0]),
                ('Olivia', [0]),
              ],
              resources: [('wave.anm', null)],
            ),
          },
        ),
        extraNames: [...skls, 'wave.anm'],
      ),
    ).walk('a.scene');
    expect(
      {for (final a in g.animations) a.skeleton},
      {'skM1_jesse.skl', 'skM1_olivia.skl'},
    );
  });

  test('non-file chore resources are references, not unresolved', () {
    MetaObject res(int crc, String type, {MetaObject? embedded}) => MetaObject(
      'ChoreResource',
      fields: {
        'mhObject': MetaHandleBase(crc, crc64OfName(type)),
        'mbEmbedded': embedded != null,
        'mResourceProperties': ps([], {}),
      },
      extra: {
        'embedded': ?embedded,
        if (embedded != null) 'embeddedType': 'Chore',
      },
    );
    final inner = chore(
      agents: [
        ('Jesse', [0]),
      ],
      resources: [('wave.anm', null)],
    );
    final root = MetaObject(
      'Chore',
      extra: {
        'resources': [
          res(0x51, 'SoundEventData'),
          res(0x52, 'Procedural_LookAt'),
          res(0x53, 'Chore', embedded: inner),
          res(0x54, 'Animation'),
        ],
        'agents': [
          MetaObject(
            'ChoreAgent',
            fields: {
              'mAgentName': 'Jesse',
              'mResources': [0, 1, 2, 3],
            },
          ),
        ],
      },
    );
    final g = SliceWalk(
      MemSource(
        world(
          files: {
            'a.dlog': dlog(['root.chore']),
            'root.chore': root,
          },
        ),
        extraNames: [...skls, 'wave.anm'],
      ),
    ).walk('a.scene');
    expect(
      {for (final r in g.references) (r.ref, r.kind)},
      {(hex64(0x51), 'SoundEventData'), (hex64(0x52), 'Procedural_LookAt')},
    );
    expect(g.unresolved.map((u) => u.ref), [hex64(0x54)]);
    expect(
      g.animations.map((a) => (a.animation, a.agent)),
      contains(('wave.anm', 'Jesse')),
      reason: 'embedded chore still binds',
    );
  });

  test(
    'embedded chores no agent holds are walked; siblings play each other by name CRC',
    () {
      // E1 (held by no agent) plays sibling E2 by CRC, renaming Jesse → Hero; E2's Hero plays jump.
      final e2 = rawChore(
        [resource(crc64OfName('jump.anm'), 'Animation')],
        [
          ('Hero', [0]),
        ],
      );
      final e1 = rawChore(
        [
          resource(0xE2, 'Chore', remap: {'Jesse': 'Hero'}),
        ],
        [
          ('Jesse', [0]),
        ],
      );
      final root = rawChore(
        [
          resource(0xE1, 'Chore', embedded: e1),
          resource(0xE2, 'Chore', embedded: e2),
        ],
        [('Jesse', [])],
      );
      final g = SliceWalk(
        MemSource(
          world(
            files: {
              'a.dlog': dlog(['root.chore']),
              'root.chore': root,
            },
          ),
          extraNames: [...skls, 'jump.anm'],
        ),
      ).walk('a.scene');
      expect(
        g.animations.map((a) => (a.animation, a.skeleton, a.agent)),
        contains(('jump.anm', 'skM1_jesse.skl', 'Jesse')),
      );
      expect(g.unresolved.where((u) => u.ref == 'Hero'), isEmpty);
    },
  );

  test(
    'every closure animation is bound or unresolved; runtime agents keep every source',
    () {
      final g = SliceWalk(
        MemSource(
          world(
            files: {
              'a.dlog': MetaObject(
                'Dlg',
                fields: {
                  'x': [h('one.chore'), h('two.chore'), h('orphan.anm')],
                },
              ),
              'one.chore': chore(
                agents: [
                  ('ghost', [0]),
                ],
                resources: [('wave.anm', null)],
              ),
              'two.chore': chore(
                agents: [
                  ('ghost', [0]),
                ],
                resources: [('wave.anm', null)],
              ),
            },
          ),
          extraNames: [...skls, 'wave.anm', 'orphan.anm'],
        ),
      ).walk('a.scene');
      final orphan = g.unresolved.singleWhere((u) => u.ref == 'orphan.anm');
      expect(orphan.kind, 'animation');
      expect(orphan.reason, contains('no player'));
      expect(g.unresolved.where((u) => u.ref == 'ghost').length, 2);
    },
  );

  test(
    'a Procedural_LookAt resource\'s X/Y Axis Chore play on its agent: '
    'an axis chore\'s `default` binds to the owner, an axis anim directly',
    () {
      MetaObject animOrChore({String? anim, String? chore}) => MetaObject(
        'AnimOrChore',
        fields: {
          'mhAnim': MetaHandle(anim == null ? 0 : crc64OfName(anim)),
          'mhChore': MetaHandle(chore == null ? 0 : crc64OfName(chore)),
        },
      );
      final lookAtRes = MetaObject(
        'ChoreResource',
        fields: {
          'mhObject': MetaHandleBase(
            crc64OfName('lookat#1'),
            crc64OfName('Procedural_LookAt'),
          ),
          'mbEmbedded': false,
          'mResourceProperties': ps([], {
            'X Axis Chore': ('AnimOrChore', animOrChore(chore: 'axisX.chore')),
            'Y Axis Chore': ('AnimOrChore', animOrChore(anim: 'axisY.anm')),
          }),
        },
      );
      final eyes = MetaObject(
        'Chore',
        extra: {
          'resources': [lookAtRes],
          'agents': [
            MetaObject(
              'ChoreAgent',
              fields: {
                'mAgentName': 'Jesse',
                'mResources': [0],
              },
            ),
          ],
        },
      );
      final g = SliceWalk(
        MemSource(
          world(
            files: {
              'skM1_jesse.prop': ps([], {
                'Skeleton File': ('Handle<Skeleton>', h('skM1_jesse.skl')),
                'D3D Mesh List': ('DCArray<Handle<D3DMesh>>', [h('j.d3dmesh')]),
                'Walk Animation - Eyes': (
                  'AnimOrChore',
                  animOrChore(chore: 'eyes.chore'),
                ),
              }),
              'eyes.chore': eyes,
              'axisX.chore': chore(
                agents: [
                  ('default', [0]),
                ],
                resources: [('eyesX.anm', null)],
              ),
            },
          ),
          extraNames: [...skls, 'eyesX.anm', 'axisY.anm'],
        ),
      ).walk('a.scene');
      final bound = {
        for (final b in g.animations) (b.animation, b.skeleton, b.agent),
      };
      expect(bound, contains(('eyesX.anm', 'skM1_jesse.skl', 'Jesse')));
      expect(bound, contains(('axisY.anm', 'skM1_jesse.skl', 'Jesse')));
      expect(
        g.unresolved.where((u) => u.ref == 'eyesX.anm' || u.ref == 'axisY.anm'),
        isEmpty,
      );
    },
  );
}
