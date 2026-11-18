import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/walk_fixtures.dart'
    show MemSource, agent, character, chore, dlog, h, ps;

/// A 3D scene file named [name] holding [agents] (its own agent first).
MetaObject sceneOf(String name, List<MetaObject> agents) =>
    MetaObject('Scene', fields: {'mName': name}, extra: {'agents': agents});

/// Two 3D scenes, each with its own dialog and an agent `A` with a
/// different skeleton (episode M0 R1/R2).
Map<String, Object?> twoScenes({Map<String, Object?> files = const {}}) => {
  'a.scene': sceneOf('a.scene', [
    agent('a.scene', ps([], {'Scene - Dialog': ('Handle<Dlg>', h('a.dlog'))})),
    agent('A', ps(['a_rig.prop'], {'k': ('float', 1.0)})),
  ]),
  'b.scene': sceneOf('b.scene', [
    agent('b.scene', ps([], {'Scene - Dialog': ('Handle<Dlg>', h('b.dlog'))})),
    agent('A', ps(['b_rig.prop'], {'k': ('float', 2.0)})),
  ]),
  'a_rig.prop': character('a.skl', ['a.d3dmesh']),
  'b_rig.prop': character('b.skl', ['b.d3dmesh']),
  ...files,
};

const extra = ['a.skl', 'b.skl', 'a.d3dmesh', 'b.d3dmesh', 'x.anm', 'p.anm'];

void main() {
  test('every scene of the set is walked like the main scene, each agent '
      'tagged with its scene', () {
    final g = SliceWalk(
      MemSource(
        twoScenes(files: {'a.dlog': dlog([]), 'b.dlog': dlog([])}),
        extraNames: extra,
      ),
    ).walk('a.scene', sceneSet: ['a.scene', 'b.scene']);
    final as = g.agents.where((a) => a.name == 'A').toList();
    expect(
      [for (final a in as) (a.scene, a.skeleton)],
      [('a.scene', 'a.skl'), ('b.scene', 'b.skl')],
    );
    final scenes = g.agents.where((a) => a.kind == AgentKind.scene);
    expect(
      [for (final s in scenes) (s.name, s.scene)],
      [('a.scene', 'a.scene'), ('b.scene', 'b.scene')],
    );
    expect(g.files['dlog'], containsAll(['a.dlog', 'b.dlog']));
  });

  test("a chore of b's dialog binds A within b (its skeleton, via @b)", () {
    final g =
        SliceWalk(
          MemSource(
            twoScenes(
              files: {
                'a.dlog': dlog([]),
                'b.dlog': dlog(['x.chore']),
                'x.chore': chore(
                  agents: [
                    ('A', [0]),
                  ],
                  resources: [('x.anm', null)],
                ),
              },
            ),
            extraNames: extra,
          ),
        ).walk(
          'a.scene',
          sceneSet: ['a.scene', 'b.scene'],
          dialogScenes: {'b.dlog': 'b.scene'},
        );
    expect(
      [for (final b in g.animations) (b.skeleton, b.via)],
      [('b.skl', 'chore:x.chore#0@A@b.scene')],
    );
  });

  test('a dialog two scenes share binds each chore in the scene holding '
      'its agents (Ep102 env_templeHub.dlog in adv_templeHubDusk)', () {
    final g =
        SliceWalk(
          MemSource({
            'a.scene': sceneOf('a.scene', [
              agent(
                'a.scene',
                ps([], {'Scene - Dialog': ('Handle<Dlg>', h('s.dlog'))}),
              ),
              agent('A', ps(['a_rig.prop'], {'k': ('float', 1.0)})),
            ]),
            'b.scene': sceneOf('b.scene', [
              agent(
                'b.scene',
                ps([], {'Scene - Dialog': ('Handle<Dlg>', h('s.dlog'))}),
              ),
              agent('A', ps(['a_rig.prop'], {'k': ('float', 2.0)})),
              agent('G', ps(['b_rig.prop'], {'k': ('float', 3.0)})),
            ]),
            'a_rig.prop': character('a.skl', ['a.d3dmesh']),
            'b_rig.prop': character('b.skl', ['b.d3dmesh']),
            's.dlog': dlog(['x.chore', 'y.chore']),
            'x.chore': chore(
              agents: [
                ('A', [0]),
                ('G', [1]),
              ],
              resources: [('x.anm', null), ('p.anm', null)],
            ),
            'y.chore': chore(
              agents: [
                ('A', [0]),
              ],
              resources: [('x.anm', null)],
            ),
          }, extraNames: extra),
        ).walk(
          'a.scene',
          sceneSet: ['a.scene', 'b.scene'],
          dialogScenes: {'s.dlog': 'a.scene'},
        );
    expect([for (final b in g.animations) b.via]..sort(), [
      'chore:x.chore#0@A@b.scene',
      'chore:x.chore#1@G@b.scene',
      'chore:y.chore#0@A@a.scene',
      'chore:y.chore#0@A@b.scene',
    ]);
    expect(g.unresolved.where((u) => u.ref == 'G'), isEmpty);
  });

  test('a node-chain scene binds its chores there, falling back to the '
      "dialog's own scene (Ep102's recap Narrator)", () {
    final g =
        SliceWalk(
          MemSource({
            'h.scene': sceneOf('h.scene', [
              agent(
                'h.scene',
                ps([], {'Scene - Dialog': ('Handle<Dlg>', h('s.dlog'))}),
              ),
              agent('N', ps(['a_rig.prop'], {'k': ('float', 1.0)})),
            ]),
            'c.scene': sceneOf('c.scene', [
              agent('c.scene', ps([], {})),
              agent('A', ps(['b_rig.prop'], {'k': ('float', 2.0)})),
            ]),
            'a_rig.prop': character('a.skl', ['a.d3dmesh']),
            'b_rig.prop': character('b.skl', ['b.d3dmesh']),
            's.dlog': dlog(['x.chore']),
            'x.chore': chore(
              agents: [
                ('N', [0]),
                ('A', [1]),
              ],
              resources: [('x.anm', null), ('p.anm', null)],
            ),
          }, extraNames: extra),
        ).walk(
          'h.scene',
          sceneSet: ['h.scene', 'c.scene'],
          dialogScenes: {'s.dlog': 'h.scene'},
          dialogChainScenes: {
            's.dlog': ['c.scene'],
          },
        );
    expect(
      [for (final b in g.animations) (b.skeleton, b.via)]
        ..sort((x, y) => x.$2.compareTo(y.$2)),
      [
        ('a.skl', 'chore:x.chore#0@N@h.scene'),
        ('b.skl', 'chore:x.chore#1@A@c.scene'),
      ],
    );
    expect(g.unresolved, isEmpty);
  });

  test('a prop-named animation on a non-main scene agent binds there', () {
    final files = twoScenes(
      files: {
        'b_rig.prop': ps([], {
          'Skeleton File': ('Handle<Skeleton>', h('b.skl')),
          'D3D Mesh List': ('DCArray<Handle<D3DMesh>>', [h('b.d3dmesh')]),
          'Idle': ('Handle<Animation>', h('p.anm')),
        }),
      },
    );
    final g = SliceWalk(
      MemSource(files, extraNames: extra),
    ).walk('a.scene', sceneSet: ['a.scene', 'b.scene']);
    expect(
      [for (final b in g.animations) (b.skeleton, b.via)],
      [('b.skl', 'prop:b_rig.prop@A@b.scene')],
    );
  });

  test('a chore whose scene is unknown binds every scene\'s agent of the '
      'name, and reports the ambiguity', () {
    final g = SliceWalk(
      MemSource(
        twoScenes(
          files: {
            'u.dlog': dlog(['x.chore']),
            'x.chore': chore(
              agents: [
                ('A', [0]),
              ],
              resources: [('x.anm', null)],
            ),
          },
        ),
        extraNames: extra,
      ),
    ).walk('a.scene', sceneSet: ['a.scene', 'b.scene'], extraRoots: ['u.dlog']);
    expect(
      [for (final b in g.animations) (b.skeleton, b.via)],
      [
        ('a.skl', 'chore:x.chore#0@A@a.scene'),
        ('b.skl', 'chore:x.chore#0@A@b.scene'),
      ],
    );
    expect(g.unresolved.where((u) => u.kind == 'agent').map((u) => u.reason), [
      'scene unknown: A in a.scene, b.scene',
    ]);
  });

  test("a chore of a's dialog naming b's only agent is unresolved, not "
      'bound across scenes', () {
    final files = twoScenes(
      files: {
        'a.dlog': dlog(['x.chore']),
        'b.dlog': dlog([]),
        'x.chore': chore(
          agents: [
            ('OnlyB', [0]),
          ],
          resources: [('x.anm', null)],
        ),
      },
    );
    files['b.scene'] = sceneOf('b.scene', [
      agent('b.scene', ps([], {})),
      agent('OnlyB', ps(['b_rig.prop'], {})),
    ]);
    final g = SliceWalk(MemSource(files, extraNames: extra)).walk(
      'a.scene',
      sceneSet: ['a.scene', 'b.scene'],
      dialogScenes: {'a.dlog': 'a.scene'},
    );
    expect(g.animations, isEmpty);
    expect(g.unresolved.where((u) => u.kind == 'agent').map((u) => u.reason), [
      'not in scene a.scene',
    ]);
  });

  test('a single-scene walk keeps untagged agents and plain vias', () {
    final g = SliceWalk(
      MemSource(
        twoScenes(
          files: {
            'a.dlog': dlog(['x.chore']),
            'x.chore': chore(
              agents: [
                ('A', [0]),
              ],
              resources: [('x.anm', null)],
            ),
          },
        ),
        extraNames: extra,
      ),
    ).walk('a.scene');
    expect(g.agents.map((a) => a.scene).toSet(), {null});
    expect([for (final b in g.animations) b.via], ['chore:x.chore#0@A']);
  });

  // The wilderness lightswitch: a chore a dialog's script or
  // visibility text names by string is in the closure, played in the
  // dialog's scene.
  test("a dialog script literal's chore is a root, bound in the dialog's "
      'scene', () {
    final g =
        SliceWalk(
          MemSource(
            twoScenes(
              files: {
                'a.dlog': dlog([]),
                'b.dlog': MetaObject(
                  'Dlg',
                  extra: {
                    'nodes': [
                      MetaObject(
                        'DlgNodeScript',
                        fields: {
                          'mScriptText': 'ChorePlay("x"); local n = "nothing"',
                          'mScriptVisCond': "AgentHide('lit2.chore')",
                        },
                      ),
                    ],
                  },
                ),
                'x.chore': chore(
                  agents: [
                    ('A', [0]),
                  ],
                  resources: [('x.anm', null)],
                ),
                'lit2.chore': chore(agents: const [], resources: const []),
              },
            ),
            extraNames: extra,
          ),
        ).walk(
          'a.scene',
          sceneSet: ['a.scene', 'b.scene'],
          dialogScenes: {'b.dlog': 'b.scene'},
        );
    expect(g.files['chore'], {'x.chore', 'lit2.chore'});
    expect(
      [for (final b in g.animations) (b.skeleton, b.via)],
      [('b.skl', 'chore:x.chore#0@A@b.scene')],
    );
  });

  // ui_notification_backgroundWidth.chore: Notification.lua plays it by
  // name (an extra root, no file referrer); its mChoreSceneFile is
  // logic.scene; it animates ui_notification_background, a skinned agent of
  // an added UI scene. The clip must bind to that agent's skeleton.
  test("a chore the Lua names binds its clip to an added scene's agent", () {
    final g =
        SliceWalk(
          MemSource(
            twoScenes(
              files: {
                'ui_n.scene': sceneOf('ui_n.scene', [
                  agent('ui_n.scene', ps([], {})),
                  agent('bg', ps(['bg_rig.prop'], {})),
                ]),
                'bg_rig.prop': character('bg.skl', ['bg.d3dmesh']),
                'w.chore': chore(
                  agents: [
                    ('bg', [0]),
                  ],
                  resources: [('x.anm', null)],
                ),
              },
            ),
            extraNames: [...extra, 'bg.skl', 'bg.d3dmesh'],
          ),
        ).walk(
          'a.scene',
          sceneSet: ['a.scene', 'b.scene'],
          addedScenes: ['ui_n.scene'],
          extraRoots: ['w.chore'],
        );
    expect(
      [for (final b in g.animations) (b.skeleton, b.via)],
      [('bg.skl', 'chore:w.chore#0@bg@ui_n.scene')],
    );
  });

  // cs_competition_21 keys Petra's "Walk Animation - Forward" to
  // skM1_move_petraWalkHoldPickAxe.chore (a KeyframedValue<AnimOrChore> in a
  // resource's control animation); the WalkAnimator plays it on her, so its
  // clips must be sliced for her skeleton.
  test('a chore an AnimOrChore key names is walked for the keyed agent', () {
    final x = chore(
      agents: [
        ('A', [0]),
      ],
      resources: [('', null)],
    );
    final res = (x.extra['resources'] as List).first as MetaObject;
    res.fields['mhObject'] = MetaHandleBase(0, 1);
    res.fields['mControlAnimation'] = MetaObject(
      'Animation',
      extra: {
        'values': [
          MetaObject(
            'KeyframedValue<AnimOrChore>',
            fields: {
              'mSamples': [
                MetaObject(
                  'KeyframedValue<AnimOrChore>::Sample',
                  fields: {
                    'mValue': MetaObject(
                      'AnimOrChore',
                      fields: {
                        'mhAnim': MetaHandleBase(0, 1),
                        // Typed, as the shipped chores store it.
                        'mhChore': MetaHandle(crc64OfName('w.chore')),
                      },
                    ),
                  },
                ),
              ],
            },
          ),
        ],
      },
    );
    final g = SliceWalk(
      MemSource(
        twoScenes(
          files: {
            'u.dlog': dlog(['x.chore']),
            'x.chore': x,
            'w.chore': chore(
              agents: [
                ('A', [0]),
              ],
              resources: [('p.anm', null)],
            ),
          },
        ),
        extraNames: extra,
      ),
    ).walk('a.scene', sceneSet: ['a.scene', 'b.scene'], extraRoots: ['u.dlog']);
    expect(
      [for (final b in g.animations) (b.skeleton, b.via)],
      containsAll([
        ('a.skl', 'chore:w.chore#0@A@a.scene'),
        ('b.skl', 'chore:w.chore#0@A@b.scene'),
      ]),
    );
  });

  test("an agent of a scene's chore that no scene holds is made at run "
      'time: its clip is a prop clip, not a gap of that scene', () {
    final g =
        SliceWalk(
          MemSource(
            twoScenes(
              files: {
                'a.dlog': dlog([]),
                'b.dlog': dlog(['x.chore']),
                'x.chore': chore(
                  agents: [
                    ('defaultWeapon', [0]),
                  ],
                  resources: [('p.anm', null)],
                ),
              },
            ),
            extraNames: extra,
          ),
        ).walk(
          'a.scene',
          sceneSet: ['a.scene', 'b.scene'],
          dialogScenes: {'b.dlog': 'b.scene'},
        );
    expect(
      [for (final b in g.animations) (b.animation, b.skeleton, b.agent)],
      [('p.anm', null, 'defaultWeapon')],
    );
    expect([for (final x in g.gaps) x.reason], ['not in scene (runtime-only)']);
  });
}
