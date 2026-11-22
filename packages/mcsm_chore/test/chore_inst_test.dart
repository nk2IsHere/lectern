import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

import 'package:mcsm_chore/testing.dart';

void main() {
  ChoreData data(
    List<Map<String, Object?>> resources, {
    double length = 4,
    List<(String, List<int>)>? agents,
    Map<String, int> agentFlags = const {},
  }) => ChoreData.fromJson(
    chore(
      'c.chore',
      length,
      resources,
      agents ??
          [
            ('Jesse', [for (var i = 0; i < resources.length; i++) i]),
          ],
      agentFlags: agentFlags,
    ),
  );

  Map<String, Object?> anim({
    List<Map<String, Object?>>? time,
    List<Map<String, Object?>> contribution = const [],
    List<Map<String, Object?>> additive = const [],
    double resLength = 2,
    bool enabled = true,
  }) => resource(
    file: 'a.anm',
    typeCrc: TypeCrc.animation,
    resLength: resLength,
    enabled: enabled,
    values: [
      if (time != null) kv('float', 'Time', time),
      if (contribution.isNotEmpty) kv('float', 'contribution', contribution),
      if (additive.isNotEmpty) kv('float', 'additive', additive),
    ],
  );

  ChoreInst started(ChoreData d, {ChoreLoader? loader}) {
    final i = ChoreInst(d, loader: loader);
    i.controller
      ..play()
      ..advance(0);
    return i;
  }

  void at(ChoreInst i, double t) {
    i.controller.time = t;
    i.update();
  }

  group('resource time, contribution and additive', () {
    test('Time × resLength through SetTime: a sawtooth loops', () {
      final i = started(
        data([
          anim(
            time: [
              sample(0, 0.0),
              sample(2, 1.0, 1),
              sample(2, 0.0),
              sample(4, 1.0),
            ],
          ),
        ]),
      );
      final b = i.bindings.single;
      at(i, 1);
      expect(b.time, closeTo(1, 1e-9));
      at(i, 3);
      expect(b.time, closeTo(1, 1e-9));
    });

    test('over the length clamps, under 0 wraps', () {
      final i = started(
        data([
          anim(time: [sample(0, -0.25), sample(4, 2.0)]),
        ]),
      );
      at(i, 0);
      expect(i.bindings.single.time, closeTo(1.5, 1e-9));
      at(i, 4);
      expect(i.bindings.single.time, 2);
    });

    test('no Time curve: time-synced to the chore, with no clamp', () {
      final i = started(data([anim(resLength: 2)]));
      at(i, 3.25);
      expect(i.bindings.single.time, 3.25);
    });

    test('empty Time holds at 0; empty contribution mutes', () {
      final i = started(
        data([
          resource(
            file: 'a.anm',
            typeCrc: TypeCrc.animation,
            resLength: 2,
            values: [kv('float', 'Time', []), kv('float', 'contribution', [])],
          ),
        ]),
      );
      at(i, 1);
      final b = i.bindings.single;
      expect((b.time, b.contribution), (0.0, 0.0));
    });

    test(
      'contribution and additive come from the curves and the chore fade',
      () {
        final i = started(
          data([
            anim(
              time: [sample(0, 0.0)],
              contribution: [sample(0, 0.5)],
              additive: [sample(0, 0.25)],
            ),
            anim(time: [sample(0, 0.0)]),
          ]),
        );
        at(i, 0);
        final [a, b] = i.bindings.toList();
        expect((a.contribution, a.additiveMix), (0.5, 0.75));
        expect((b.contribution, b.additiveMix), (1.0, 1.0));
        i.controller
          ..fadeTo(0, 1)
          ..advance(0.5);
        i.update();
        expect(a.contribution, closeTo(0.25, 1e-9));
      },
    );
  });

  group('instancing per agent', () {
    test('disabled resources and resources no agent lists get no binding', () {
      final i = ChoreInst(
        data(
          [anim(enabled: false), anim(), anim()],
          agents: [
            ('Jesse', [0, 1]),
          ],
        ),
      );
      expect(i.bindings.map((b) => b.index), [1]);
    });

    // A resource whose `Chore Resource- Enabled Rule` isn't empty and tests
    // false is skipped, and an agent's mAgentEnabledRule likewise; nested
    // instances use their root's test (see formats/telltale/chore.md,
    // "Runtime basics").
    group('enabled rules', () {
      final told = rule([('logic_game', 'aa1d549e1dba68cc', 'bool', false)]);
      Map<String, Object?> gated(Map<String, Object?> r) => resource(
        file: 'g.anm',
        typeCrc: TypeCrc.animation,
        props: [enabledRuleProp(r)],
      );

      test('a resource whose rule tests false gets no binding; true binds; '
          'an empty rule is never tested', () {
        final d = data([anim(), gated(told), gated(rule())]);
        expect(d.resources[0].enabledRule, isNull);
        expect(d.resources[1].enabledRule, isNotNull);
        expect(d.resources[2].enabledRule, isNull);
        final seen = <Map<String, Object?>>[];
        var answer = false;
        bool test(Map<String, Object?> r) {
          seen.add(r);
          return answer;
        }

        expect(ChoreInst(d, ruleTest: test).bindings.map((b) => b.index), [
          0,
          2,
        ]);
        expect(seen, [same(d.resources[1].enabledRule)]);
        answer = true;
        expect(ChoreInst(d, ruleTest: test).bindings.map((b) => b.index), [
          0,
          1,
          2,
        ]);
        // No test: every resource binds (as before rules).
        expect(ChoreInst(d).bindings.length, 3);
      });

      test('an agent whose rule tests false is not instanced', () {
        final d = ChoreData.fromJson(
          chore(
            'c.chore',
            4,
            [anim()],
            [
              ('Jesse', [0]),
              ('Reuben', [0]),
              ('Petra', [0]),
            ],
            agentRules: {'Reuben': told, 'Petra': rule()},
          ),
        );
        expect(d.agents[1].enabledRule, isNotNull);
        expect(d.agents[2].enabledRule, isNull);
        final i = ChoreInst(d, ruleTest: (_) => false);
        expect(i.agents.map((a) => a.sceneAgent), ['Jesse', 'Petra']);
      });

      test('a nested chore\'s gated resource uses the root\'s test', () {
        final inner = chore(
          'inner.chore',
          2,
          [anim(), gated(told)],
          [
            ('default', [0, 1]),
          ],
        );
        final d = data([
          resource(
            resName: '2222222222222222',
            typeCrc: TypeCrc.chore,
            resLength: 2,
            embedded: true,
            embeddedChore: inner,
          ),
        ]);
        final i = ChoreInst(d, ruleTest: (_) => false);
        final nested = i.bindings.single.nested!;
        expect(nested.bindings.map((b) => b.index), [0]);
      });
    });

    test('a resource listed by two agents gets a controller per agent', () {
      final i = ChoreInst(
        data(
          [anim()],
          agents: [
            ('Jesse', [0]),
            ('Olivia', [0]),
          ],
        ),
      );
      expect(i.agents.map((a) => a.sceneAgent), ['Jesse', 'Olivia']);
      final [a, b] = i.bindings.toList();
      expect(identical(a.controller, b.controller), isFalse);
    });

    test(
      'ChorePlay pairs remap chore agents to scene agents (case-sensitive)',
      () {
        final d = data(
          [anim()],
          agents: [
            ('default', [0]),
            ('Olivia', [0]),
          ],
        );
        final i = ChoreInst(d, remap: {'default': 'Jesse', 'olivia': 'X'});
        expect(i.agents.map((a) => a.sceneAgent), ['Jesse', 'Olivia']);
        expect(i.resolveAgent('default'), 'Jesse');
      },
    );

    test('agents missing from the scene are skipped unless mFlags & 4', () {
      final d = data(
        [anim()],
        agents: [
          ('Ghost', [0]),
          ('Keep', [0]),
          ('Jesse', [0]),
        ],
        agentFlags: {'Keep': 4},
      );
      final i = ChoreInst(d, sceneAgent: (n) => n == 'Jesse' ? 'Jesse' : null);
      expect(i.agents.map((a) => a.sceneAgent), ['Keep', 'Jesse']);
    });

    test('a missing `*.scene` or audio-interface agent falls back to the '
        'bottom scene\'s', () {
      final d = data(
        [anim()],
        agents: [
          ('adv_wildernessMine.scene', [0]),
          ('audio_sfx_interface_adv_wildernessMine', [0]),
          ('audio_music_interface_adv_wilderness', [0]),
          ('audio_event_emitter_x', [0]),
          ('obj_elsewhere', [0]),
          // Present in the scene: no fallback.
          ('audio_reverb_interface_adv_here', [0]),
        ],
      );
      const live = {
        'adv_townFair.scene',
        'audio_sfx_interface_adv_townFair',
        'audio_music_interface_adv_townFair',
        'audio_reverb_interface_adv_here',
      };
      String? lookup(String n) => live.contains(n) ? n : null;
      final i = ChoreInst(
        d,
        sceneAgent: lookup,
        bottomScene: 'adv_townFair.scene',
      );
      expect(i.agents.map((a) => (a.agent.name, a.sceneAgent)), [
        ('adv_wildernessMine.scene', 'adv_townFair.scene'),
        (
          'audio_sfx_interface_adv_wildernessMine',
          'audio_sfx_interface_adv_townFair',
        ),
        (
          'audio_music_interface_adv_wilderness',
          'audio_music_interface_adv_townFair',
        ),
        ('audio_reverb_interface_adv_here', 'audio_reverb_interface_adv_here'),
      ]);
      expect(
        i.resolveAgent('audio_sfx_interface_adv_wildernessMine'),
        'audio_sfx_interface_adv_townFair',
      );
      // Without a bottom scene, the agents are skipped as before.
      final none = ChoreInst(d, sceneAgent: lookup);
      expect(none.agents.map((a) => a.sceneAgent), [
        'audio_reverb_interface_adv_here',
      ]);
    });

    test('Minecraft2.exe\'s camel-case interfaces fall back without adv_', () {
      // Ep205's cs_notFair_1 in the Control Center (formats/telltale/
      // chore.md "Agents no scene has").
      final d = data(
        [anim()],
        agents: [
          ('audio_sfxInterface_terminalMontage', [0]),
          ('audio_musicInterface_terminalMontage', [0]),
        ],
      );
      const live = {
        'audio_sfxInterface_terminalControlCenter',
        'audio_musicInterface_terminalControlCenter',
      };
      String? lookup(String n) => live.contains(n) ? n : null;
      ChoreInst make({required bool camel}) => ChoreInst(
        d,
        sceneAgent: lookup,
        bottomScene: 'adv_terminalControlCenter.scene',
        camelAudioInterfaces: camel,
      );
      expect(make(camel: true).agents.map((a) => a.sceneAgent), [
        'audio_sfxInterface_terminalControlCenter',
        'audio_musicInterface_terminalControlCenter',
      ]);
      // GameApp.exe has only the snake-case table.
      expect(make(camel: false).agents, isEmpty);
    });

    test('scene agent names come back in the scene\'s own case', () {
      final i = ChoreInst(
        data(
          [anim()],
          agents: [
            ('cam_Olivia_OTS', [0]),
          ],
        ),
        sceneAgent: (n) =>
            n.toLowerCase() == 'cam_olivia_ots' ? 'cam_olivia_OTS' : null,
      );
      expect(i.agents.single.sceneAgent, 'cam_olivia_OTS');
    });
  });

  group('nested chores', () {
    final inner = chore(
      'inner.chore',
      2,
      [
        resource(
          file: 'b.anm',
          typeCrc: TypeCrc.animation,
          resLength: 1,
          values: [
            kv('float', 'Time', [sample(0, 0.0), sample(2, 1.0)]),
          ],
        ),
        resource(file: 'c.anm', typeCrc: TypeCrc.animation, resLength: 1),
      ],
      [
        ('Sheep01', [0]),
        ('default', [1]),
      ],
    );
    Map<String, Object?> nestedRes({
      bool embed = false,
      Map<String, String> remap = const {'Sheep05': 'Sheep01'},
    }) => resource(
      resName: '2222222222222222',
      file: embed ? null : 'inner.chore',
      typeCrc: TypeCrc.chore,
      resLength: 2,
      embedded: embed,
      embeddedChore: embed ? inner : null,
      values: [
        // The parent plays the nested chore at half speed over its 4 s.
        kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
      ],
      props: [
        {
          'type': 'Map<String,String>',
          'key': sym('d3f307f7bc0feea8'),
          'value': {
            r'$map': [
              for (final e in remap.entries) [e.key, e.value],
            ],
          },
        },
      ],
    );
    ChoreData? load(String f) =>
        f == 'inner.chore' ? ChoreData.fromJson(inner) : null;

    for (final embed in [false, true]) {
      test('${embed ? 'embedded' : 'file'}: runs on the resource controller; '
          'one nested agent, picked through the remap', () {
        final i = started(
          data(
            [nestedRes(embed: embed)],
            agents: [
              ('Sheep05', [0]),
            ],
          ),
          loader: load,
        );
        at(i, 2);
        final b = i.bindings.single;
        expect(b.time, closeTo(1, 1e-9));
        final n = b.nested!;
        expect(identical(n.controller, b.controller), isTrue);
        expect(n.agents.single.agent.name, 'Sheep01');
        expect(n.agents.single.sceneAgent, 'Sheep05');
        // inner.chore t = 1 → Time 0.5 × 1 s.
        expect(n.bindings.single.time, closeTo(0.5, 1e-9));
        expect(n.resolveAgent('Sheep01'), 'Sheep05');
      });
    }

    test('no remapped match falls back to the nested `default` agent', () {
      final i = ChoreInst(
        data(
          [nestedRes(remap: const {})],
          agents: [
            ('Jesse', [0]),
          ],
        ),
        loader: load,
      );
      final n = i.bindings.single.nested!;
      expect(n.agents.single.agent.name, 'default');
      expect(n.agents.single.sceneAgent, 'Jesse');
      expect(n.bindings.single.index, 1);
    });

    test('nested agent names match case-insensitively; remap keys do not', () {
      final i = ChoreInst(
        data(
          [
            nestedRes(remap: const {'Sheep05': 'SHEEP01'}),
          ],
          agents: [
            ('Sheep05', [0]),
          ],
        ),
        loader: load,
      );
      expect(i.bindings.single.nested!.agents.single.agent.name, 'Sheep01');
      final j = ChoreInst(
        data(
          [
            nestedRes(remap: const {'sheep05': 'Sheep01'}),
          ],
          agents: [
            ('Sheep05', [0]),
          ],
        ),
        loader: load,
      );
      // 'Sheep05' isn't a key of {'sheep05': …}: no remap, so `default`.
      expect(j.bindings.single.nested!.agents.single.agent.name, 'default');
    });

    test('one nested instance per (agent, resource)', () {
      final i = ChoreInst(
        data(
          [nestedRes()],
          agents: [
            ('Sheep05', [0]),
            ('Jesse', [0]),
          ],
        ),
        loader: load,
      );
      final [a, b] = i.bindings.toList();
      expect(identical(a.nested, b.nested), isFalse);
      expect(a.nested!.agents.single.agent.name, 'Sheep01');
      expect(b.nested!.agents.single.agent.name, 'default');
    });

    test('a nested chore the loader cannot find has no instance', () {
      final i = ChoreInst(data([nestedRes()]), loader: (_) => null);
      expect(i.bindings.single.nested, isNull);
    });

    test(
      'a nested chore with no matching agent and no default drives nothing',
      () {
        final lonely = chore(
          'lonely.chore',
          1,
          [anim()],
          [
            ('Axel', [0]),
          ],
        );
        final i = ChoreInst(
          data([
            resource(
              file: 'lonely.chore',
              typeCrc: TypeCrc.chore,
              resLength: 1,
            ),
          ]),
          loader: (_) => ChoreData.fromJson(lonely),
        );
        expect(i.bindings.single.nested!.agents, isEmpty);
      },
    );

    test('a chore that nests itself stops at the depth limit', () {
      final self = chore(
        'self.chore',
        1,
        [resource(file: 'self.chore', typeCrc: TypeCrc.chore, resLength: 1)],
        [
          ('Jesse', [0]),
        ],
      );
      final i = ChoreInst(
        ChoreData.fromJson(self),
        loader: (_) => ChoreData.fromJson(self),
      );
      var depth = 0;
      for (ChoreInst? c = i; c != null; c = c.bindings.firstOrNull?.nested) {
        depth++;
      }
      expect(depth, ChoreInst.maxDepth + 1);
      expect(i.problems, isNotEmpty);
    });
  });

  test('a nested chore the slice lacks is recorded as a problem', () {
    final i = ChoreInst(
      data([
        resource(file: 'gone.chore', typeCrc: TypeCrc.chore, resLength: 1),
      ]),
      loader: (_) => null,
    );
    expect(i.problems.single, contains('gone.chore'));
  });

  group('attachments (ChoreAgent::Attachment)', () {
    ChoreInst build(String to) {
      final nested = ChoreData.fromJson(
        chore(
          'n.chore',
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
            ('prop_mgm', [0]),
            ('MinecraftGM', []),
          ],
          attachments: {
            'prop_mgm': attachment(
              to: to,
              node: 'wrist_R',
              pos: [0.1, 0.2, 0.3],
              preserveWorldPos: false,
            ),
          },
        ),
      );
      final top = ChoreData.fromJson(
        chore(
          'top.chore',
          1,
          [
            resource(
              resName: '2222222222222222',
              file: 'n.chore',
              typeCrc: TypeCrc.chore,
              props: [
                {
                  'type': 'Map<String,String>',
                  'key': sym('d3f307f7bc0feea8'),
                  'value': {
                    r'$map': [
                      ['Jesse', 'MinecraftGM'],
                      ['sword', 'prop_mgm'],
                    ],
                  },
                },
              ],
            ),
          ],
          [
            ('sword', [0]),
            ('Jesse', [0]),
          ],
        ),
      );
      return ChoreInst(
        top,
        sceneAgent: (n) =>
            const {'sword': 'sword', 'jesse': 'Jesse'}[n.toLowerCase()],
        loader: (f) => f == 'n.chore' ? nested : null,
      );
    }

    ChoreAgentInst prop(ChoreInst i) => i.bindings
        .expand((b) => b.nested?.agents ?? const <ChoreAgentInst>[])
        .firstWhere((ai) => ai.agent.name == 'prop_mgm');

    test('mAttachTo resolves through the remap chain to a scene agent '
        '(Resolve); the node is the Symbol of mAttachToNode', () {
      final a = prop(build('MinecraftGM'));
      expect(a.sceneAgent, 'sword');
      expect(a.attach!.agent, 'Jesse');
      expect(a.attach!.node, symbolOf('wrist_R'));
      expect(a.attach!.translation, [0.1, 0.2, 0.3]);
    });

    test('a target with no scene agent writes nothing', () {
      expect(prop(build('Nobody')).attach, isNull);
    });

    test('"nothing" detaches (agent "", the root node)', () {
      final a = prop(build('nothing')).attach!;
      expect(a.agent, '');
      expect(a.attached, isFalse);
    });

    test('LocationInfo round-trips the slice shape', () {
      const json = {
        r'$type': 'LocationInfo',
        'mAttachmentAgent': 'Olivia',
        'mAttachmentNode': {r'$sym': '35f49fbb806ff800'},
        'mInitialLocalTransform': {
          r'$type': 'Transform',
          'mRot': [0.0, 0.0, 0.0, 1.0],
          'mTrans': [1.0, 2.0, 3.0],
        },
      };
      final li = LocationInfo.parse(json)!;
      expect(li.agent, 'Olivia');
      expect(li.node, '35f49fbb806ff800');
      expect(LocationInfo.parse(li.toJson()), li);
    });
  });
}
