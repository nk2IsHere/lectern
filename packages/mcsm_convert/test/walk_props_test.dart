import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/walk_fixtures.dart';

void main() {
  // CombatZombieAI.lua's ZombieHit plays ChorePlay(kHitReactChore, 70,
  // "default", agentName): the zombie's props name the function ("Combat
  // Enemy - Hit Function" = "ZombieHit"), the script names the chore.
  test('a prop callback\'s script chores play on the agent as default', () {
    final g =
        SliceWalk(
          MemSource(
            world(
              more: [
                agent('Zombie01', ps(['skM1_zombie.prop'], {})),
                agent('Zombie02', ps(['skM1_zombie.prop'], {})),
                // Names no callback: gets no clip.
                agent('Bystander', ps(['skM1_olivia.prop'], {})),
              ],
              files: {
                'skM1_zombie.prop': ps([], {
                  'Skeleton File': ('Handle<Skeleton>', h('skM1_zombie.skl')),
                  'D3D Mesh List': (
                    'DCArray<Handle<D3DMesh>>',
                    [h('z.d3dmesh')],
                  ),
                  'Combat Enemy - Hit Function': ('String', 'ZombieHit'),
                }),
                'hit.chore': chore(
                  agents: [
                    ('default', [0]),
                    ('Jesse', [1]),
                  ],
                  resources: [('hitReact.anm', null), ('jesseHit.anm', null)],
                ),
                // No `default` agent: the callback adds nothing.
                'other.chore': chore(
                  agents: [
                    ('Olivia', [0]),
                  ],
                  resources: [('wave.anm', null)],
                ),
              },
            ),
            extraNames: [
              ...skls,
              'skM1_zombie.skl',
              'z.d3dmesh',
              'hitReact.anm',
              'jesseHit.anm',
              'wave.anm',
            ],
          ),
        ).walk(
          'a.scene',
          // The Lua names the chores (extra roots), as the slicer passes them.
          extraRoots: ['hit.chore', 'other.chore'],
          luaCallbacks: {
            'ZombieHit': {'hit.chore', 'other.chore'},
          },
        );
    final hit = g.animations.where((b) => b.animation == 'hitReact.anm');
    expect(
      {for (final b in hit) (b.agent, b.skeleton)},
      {('Zombie01', 'skM1_zombie.skl'), ('Zombie02', 'skM1_zombie.skl')},
    );
    expect(hit.first.via, 'chore:hit.chore#0@Zombie01');
    // The chore's other agents still bind by name.
    expect(
      {
        for (final b in g.animations)
          if (b.animation == 'jesseHit.anm') b.agent,
      },
      {'Jesse'},
    );
    expect(
      {
        for (final b in g.animations)
          if (b.animation == 'wave.anm') b.agent,
      },
      {'Olivia'},
    );
    // The bound chore's `default` is no longer runtime-only.
    expect(g.unresolved.where((u) => u.ref == 'default'), isEmpty);
  });

  // The WalkAnimator's base layers play with the agent's "Idle Agent Remap"
  // plus default → the agent (Runtime.walkAnimatorRemap; the forestStage
  // fans: GenericMaleFair → GenericMaleFair01).
  test('base-layer chores play with the agent\'s Idle Agent Remap', () {
    MetaObject animOrChore(String chore) => MetaObject(
      'AnimOrChore',
      fields: {'mhAnim': const MetaHandle(0), 'mhChore': h(chore)},
    );
    final g = SliceWalk(
      MemSource(
        world(
          more: [
            agent(
              'Fan01',
              ps(
                ['skM1_genericMale.prop'],
                {
                  'Idle Agent Remap': (
                    'Map<String,String,less<String>>',
                    MetaMap([('GenericMaleFair', 'Fan01')]),
                  ),
                },
              ),
            ),
          ],
          files: {
            'skM1_genericMale.prop': ps([], {
              'Skeleton File': ('Handle<Skeleton>', h('skM1_genericMale.skl')),
              'D3D Mesh List': ('DCArray<Handle<D3DMesh>>', [h('g.d3dmesh')]),
              'Walk Animation - Idle': (
                'AnimOrChore',
                animOrChore('idle.chore'),
              ),
              // Not a base layer: default only.
              'Other Chore': ('Handle<Chore>', h('other.chore')),
            }),
            'idle.chore': chore(
              agents: [
                ('GenericMaleFair', [0]),
                ('default', [1]),
              ],
              resources: [('crowdIdle.anm', null), ('face.anm', null)],
            ),
            'other.chore': chore(
              agents: [
                ('GenericMaleFair', [0]),
              ],
              resources: [('wave.anm', null)],
            ),
          },
        ),
        extraNames: [
          ...skls,
          'skM1_genericMale.skl',
          'g.d3dmesh',
          'crowdIdle.anm',
          'face.anm',
          'wave.anm',
        ],
      ),
    ).walk('a.scene');
    expect(
      {
        for (final b in g.animations)
          if (b.agent == 'Fan01') b.animation,
      },
      {'crowdIdle.anm', 'face.anm'},
    );
    // The play that has no agent is a clip gap: wave.anm on GenericMaleFair.
    final gap = g.gaps.singleWhere((x) => x.animation == 'wave.anm');
    expect(gap.agent, 'GenericMaleFair');
    expect(gap.via, 'chore:other.chore#0@GenericMaleFair');
    expect(gap.reason, contains('runtime-only'));
    // Its clip converts as a prop clip, for a skeleton-less agent the Lua
    // remaps it to (a chore's defaultWeapon: the weapon's own moves).
    expect(
      g.animations
          .where((b) => b.animation == 'wave.anm')
          .map((b) => b.skeleton),
      [null],
    );
  });

  // AgentSetBulkIdles (ChoreUtilities.lua) sets an agent's idle to
  // `<base>_<Skeleton Face>.chore` at run time (Ep105's crowd in
  // adv_skylandTownDestroyed): a default-only chore of the scene ending in
  // `_<face>` plays on the scene's agents of that face, not as a root.
  test('bulk idles play on the agents of their Skeleton Face', () {
    MetaPropertySet face(String skl, String f, {String? remap}) => ps([], {
      'Skeleton File': ('Handle<Skeleton>', h(skl)),
      'D3D Mesh List': ('DCArray<Handle<D3DMesh>>', [h('g.d3dmesh')]),
      'Skeleton Face': ('String', f),
      'Idle Agent Remap': ?(remap == null
          ? null
          : (
              'Map<String,String,less<String>>',
              MetaMap([('GenericMale', remap)]),
            )),
    });
    final g = SliceWalk(
      MemSource(
        world(
          more: [
            agent('Guard1', face('skM1_guard.skl', 'jesse')),
            agent('Woman1', face('skM1_woman.skl', 'ivor')),
          ],
          files: {
            'a.dlog': dlog([
              'a_crowdStand_jesse.chore',
              'a_crowdStand_ivor.chore',
              'a_crowdStand.chore',
            ]),
            for (final f in ['_jesse', '_ivor', ''])
              'a_crowdStand$f.chore': chore(
                agents: [
                  ('default', [0]),
                ],
                resources: [('stand$f.anm', null)],
              ),
          },
        ),
        extraNames: [
          ...skls,
          'skM1_guard.skl',
          'skM1_woman.skl',
          'g.d3dmesh',
          'stand_jesse.anm',
          'stand_ivor.anm',
          'stand.anm',
        ],
      ),
    ).walk('a.scene');
    expect({
      for (final b in g.animations) '${b.agent}:${b.animation}',
    }, containsAll(['Guard1:stand_jesse.anm', 'Woman1:stand_ivor.anm']));
    expect(
      g.animations.where(
        (b) => b.agent == 'Guard1' && b.animation == 'stand_ivor.anm',
      ),
      isEmpty,
    );
    // The face-less chore binds nothing: its default stays unresolved.
    expect(g.unresolved.where((u) => u.ref == 'default').map((u) => u.from), [
      'chore:a_crowdStand.chore#0@default',
    ]);
  });

  // UI.lua SceneAdds the UI scenes: their agents' props play too (a
  // ui_peek arrow's "Walk Animation - Idle" chore).
  test('added scenes\' agents play what their props name', () {
    final g = SliceWalk(
      MemSource(
        {
          'a.scene': scene([agent('Hero', ps([], {}))]),
          'ui_peek.scene': scene([
            agent('ui_peek.scene', ps([], {})),
            agent(
              'ui_peek_arrow1',
              ps([], {
                'D3D Mesh': ('Handle<D3DMesh>', h('arrow.d3dmesh')),
                'Walk Animation - Idle': (
                  'AnimOrChore',
                  MetaObject(
                    'AnimOrChore',
                    fields: {
                      'mhAnim': const MetaHandle(0),
                      'mhChore': h('ui_peek_arrow.chore'),
                    },
                  ),
                ),
              }),
            ),
          ]),
          'ui_peek_arrow.chore': chore(
            agents: [
              ('default', [0]),
            ],
            resources: [('ui_peek_arrow.anm', null)],
          ),
        },
        extraNames: ['arrow.d3dmesh', 'ui_peek_arrow.anm'],
      ),
    ).walk('a.scene', addedScenes: ['ui_peek.scene']);
    final b = g.animations.singleWhere(
      (b) => b.animation == 'ui_peek_arrow.anm',
    );
    expect((b.agent, b.skeleton), ('ui_peek_arrow1', null));
    expect(g.gaps, isEmpty);
  });

  test('an unbound Lua-named chore\'s default stays runtime-only', () {
    final g =
        SliceWalk(
          MemSource(
            world(
              files: {
                'hit.chore': chore(
                  agents: [
                    ('default', [0]),
                  ],
                  resources: [('hitReact.anm', null)],
                ),
              },
            ),
            extraNames: [...skls, 'hitReact.anm'],
          ),
        ).walk(
          'a.scene',
          extraRoots: ['hit.chore'],
          luaCallbacks: {
            'ZombieHit': {'hit.chore'},
          },
        );
    expect(
      g.unresolved.singleWhere((u) => u.ref == 'default').reason,
      contains('runtime-only'),
    );
  });

  test(
    'animations and chores in an agent\'s props play on that agent (default)',
    () {
      final g = SliceWalk(
        MemSource(
          world(
            files: {
              'skM1_jesse.prop': ps([], {
                'Skeleton File': ('Handle<Skeleton>', h('skM1_jesse.skl')),
                'D3D Mesh List': ('DCArray<Handle<D3DMesh>>', [h('j.d3dmesh')]),
                'Walk': (
                  'AnimOrChore',
                  MetaObject(
                    'AnimOrChore',
                    fields: {
                      'mhAnim': h('walk.anm'),
                      'mhChore': const MetaHandle(0),
                    },
                  ),
                ),
                'Idle': ('Handle<Chore>', h('idle.chore')),
              }),
              'idle.chore': chore(
                agents: [
                  ('default', [0]),
                ],
                resources: [('breathe.anm', null)],
              ),
            },
          ),
          extraNames: [...skls, 'walk.anm', 'breathe.anm'],
        ),
      ).walk('a.scene');
      final b = {for (final a in g.animations) (a.animation, a.agent)};
      expect(b, containsAll([('walk.anm', 'Jesse'), ('breathe.anm', 'Jesse')]));
      expect(g.unresolved.where((u) => u.ref == 'default'), isEmpty);
    },
  );
}
