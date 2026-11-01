import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

const remapKey = 0xd3f307f7bc0feea8;

/// PropertySet with named keys (crc64OfName) and optional raw-crc keys.
MetaPropertySet ps(
  List<String> parents,
  Map<String, (String, Object?)> keys, {
  List<(int, String, Object?)> raw = const [],
}) => MetaPropertySet(
  2,
  0x100,
  [for (final p in parents) crc64OfName(p)],
  [
    for (final e in keys.entries)
      MetaPropGroup(e.value.$1, [(crc64OfName(e.key), e.value.$2)]),
    for (final (k, t, v) in raw) MetaPropGroup(t, [(k, v)]),
  ],
);

MetaHandle h(String file) => MetaHandle(crc64OfName(file));

MetaObject loc(String attach, List<double> t) => MetaObject(
  'LocationInfo',
  fields: {
    'mAttachmentAgent': attach,
    'mAttachmentNode': MetaSymbol(attach.isEmpty ? 0 : crc64OfName(attach)),
    'mInitialLocalTransform': MetaObject(
      'Transform',
      fields: {
        'mRot': [0.0, 0.0, 0.0, 1.0],
        'mTrans': t,
      },
    ),
  },
);

MetaObject agent(String name, MetaPropertySet props) => MetaObject(
  'Scene::AgentInfo',
  fields: {'mAgentName': name, 'mAgentSceneProps': props},
);

MetaObject scene(List<MetaObject> agents) => MetaObject(
  'Scene',
  fields: {'mName': 'a.scene'},
  extra: {'agents': agents},
);

MetaObject chore({
  required List<(String, List<int>)> agents,
  required List<(String, Map<String, String>?)> resources,
}) => MetaObject(
  'Chore',
  extra: {
    'resources': [
      for (final (file, remap) in resources)
        MetaObject(
          'ChoreResource',
          fields: {
            'mhObject': MetaHandleBase(crc64OfName(file), 1),
            'mbEmbedded': false,
            'mResourceProperties': ps(
              [],
              {},
              raw: [
                if (remap != null)
                  (
                    remapKey,
                    'Map<String,String,less<String>>',
                    MetaMap([for (final e in remap.entries) (e.key, e.value)]),
                  ),
              ],
            ),
          },
        ),
    ],
    'agents': [
      for (final (name, res) in agents)
        MetaObject(
          'ChoreAgent',
          fields: {'mAgentName': name, 'mResources': res},
        ),
    ],
  },
);

MetaObject dlog(List<String> chores) => MetaObject(
  'Dlg',
  fields: {
    'x': [for (final c in chores) h(c)],
  },
);

MetaObject landb(List<int> ids) => MetaObject(
  'LanguageDB',
  fields: {
    'mLanguageResources': MetaMap([
      for (final id in ids)
        (id, MetaObject('LanguageRes', fields: {'mID': id})),
    ]),
  },
);

class MemSource implements SliceInput {
  MemSource(this.files, {List<String> extraNames = const []})
    : _names = {
        for (final n in [...files.keys, ...extraNames]) crc64OfName(n): n,
      };
  final Map<String, Object?> files;
  final Map<int, String> _names;
  @override
  Object? root(String name) => files[name];
  @override
  String? nameOf(int crc) => _names[crc];
}

MetaPropertySet character(String skl, List<String> meshes) => ps([], {
  'Skeleton File': ('Handle<Skeleton>', h(skl)),
  'D3D Mesh List': ('DCArray<Handle<D3DMesh>>', [for (final m in meshes) h(m)]),
});

/// A scene with a scene agent pointing at a.dlog, Jesse and Olivia, plus [more] agents.
Map<String, Object?> world({
  List<MetaObject> more = const [],
  Map<String, Object?> files = const {},
}) => {
  'a.scene': scene([
    agent('a.scene', ps([], {'Scene - Dialog': ('Handle<Dlg>', h('a.dlog'))})),
    agent('Jesse', ps(['skM1_jesse.prop'], {})),
    agent('Olivia', ps(['skM1_olivia.prop'], {})),
    ...more,
  ]),
  'skM1_jesse.prop': character('skM1_jesse.skl', ['j.d3dmesh']),
  'skM1_olivia.prop': character('skM1_olivia.skl', ['o.d3dmesh']),
  ...files,
};

const skls = ['skM1_jesse.skl', 'skM1_olivia.skl', 'j.d3dmesh', 'o.d3dmesh'];

void main() {
  styleGuideTests();
  test(
    'character agent: skeleton, meshes, scene override hides a mesh, attachment',
    () {
      final g = SliceWalk(
        MemSource(
          {
            'a.scene': scene([
              agent(
                'Jesse',
                ps(
                  ['skM1_jesse.prop'],
                  {
                    'Mesh skM1_jesse_hat - Visible': ('bool', false),
                    'Scene: Location Info': (
                      'LocationInfo',
                      loc('group', [1, 2, 3]),
                    ),
                  },
                ),
              ),
              agent('group', ps([], {})),
            ]),
            'skM1_jesse.prop': ps([], {
              'Skeleton File': ('Handle<Skeleton>', h('skM1_jesse.skl')),
              'D3D Mesh List': (
                'DCArray<Handle<D3DMesh>>',
                [h('skM1_jesse_torso.d3dmesh'), h('skM1_jesse_hat.d3dmesh')],
              ),
              'Mesh skM1_jesse_hat - Visible': ('bool', true),
            }),
          },
          extraNames: [
            'skM1_jesse.skl',
            'skM1_jesse_torso.d3dmesh',
            'skM1_jesse_hat.d3dmesh',
          ],
        ),
      ).walk('a.scene');
      final j = g.agents.firstWhere((a) => a.name == 'Jesse');
      expect(j.kind, AgentKind.character);
      expect(j.skeleton, 'skM1_jesse.skl');
      expect(j.meshes, [
        ('skM1_jesse_torso.d3dmesh', true),
        ('skM1_jesse_hat.d3dmesh', false),
      ]);
      expect(j.meshProp, 'skM1_jesse.prop');
      expect(j.attachAgent, 'group');
      expect(j.attachNode, crc64OfName('group'));
      expect(j.translation, [1, 2, 3]);
      expect(j.rotation, [0, 0, 0, 1]);
      expect(j.props, ['skM1_jesse.prop']);
    },
  );

  test(
    'a name known outside this boot is reported as such, not as missing',
    () {
      MemSource src() => MemSource({
        'a.scene': scene([
          agent(
            'a.scene',
            ps([], {'Later': ('Handle<Chore>', h('later.chore'))}),
          ),
        ]),
      });
      final g = SliceWalk(
        src(),
        outsideBoot: (crc) =>
            crc == crc64OfName('later.chore') ? 'later.chore' : null,
      ).walk('a.scene');
      final u = g.unresolved.singleWhere((u) => u.from == 'a.scene');
      expect(u.ref, 'later.chore');
      expect(u.reason, 'named, but not in this boot');
      // Without the lookup, the old report stands.
      final g2 = SliceWalk(src()).walk('a.scene');
      expect(g2.unresolved.single.reason, 'name not in install');
    },
  );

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

  test('voice lines bind lipsync clips to the speaking agent', () {
    final g = SliceWalk(
      MemSource(
        world(
          files: {
            'a.dlog': dlog(['root.chore']),
            'a_english.landb': landb([42]),
            'root.chore': chore(
              agents: [
                ('Olivia', [0]),
              ],
              resources: [('42.lang', null)],
            ),
          },
        ),
        extraNames: [...skls, '42.anm'],
      ),
    ).walk('a.scene');
    final lip = g.animations.singleWhere((a) => a.animation == '42.anm');
    expect((lip.skeleton, lip.agent), ('skM1_olivia.skl', 'Olivia'));
    expect(lip.via, startsWith('lipsync:42'));
    expect(g.unresolved.where((u) => u.kind == 'handle'), isEmpty);
  });

  test('unresolved references are listed with a reason', () {
    final g = SliceWalk(
      MemSource(
        world(
          more: [
            agent(
              'obj_sword',
              ps([], {
                'D3D Mesh': ('Handle<D3DMesh>', h('sword.d3dmesh')),
                'Mystery': ('Handle<Chore>', const MetaHandle(0x1234)),
              }),
            ),
          ],
          files: {
            'a.dlog': dlog(['root.chore']),
            'root.chore': chore(
              agents: [
                ('ghost', [0]),
                ('obj_sword', [1]),
              ],
              resources: [('wave.anm', null), ('swing.anm', null)],
            ),
          },
        ),
        extraNames: [...skls, 'wave.anm', 'swing.anm', 'sword.d3dmesh'],
      ),
    ).walk('a.scene');
    Unresolved one(String kind) =>
        g.unresolved.singleWhere((u) => u.kind == kind);
    expect(one('handle').ref, hex64(0x1234));
    expect(one('agent').ref, 'ghost');
    expect(one('agent').reason, contains('runtime'));
    // A skeleton-less agent's clip is a prop clip (sidecar only), not
    // unresolved (REPORT-attachments §7.1).
    expect(g.unresolved.where((u) => u.kind == 'animation'), isEmpty);
    final swing = g.animations.singleWhere((b) => b.animation == 'swing.anm');
    expect(swing.skeleton, isNull);
    expect(swing.agent, 'obj_sword');
  });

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

  test('closure: meshes pull their textures; files grouped by extension', () {
    final g = SliceWalk(
      MemSource(
        world(
          files: {
            'j.d3dmesh': MetaObject(
              'D3DMesh',
              fields: {
                'mTextures': [
                  [
                    MetaObject('T', fields: {'mName': h('t.d3dtx')}),
                  ],
                ],
              },
            ),
          },
        ),
        extraNames: [...skls, 't.d3dtx'],
      ),
    ).walk('a.scene');
    expect(g.files['d3dtx'], {'t.d3dtx'});
    expect(g.files['d3dmesh'], containsAll(['j.d3dmesh', 'o.d3dmesh']));
    expect(
      g.files['prop'],
      containsAll(['skM1_jesse.prop', 'skM1_olivia.prop']),
    );
    expect(g.files['scene'], {'a.scene'});
  });

  test(
    'a skinned prop with a single D3D Mesh is a character with a mesh prop',
    () {
      final g = SliceWalk(
        MemSource(
          {
            'a.scene': scene([
              agent('obj_head', ps(['obj_head.prop'], {})),
            ]),
            'obj_head.prop': ps([], {
              'Skeleton File': ('Handle<Skeleton>', h('obj_head.skl')),
              'D3D Mesh': ('Handle<D3DMesh>', h('obj_head.d3dmesh')),
            }),
          },
          extraNames: ['obj_head.skl', 'obj_head.d3dmesh'],
        ),
      ).walk('a.scene');
      final a = g.agents.single;
      expect(a.kind, AgentKind.character);
      expect(a.meshProp, 'obj_head.prop');
    },
  );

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

  test('sprites are followed to their textures', () {
    final g = SliceWalk(
      MemSource(
        world(
          more: [
            agent(
              'fx',
              ps([], {'Sprite': ('Handle<ParticleSprite>', h('s.sprite'))}),
            ),
          ],
          files: {
            's.sprite': MetaObject(
              'ParticleSprite',
              fields: {'t': h('fx.d3dtx')},
            ),
          },
        ),
        extraNames: [...skls, 'fx.d3dtx'],
      ),
    ).walk('a.scene');
    expect(g.files['d3dtx'], contains('fx.d3dtx'));
  });

  /// A ChoreResource on name CRC [crc] of class [type]; optionally embedded or remapping.
  MetaObject resource(
    int crc,
    String type, {
    MetaObject? embedded,
    Map<String, String>? remap,
  }) => MetaObject(
    'ChoreResource',
    fields: {
      'mhObject': MetaHandleBase(crc, crc64OfName(type)),
      'mbEmbedded': embedded != null,
      'mResourceProperties': ps(
        [],
        {},
        raw: [
          if (remap != null)
            (
              remapKey,
              'Map<String,String,less<String>>',
              MetaMap([for (final e in remap.entries) (e.key, e.value)]),
            ),
        ],
      ),
    },
    extra: {
      'embedded': ?embedded,
      if (embedded != null) 'embeddedType': 'Chore',
    },
  );

  MetaObject rawChore(
    List<MetaObject> resources,
    List<(String, List<int>)> agents,
  ) => MetaObject(
    'Chore',
    extra: {
      'resources': resources,
      'agents': [
        for (final (n, r) in agents)
          MetaObject('ChoreAgent', fields: {'mAgentName': n, 'mResources': r}),
      ],
    },
  );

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

  // forestStage's crowd chores key "Style Guide" = GENERICJESSE on the
  // announcer; the Style component then plays that guide's idle chores on
  // it with default/Default/DEFAULT remapped (style.dart _apply, 0x61a2d0).
  test('a style guide\'s idle chores play on the agent it is set on', () {
    MetaObject guideTrack(String guide) => MetaObject(
      'KeyframedValue<String>',
      fields: {
        'Baseclass_AnimatedValueInterface<T>': MetaObject(
          'AnimatedValueInterface<String>',
          fields: {
            'Baseclass_AnimationValueInterfaceBase': MetaObject(
              'AnimationValueInterfaceBase',
              fields: {'mName': MetaSymbol(crc64OfName('Style Guide'))},
            ),
          },
        ),
        'mSamples': [
          MetaObject(
            'KeyframedValue<String>::Sample',
            fields: {'mValue': guide},
          ),
        ],
      },
    );
    final styled = MetaObject(
      'ChoreResource',
      fields: {
        'mhObject': MetaHandleBase(0, crc64OfName('Animation')),
        'mbEmbedded': false,
        'mControlAnimation': MetaObject(
          'Animation',
          fields: {
            'mValues': [guideTrack('GENERICJESSE')],
          },
        ),
      },
    );
    final g = SliceWalk(
      MemSource(
        world(
          more: [
            agent('AnnouncerB', ps(['skM1_announcerB.prop'], {})),
          ],
          files: {
            'a.dlog': dlog(['root.chore']),
            // Ghost isn't in the scene: no Style component, no idles (and
            // no gaps for them).
            'root.chore': rawChore(
              [styled],
              [
                ('AnnouncerB', [0]),
                ('Ghost', [0]),
              ],
            ),
            'skM1_announcerB.prop': character('skM1_announcerB.skl', [
              'an.d3dmesh',
            ]),
            'GENERICJESSE.style': MetaObject(
              'StyleGuide',
              fields: {
                'mIdle': MetaObject(
                  'AnimOrChore',
                  fields: {
                    'mhAnim': const MetaHandle(0),
                    'mhChore': h('idle_angry.chore'),
                  },
                ),
              },
            ),
            'idle_angry.chore': chore(
              agents: [
                ('default', [0]),
                ('Default', [1]),
              ],
              resources: [('moodAngryA.anm', null), ('handsUp.anm', null)],
            ),
          },
        ),
        extraNames: [
          ...skls,
          'skM1_announcerB.skl',
          'an.d3dmesh',
          'moodAngryA.anm',
          'handsUp.anm',
        ],
      ),
    ).walk('a.scene');
    expect(
      {
        for (final b in g.animations)
          if (b.agent == 'AnnouncerB') (b.animation, b.skeleton),
      },
      {
        ('moodAngryA.anm', 'skM1_announcerB.skl'),
        ('handsUp.anm', 'skM1_announcerB.skl'),
      },
    );
    expect(g.gaps, isEmpty);
    expect(g.unresolved.where((u) => u.kind == 'agent'), isEmpty);
  });

  test(
    'voice lines use LanguageRes explicit handles before the <id> convention',
    () {
      MetaObject line(int id, {String? anim, int flags = 0}) => MetaObject(
        'LanguageRes',
        fields: {
          'mID': id,
          'mFlags': flags,
          'mhAnimation': MetaHandle(anim == null ? 0 : crc64OfName(anim)),
          'mhVoiceData': const MetaHandle(0),
        },
      );
      final lang = MetaObject(
        'LanguageDB',
        fields: {
          'mLanguageResources': MetaMap([
            (42, line(42, anim: '99.anm')),
            (43, line(43)),
            (44, line(44, flags: 32)),
          ]),
        },
      );
      final g = SliceWalk(
        MemSource(
          world(
            files: {
              'a.dlog': dlog(['root.chore']),
              'a_english.landb': lang,
              'root.chore': chore(
                agents: [
                  ('Olivia', [0, 1, 2]),
                ],
                resources: [
                  ('42.lang', null),
                  ('43.lang', null),
                  ('44.lang', null),
                ],
              ),
            },
          ),
          extraNames: [...skls, '99.anm'],
        ),
      ).walk('a.scene');
      expect(
        g.animations.map((a) => (a.animation, a.agent)),
        contains(('99.anm', 'Olivia')),
      );
      final voice = g.unresolved.where((u) => u.kind == 'voiceLine');
      expect(voice.map((u) => u.ref), [
        '43',
      ], reason: '44 is flagged no-animation');
    },
  );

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

  test('non-finite transforms are unresolved, never NaN', () {
    final g = SliceWalk(
      MemSource({
        'a.scene': scene([
          agent(
            'Odd',
            ps([], {
              'Scene: Location Info': (
                'LocationInfo',
                loc('', [double.nan, 1, double.infinity]),
              ),
            }),
          ),
        ]),
      }),
    ).walk('a.scene');
    expect(g.agents.single.translation, [0, 1, 0]);
    expect(g.unresolved.where((u) => u.kind == 'transform'), hasLength(2));
  });

  test('overlay scenes (UI.lua SceneAdd, e.g. ui_overlay.scene): their '
      'agents follow the main scene\'s, tagged with their scene; the overlay '
      'scene\'s own agent is not listed; their props are walked', () {
    final g = SliceWalk(
      MemSource({
        ...world(),
        'ui_x.scene': scene([
          agent('ui_x.scene', ps([], {})),
          agent('ui_fade', ps(['ui_fade.prop'], {})),
        ]),
        'ui_fade.prop': ps([], {}),
      }, extraNames: skls),
    ).walk('a.scene', overlayScenes: ['ui_x.scene']);
    final names = [for (final a in g.agents) a.name];
    expect(names.last, 'ui_fade');
    expect(names, isNot(contains('ui_x.scene')));
    expect(g.agents.last.scene, 'ui_x.scene');
    expect(g.agents.first.scene, isNull);
    expect(g.files['prop'], contains('ui_fade.prop'));
  });

  test('a Procedural_LookAt resource\'s X/Y Axis Chore play on its agent: '
      'an axis chore\'s `default` binds to the owner, an axis anim directly '
      '(REPORT-lookat §2.1–2.2)', () {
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
  });

  test('extra roots are walked with their closure and add no agents', () {
    final g = SliceWalk(
      MemSource({
        'a.scene': scene([agent('Hero', ps([], {}))]),
        'project_audio.prop': ps(['module_base.prop'], {}),
        'module_base.prop': ps([], {}),
      }),
    ).walk('a.scene', extraRoots: ['project_audio.prop']);
    expect(g.files['prop'], {'project_audio.prop', 'module_base.prop'});
    expect([for (final a in g.agents) a.name], ['Hero']);
  });
}

/// Style guides (REPORT-style): "Style Guide"…"Style Guide5" values in
/// chore tracks and property sets name `<value>.style`.
void styleGuideTests() {
  MetaObject track(String key, List<String> values) => MetaObject(
    'KeyframedValue<String>',
    fields: {
      'Baseclass_AnimatedValueInterface<T>': MetaObject(
        'AnimatedValueInterface<String>',
        fields: {
          'Baseclass_AnimationValueInterfaceBase': MetaObject(
            'AnimationValueInterfaceBase',
            fields: {'mName': MetaSymbol(crc64OfName(key)), 'mFlags': 0},
          ),
        },
      ),
      'mSamples': [
        for (final v in values)
          MetaObject('KeyframedValue<String>::Sample', fields: {'mValue': v}),
      ],
    },
  );

  test('style guide names from chore tracks and props', () {
    final root = MetaObject(
      'Chore',
      extra: {
        'values': [
          track('Style Guide', ['REUBEN']),
          track('Style Guide2', ['REUBEN-BODY', '']),
          track('Style Idle', ['DisgustA']),
        ],
        'props': ps([], {'Style Guide3': ('String', 'JESSE')}),
      },
    );
    expect(styleGuideNames(root), {'REUBEN', 'REUBEN-BODY', 'JESSE'});
  });

  test('chore texture swaps name their textures (kind 0x16 strings)', () {
    MetaObject value(int kind, String type, List<Object?> samples) =>
        MetaObject(
          'KeyframedValue<$type>',
          fields: {
            'Baseclass_AnimatedValueInterface<T>': MetaObject(
              'AnimatedValueInterface<$type>',
              fields: {
                'Baseclass_AnimationValueInterfaceBase': MetaObject(
                  'AnimationValueInterfaceBase',
                  fields: {'mFlags': kind << 24 | 0x100000},
                ),
              },
            ),
            'mSamples': samples,
          },
        );
    MetaObject smp(Object? v) =>
        MetaObject('KeyframedValue<String>::Sample', fields: {'mValue': v});
    final root = MetaObject(
      'Chore',
      extra: {
        'values': [
          value(0x16, 'String', [
            smp('obj_screenBadlandsTown_blank.d3dtx'),
            smp('obj_screenBadlandsTown_transition.d3dtx'),
          ]),
          // Another String kind is not a texture name.
          value(0x05, 'String', [smp('not_a_texture')]),
        ],
      },
    );
    expect(choreTextureNames(root), {
      'obj_screenBadlandsTown_blank.d3dtx',
      'obj_screenBadlandsTown_transition.d3dtx',
    });
  });
}
