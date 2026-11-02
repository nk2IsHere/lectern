import 'package:mcsm_chore/mcsm_chore.dart' show TypeCrc;
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show Runtime;
import 'package:test/test.dart';

import 'support/floor.dart';
import 'support/session_fixture.dart';

/// The WalkAnimator (REPORT-freewalk Q4, Q5): it measures the agent's
/// motion and drives its forward clip to match; it owns the LookHere node.
void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      prepare: (fx) {
        fx.json('json/wbox/t.wbox.json', {'root': floor()});
        // A blocking chore carrying Runner +z at 2 m/s for 2 s.
        Map<String, Object?> at(double z) => {
          'mRot': [0.0, 0.0, 0.0, 1.0],
          'mTrans': [0.0, 0.0, z],
        };
        fx.chore(
          'block.chore',
          chore(
            'block.chore',
            2,
            [
              resource(
                agentResource: true,
                priority: 100000,
                values: [
                  kv('float', 'contribution', [sample(0, 1.0)]),
                  kv('Transform', 'absoluteNode', [
                    sample(0, at(0)),
                    sample(2, at(4)),
                  ]),
                ],
              ),
            ],
            [
              ('Runner', [0]),
            ],
          ),
        );
      },
    ),
  );
  tearDown(() => f.close());

  String r(String e) => 'math.floor(($e) * 1000 + 0.5)';

  test(
    'the forward clip\'s velocity; empty AnimOrChore values reach Lua as nil',
    () {
      f.run(
        'rec(AgentGetForwardAnimVelocity("Runner"), AgentGetProperty("Runner", "Player - Run Anim"))',
      );
      expect(f.out, ['2 nil']);
    },
  );

  test(
    'moving fades the walk in and plays it at the measured speed; stopping fades it out',
    () {
      f.run('fwd = AgentGetWalkAnimatorForwardController("Runner")');
      for (var i = 1; i <= 3; i++) {
        // 2 m/s along +z: the clip's own speed, scale 1.
        f.run('AgentSetPos("Runner", Vector(0, 0, ${2 * i / 30}))');
        f.tick();
      }
      f.run(
        'rec(${r('ControllerGetContribution(fwd)')}, ${r('ControllerGetTime(fwd)')})',
      );
      // The float32 fade reaches 0 on the third still frame; the next resets
      // the time.
      f.tick(4);
      f.run(
        'rec(${r('ControllerGetContribution(fwd)')}, ControllerGetTime(fwd))',
      );
      expect(f.out, ['1000 100', '0 0']);
    },
  );

  // [ORACLE 2026-10-31, Wine oracle, Ep101 Backstage free walk, frame by
  // frame]: at rest the forward is Stopped (0x6dbfef), each moving frame
  // Paused (0x6dbc21 → 0x5fc2f0), a fade-out leaves it as it was.
  test('the forward\'s controller: stopped at rest, paused while moving', () {
    String flags() => 'ControllerIsPlaying(fwd), ControllerIsPaused(fwd)';
    f.run('fwd = AgentGetWalkAnimatorForwardController("Runner")');
    f.tick();
    f.run('rec(${flags()})');
    f.run('AgentSetPos("Runner", Vector(0, 0, ${2 / 30}))');
    f.tick();
    f.run('rec(${flags()}, ${r('ControllerGetContribution(fwd)')})');
    f.tick();
    f.run('rec(${flags()}, ${r('ControllerGetContribution(fwd)')})');
    f.tick(3);
    f.run('rec(${flags()}, ControllerGetTime(fwd))');
    expect(f.out, [
      'false false',
      'true true 333',
      'true true 0',
      'false false 0',
    ]);
  });

  test('a chore\'s blocking moving the agent drives the walk clip: '
      'chore-moved only masks the play frame (0x7deb10 → 0x6db490)', () {
    f.run('''
      fwd = AgentGetWalkAnimatorForwardController("Runner")
      ChorePlay("block.chore")
    ''');
    f.tick(10);
    f.run('rec(ControllerGetContribution(fwd) > 0.5)');
    expect(f.out, ['true']);
  });

  // A chore-valued forward (0x6ddbb0 chore branch; Petra's
  // skM1_move_petraWalkHoldPickAxe.chore in env_forestStage_cs_competition_21):
  // the new controller (looping, the chore's length, priority [0xd892dc])
  // plays the chore by Chore::Play with the WalkAnimator's remap; the
  // velocity is the relativeNode mixer of the chore agent named as the
  // owner (0x7dcd30 → +0x60 → Symbol relativeNode 0xdf8c98); contribution
  // 0 until the owner moves, then the chore cycles with the measured speed.
  test('a chore-valued forward plays the chore as the forward controller and '
      'cycles it while the agent moves', () {
    f.fx
      ..clip(
        'walkc',
        length: 0.8,
        sidecar: {
          'source': 'walkc',
          'length': 0.8,
          'values': [
            {
              'name': 'relativeNode',
              'kind': 'mover',
              'type': 'KeyframedValue<Transform>',
              'flags': 0x04000000,
              'value': kv('Transform', 'relativeNode', [
                sample(0, {
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': [0.0, 0.0, 1.5],
                }, 1),
              ], flags: 0x04000000),
            },
          ],
        },
      )
      ..chore(
        'walkfwd.chore',
        chore(
          'walkfwd.chore',
          0.8,
          [
            resource(
              file: 'walkc.anm',
              typeCrc: TypeCrc.animation,
              resLength: 0.8,
              priority: 1,
            ),
          ],
          [
            ('Runner', [0]),
          ],
        ),
      );
    f.session.agentProps('Runner').set(
      symbolOfLua('Walk Animation - Forward'),
      {
        r'$type': 'AnimOrChore',
        'mhAnim': {r'$handle': '0000000000000000'},
        'mhChore': {r'$handle': 'aaaa00000000000b', 'file': 'walkfwd.chore'},
      },
    );
    f.tick();
    f.run('''
      fwd = AgentGetWalkAnimatorForwardController("Runner")
      rec(ControllerGetPriority(fwd), ${r('ControllerGetLength(fwd)')},
        ControllerGetContribution(fwd), ${r('AgentGetForwardAnimVelocity("Runner")')})
    ''');
    expect(f.out, ['-549 800 0 1500']);
    final inst = f.session.runtime.engine.playing.singleWhere(
      (c) => c.data.name == 'walkfwd.chore',
    );
    expect(inst.agents.single.sceneAgent, 'Runner');
    expect(inst.controller.priority, -549);
    for (var i = 1; i <= 3; i++) {
      // 1.5 m/s along +z: the chore's relativeNode speed, scale 1.
      f.run('AgentSetPos("Runner", Vector(0, 0, ${1.5 * i / 30}))');
      f.tick();
    }
    f.run(
      'rec(${r('ControllerGetContribution(fwd)')}, ${r('ControllerGetTime(fwd)')})',
    );
    // 3 × 1/30: the measured step is the scripted one only. The forward's
    // controller is paused (Update's 0x5fc2f0) and a paused controller's
    // relativeNode doesn't reach the Mover, so the chore never pushes the
    // agent itself [ORACLE 2026-10-24: Ep103 SorenInterior, Jesse's
    // skM1_move_jesseWalkHoldAmulet.chore forward: W held moves her at
    // exactly the clip's 2.717 m/s and she stops the frame it is released].
    expect(f.out.last, '1000 100');
    // The chore's resource follows the forward controller's time (the
    // chores evaluate ahead of WalkAnimator::UpdateAll, so the frame's
    // evaluation saw the previous frame's time, as a clip layer does).
    expect(inst.bindings.single.time, closeTo(2 / 30, 1e-6));
    expect(inst.bindings.single.contribution, greaterThan(0.5));
    // An animation-valued forward again replaces the chore.
    f.session.agentProps('Runner').set(
      symbolOfLua('Walk Animation - Forward'),
      {
        r'$type': 'AnimOrChore',
        'mhAnim': {
          r'$handle': hex64(symbolOfLua('run.anm')),
          'file': 'run.anm',
        },
        'mhChore': {r'$handle': '0000000000000000'},
      },
    );
    f.tick();
    expect(
      f.session.runtime.engine.playing.where(
        (c) => c.data.name == 'walkfwd.chore',
      ),
      isEmpty,
    );
    expect(
      f.session.walkAnimators.values.any((w) => w.forwardAnm == 'run.anm'),
      isTrue,
    );
  });

  test('the PathMover moves at the walk clip\'s speed', () {
    f.run('''
      SceneSetWalkBoxes("a", "t.wbox"); AgentSetPos("Runner", Vector(0.2, 0, 0.8))
      PathAgentTo("Runner", Vector(1.8, 0, 0.2))
    ''');
    f.tick(15);
    f.run('local p = AgentGetWorldPos("Runner"); rec(${r('p.x')})');
    final d = 1.0 / 1.7088007490635062;
    expect(f.out, ['${((0.2 + 1.6 * d) * 1000).round()}']);
  });

  test(
    'LookHere: a node at (0, 1.5, 0) on the root; unknown nodes are nil; AgentHasNode is bones only',
    () {
      f.run('''
      AgentSetPos("Runner", Vector(1, 0, 2))
      local p = AgentGetWorldPos("Runner", "LookHere"); rec(p.x, p.y, p.z)
      local q = AgentGetLookAtPosition("Runner"); rec(q.x, q.y, q.z)
      rec(AgentGetWorldPos("Runner", "Nowhere"), AgentHasNode("Runner", "LookHere"), AgentHasNode("Runner", "head"))
    ''');
      expect(f.out, ['1 1.5 2', '1 1.5 2', 'nil false true']);
    },
  );

  // After WalkAnimatorUsePrioritiesVer2 (Project.lua:52): eyes −548, idle
  // −1000 with a random time scale in the Idle Scale Range and a random
  // start when Idle Force Start < 0 (0x6dd513).
  test('base layers after Ver2: eyes -548; the idle randomised', () {
    f.run(
      'WalkAnimatorUsePrioritiesVer2(1, 2); function b() end SceneOpen("b")',
    );
    f.tick();
    f.run('function a() end SceneOpen("a")');
    f.tick();
    final w = f.session.scenes.findAgent('Walker')!;
    final idle = w.baseLayers['Walk Animation - Idle']!.controller,
        eyes = w.baseLayers['Walk Animation - Eyes']!.controller;
    expect((idle.priority, eyes.priority), (-1000, -548));
    expect(idle.timeScale, inInclusiveRange(0.85, 1.15));
    expect(idle.timeScale, isNot(1.0));
  });
  // The WalkAnimator's key callbacks (0x6dd2d0 Idle, 0x6dd780 Idle Face,
  // 0x6de120 Eyes; REPORT-montage-bugs bug 2): a new value kills the old
  // layer and plays the new one at the key's priority, with no fade; the
  // same value is left alone. The push-ups set Jesse's idle this way.
  test('a new Walk Animation - Idle replaces the idle layer; the same one '
      'is kept', () {
    f.run('function a() end SceneOpen("a")');
    f.tick();
    final w = f.session.scenes.findAgent('Walker')!;
    const key = 'Walk Animation - Idle';
    final old = w.baseLayers[key]!;
    Map<String, Object?> aoc(String file) => {
      r'$type': 'AnimOrChore',
      'mhAnim': {r'$handle': '0000000000000000'},
      'mhChore': {r'$handle': 'aaaa000000000009', 'file': file},
    };
    f.session.agentProps('Walker').set(symbolOfLua(key), aoc('long.chore'));
    f.tick();
    final now = w.baseLayers[key]!;
    expect(now.file, 'long.chore');
    expect(now.priority, -1000);
    expect(old.isPlaying, isFalse);
    expect(w.baseLayers['Walk Animation - Eyes']!.isPlaying, isTrue);
    f.run('''
      local c = AgentGetWalkAnimatorIdleController("Walker")
      rec(ControllerGetPriority(c), ControllerGetLength(c))
    ''');
    expect(f.out.last, '-1000 10');
    f.session.agentProps('Walker').set(symbolOfLua(key), aoc('long.chore'));
    f.tick();
    expect(identical(w.baseLayers[key], now), isTrue);
  });

  // Agent::SetVisible → 0x6dc5c0: hidden, the three layers are Stopped
  // (0x5fc310), not removed; shown, the key callbacks fire (a same-file
  // layer is left alone) and each layer is Played (0x5fc2d0), resuming
  // from its time [ORACLE 2026-10-30, Wine oracle, Ep101 Town Fair: Axel's
  // idle is the same controller through AgentHide true/false, not playing
  // while hidden, its time held, the show's frame fresh].
  test('a hidden agent\'s layers stop and the show resumes the same ones', () {
    f.run('function a() end SceneOpen("a")');
    f.tick(3);
    final w = f.session.scenes.findAgent('Walker')!;
    const key = 'Walk Animation - Idle';
    final idle = w.baseLayers[key]!;
    final eyes = w.baseLayers['Walk Animation - Eyes']!;
    final t0 = idle.controller.time;
    final scale = idle.controller.timeScale;
    f.run('AgentHide("Walker", true)');
    f.tick(4);
    expect(identical(w.baseLayers[key], idle), isTrue);
    expect(identical(w.baseLayers['Walk Animation - Eyes'], eyes), isTrue);
    expect(idle.controller.active, isFalse);
    expect(eyes.controller.active, isFalse);
    expect(idle.controller.time, t0);
    expect(
      f.session.runtime.engine.playing.map((c) => c.controller),
      contains(same(idle.controller)),
    );
    f.run(
      'local c = AgentGetWalkAnimatorIdleController("Walker") '
      'rec(tostring(c ~= nil), tostring(ControllerIsPlaying(c)))',
    );
    expect(f.out.last, 'true false');
    f.run('AgentHide("Walker", false)');
    expect(identical(w.baseLayers[key], idle), isTrue);
    expect(idle.controller.active, isTrue);
    expect(eyes.controller.active, isTrue);
    // The show's frame only clears Play's fresh flag; then it runs on, at
    // its own random scale.
    f.tick();
    expect(idle.controller.time, t0);
    f.tick();
    expect(idle.controller.time, greaterThan(t0));
    expect(idle.controller.timeScale, scale);
  });

  // The Idle key callback (0x6dd2d0) on a hidden agent: a new value kills
  // the stopped layer (0x6dd398) and skips the play (0x6dd3be); the show's
  // callbacks play the new one.
  test('a layer changed while hidden is replaced at the show', () {
    f.run('function a() end SceneOpen("a")');
    f.tick(3);
    final w = f.session.scenes.findAgent('Walker')!;
    const key = 'Walk Animation - Idle';
    final old = w.baseLayers[key]!;
    f.run('AgentHide("Walker", true)');
    f.tick();
    f.session.agentProps('Walker').set(symbolOfLua(key), {
      r'$type': 'AnimOrChore',
      'mhAnim': {r'$handle': '0000000000000000'},
      'mhChore': {r'$handle': 'aaaa000000000009', 'file': 'long.chore'},
    });
    f.tick();
    expect(w.baseLayers[key], isNull);
    expect(
      f.session.runtime.engine.playing.map((c) => c.controller),
      isNot(contains(same(old.controller))),
    );
    f.run('AgentHide("Walker", false)');
    final now = w.baseLayers[key]!;
    expect(now.file, 'long.chore');
    expect(now.controller.active, isTrue);
  });

  // R7 (REPORT-base-layer-remap): the WalkAnimator's chores play with the
  // owner's Idle Agent Remap (then default → owner), so a generic NPC's
  // face chore addressing `Generic` drives the owner.
  test('a base layer addresses its owner through Idle Agent Remap', () {
    f.fx.chore(
      'generic_idle.chore',
      chore(
        'generic_idle.chore',
        2,
        [
          resource(
            resName: '4444444444444444',
            agentResource: true,
            flags: 0x8,
            values: [
              kv('float', 'Speed', [sample(0, 1.0, 1)]),
            ],
          ),
        ],
        [
          ('Generic', [0]),
        ],
      ),
    );
    f.run('function a() end SceneOpen("a")');
    f.tick();
    final w = f.session.scenes.findAgent('Walker')!;
    final props = f.session.propsOf(w);
    // The key comes from module_walk_animator.prop in the game's data.
    props.setLocal(
      symbolOfLua('Idle Agent Remap'),
      'Map<String,String,less<String>>',
      {
        r'$map': [
          ['Generic', 'Walker'],
        ],
      },
    );
    props.set(symbolOfLua('Walk Animation - Idle'), {
      r'$type': 'AnimOrChore',
      'mhAnim': {r'$handle': '0000000000000000'},
      'mhChore': {r'$handle': 'aaaa00000000000a', 'file': 'generic_idle.chore'},
    });
    f.tick();
    final layer = w.baseLayers['Walk Animation - Idle']!;
    expect(layer.file, 'generic_idle.chore');
    expect(
      f.session.runtime.engine.playing
          .where((c) => c.data.name == 'generic_idle.chore')
          .expand((c) => c.agents)
          .map((a) => a.sceneAgent),
      ['Walker'],
    );
  });

  // An animation-valued key (the Ep101 animals' and monsters' idles and
  // faces: 0x6dd5e6, 0x6dd9fa, 0x6de3aa): the clip loops on the owner by
  // its own controller, at −1000 / −1001 / (Ver2) −548; AddAnimation binds
  // it to the owner's scene (0x95fb2b). A new value replaces it; the same
  // one keeps it.
  test('an animation-valued base layer plays its clip on the owner', () {
    f.fx.clip('stand', x: 2, length: 2);
    f.fx.clip('face', joints: [1], length: 3);
    Map<String, Object?> anim(String file) => {
      r'$type': 'AnimOrChore',
      'mhAnim': {r'$handle': hex64(symbolOfLua(file)), 'file': file},
      'mhChore': {r'$handle': '0000000000000000'},
    };
    f.run(
      'WalkAnimatorUsePrioritiesVer2(1, 2); function a() end SceneOpen("a")',
    );
    f.tick();
    final r = f.session.scenes.findAgent('Runner')!;
    final props = f.session.agentProps('Runner');
    props.setLocal(
      symbolOfLua('Walk Animation - Idle'),
      'AnimOrChore',
      anim('stand.anm'),
    );
    props.setLocal(
      symbolOfLua('Walk Animation - Idle Face'),
      'AnimOrChore',
      anim('face.anm'),
    );
    props.setLocal(
      symbolOfLua('Walk Animation - Eyes'),
      'AnimOrChore',
      anim('face.anm'),
    );
    f.tick();
    final idle = r.baseLayers['Walk Animation - Idle']!;
    expect(
      [
        for (final k in Runtime.baseLayerKeys)
          (r.baseLayers[k]!.file, r.baseLayers[k]!.priority),
      ],
      [('stand.anm', -1000), ('face.anm', -1001), ('face.anm', -548)],
    );
    expect(
      [
        for (final l in f.session.runtime.engine.clipLayers)
          if (l.agent == 'Runner' && l.mover) l.anm,
      ],
      ['stand.anm', 'face.anm', 'face.anm'],
    );
    expect(
      f.session.runtime.log.lines.where((l) => l['type'] == 'warning'),
      isEmpty,
    );
    f.run('''
      local c = AgentGetWalkAnimatorIdleController("Runner")
      rec(ControllerGetPriority(c), ControllerGetLength(c))
    ''');
    expect(f.out.last, '-1000 2');
    // It runs on the frame clock, by the owner's scene time scale.
    final t0 = idle.time;
    f.tick(3);
    expect(idle.time, isNot(t0));
    r.scene.timeScale = 0;
    final t1 = idle.time;
    f.tick(3);
    expect(idle.time, t1);
    r.scene.timeScale = 1;
    // The same value keeps the layer; a chore replaces it.
    props.set(symbolOfLua('Walk Animation - Idle'), anim('stand.anm'));
    f.tick();
    expect(identical(r.baseLayers['Walk Animation - Idle'], idle), isTrue);
    props.set(symbolOfLua('Walk Animation - Idle'), {
      r'$type': 'AnimOrChore',
      'mhAnim': {r'$handle': '0000000000000000'},
      'mhChore': {r'$handle': 'aaaa000000000001', 'file': 'long.chore'},
    });
    f.tick();
    expect(idle.isPlaying, isFalse);
    expect(r.baseLayers['Walk Animation - Idle']!.file, 'long.chore');
    expect(
      f.session.runtime.engine.clipLayers.where((l) => l.anm == 'stand.anm'),
      isEmpty,
    );
  });

  // AgentModules_Setup (0x56e950) → 0x6e0bd0: a WalkAnimator for any agent
  // whose props inherit module_walk_animator.prop — no kind or skeleton
  // test — and SetAgent (0x6dfca0) registers the idle/face/eyes keys.
  test('base layers follow the WalkAnimator, not the agent kind: a mesh '
      'agent plays its idle; a character without the module does not', () {
    f.tick();
    final torch = f.session.scenes.findAgent('Torch')!;
    final statue = f.session.scenes.findAgent('Statue')!;
    expect(
      torch.baseLayers['Walk Animation - Idle']?.file,
      'walker_idle.chore',
    );
    expect(statue.baseLayers, isEmpty);
  });
}
