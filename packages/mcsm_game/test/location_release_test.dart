// A chore's transient `Scene: Location Info` (an attach for the cut) released
// at the chore's end: the Location Info callback (0x4ebfa0) runs with the
// fallback (the stored value, else the scene file's) and the node snaps to
// that placement; no world transform is kept [ORACLE 2026-10-18: Ep102
// NetherTransition obj_medallionOrder and Axel's releases from the cart].
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _attach(String to, List<double> t) => {
  r'$type': 'LocationInfo',
  'mAttachmentAgent': to,
  'mAttachmentNode': {r'$sym': '0000000000000000'},
  'mInitialLocalTransform': {
    r'$type': 'Transform',
    'mRot': [0.0, 0.0, 0.0, 1.0],
    'mTrans': t,
  },
};

void main() {
  test('a released transient attach snaps to the fallback placement', () {
    final f = SessionFixture();
    addTearDown(f.close);
    final s = f.session;
    final other = s.scenes.findAgent('Panel')!;
    final hero = s.scenes.findAgent('Hero')!;
    f.tick();
    final placedParent = other.parent;
    final (placed, _) = other.world;
    s.runtime.properties('Panel').applyChoreOutput(const {}, {
      'Scene: Location Info': _attach('Hero', [0.0, 0.0, 5.0]),
    });
    f.tick();
    expect(identical(other.parent, hero), isTrue);
    final (held, _) = other.world;
    expect([held.x, held.y, held.z], [1.0, 2.0, 8.0]);
    // The chore ends: nothing drives the key any more.
    s.runtime.properties('Panel').applyChoreOutput(const {}, const {});
    f.tick();
    expect(identical(other.parent, placedParent), isTrue);
    final (after, _) = other.world;
    expect([after.x, after.y, after.z], [placed.x, placed.y, placed.z]);
    expect([after.x, after.y, after.z], isNot([1.0, 2.0, 8.0]));
  });

  // AddAnimation (0x960164–0x96026f): a chore's transient Location Info
  // value, when the chore plays, first sets R to the agent's placement then;
  // the held E key leaving at the chore's end puts the node back there
  // [ORACLE 2026-10-29, Wine oracle + gdb: Ep101 WildernessTile's
  // portal-room chore and Jesse].
  test(
    'a transient Location Info value captures the placement at the play',
    () {
      final f = SessionFixture(
        prepare: (fx) => fx.chore(
          'loc.chore',
          chore(
            'loc.chore',
            0.5,
            [
              resource(
                resName: '7777777777777777',
                agentResource: true,
                flags: 0x8,
                values: [
                  kv(
                    'LocationInfo',
                    'Scene: Location Info',
                    const [],
                    flags: 0x05500000,
                  ),
                ],
              ),
            ],
            [
              ('Hero', [0]),
            ],
          ),
        ),
      );
      addTearDown(f.close);
      f.tick();
      f.run('AgentSetPos("Hero", Vector(2, 0, 0)) ChorePlay("loc.chore")');
      f.tick();
      f.run('AgentSetPos("Hero", Vector(3, 0, 0))');
      f.tick(30);
      f.run('local p = AgentGetPos("Hero"); rec(p.x, p.y, p.z)');
      expect(f.out, ['2 0 0']);
    },
  );

  // The capture keeps R's own attachment, not the shown one: while another
  // chore holds an attach in E, the node's local transform is relative to
  // that parent, but R keeps its own (here none), so when every chore is
  // gone the node is at that local transform unattached [ORACLE 2026-10-30,
  // Wine oracle: Ep106 CreepyMansionInterior's cam_cutscene, attached to
  // Jesse by bg_creepyMansionInterior_csTorqueDawgDies_linearBlocker04 when
  // torqueDawgDies_11 plays].
  test('the capture keeps R\'s attachment, not one another chore holds', () {
    Map<String, Object?> attachChore(
      String name,
      double len,
      List<Map<String, Object?>> samples,
    ) => chore(
      name,
      len,
      [
        resource(
          resName: name == 'a.chore' ? '7777777777777771' : '7777777777777772',
          agentResource: true,
          flags: 0x8,
          values: [
            kv(
              'LocationInfo',
              'Scene: Location Info',
              samples,
              flags: 0x05500000,
            ),
          ],
        ),
      ],
      [
        ('Panel', [0]),
      ],
    );
    final f = SessionFixture(
      prepare: (fx) => fx
        ..chore(
          'a.chore',
          attachChore('a.chore', 1.0, [
            sample(0, _attach('Hero', [0.0, 0.0, 5.0]), 1),
          ]),
        )
        ..chore('b.chore', attachChore('b.chore', 0.3, const [])),
    );
    addTearDown(f.close);
    final s = f.session;
    final hero = s.scenes.findAgent('Hero')!;
    final panel = s.scenes.findAgent('Panel')!;
    f.tick();
    f.run('ChorePlay("a.chore")');
    f.tick(3);
    expect(identical(panel.parent, hero), isTrue);
    f.run('ChorePlay("b.chore")');
    f.tick(60);
    expect(panel.parent, isNull);
    final (w, _) = panel.world;
    expect([w.x, w.y, w.z], [0.0, 0.0, 5.0]);
  });

  // 0x95f5f0 on the controller's +0x90 list: a chore's held transient keys
  // leave E when its controller goes (a natural end at frame step 2), and
  // their callbacks run at the next flush, before the frame's scripts and
  // chore values, not at the frame-step-16 apply [ORACLE 2026-10-30, Wine
  // oracle: Ep101 treehouse montage, Jesse at the stone-punching blocks'
  // origin at exe frame 1844, the frame resourceMontage_1 starts].
  test(
    'a chore that ends lets its held keys go before the frame\'s scripts',
    () {
      final f = SessionFixture(
        prepare: (fx) => fx.chore(
          'a.chore',
          chore(
            'a.chore',
            0.3,
            [
              resource(
                resName: '7777777777777771',
                agentResource: true,
                flags: 0x8,
                values: [
                  kv('LocationInfo', 'Scene: Location Info', [
                    sample(0, _attach('Hero', [0.0, 0.0, 5.0]), 1),
                  ], flags: 0x05500000),
                ],
              ),
            ],
            [
              ('Panel', [0]),
            ],
          ),
        ),
      );
      addTearDown(f.close);
      f.tick();
      f.run(
        'local c = ChorePlay("a.chore") '
        'ThreadStart(function() for i = 1, 30 do '
        'local p = AgentGetParent("Panel") '
        'rec(tostring(ControllerIsPlaying(c)), p and AgentGetName(p) or "none") '
        'Yield() end end)',
      );
      f.tick(20);
      expect(f.out, contains('true Hero'));
      expect(f.out.firstWhere((l) => l.startsWith('false')), 'false none');
    },
  );

  // AddAnimation's MakeKeyLocal (0x42d6b0 at 0x960157): when a chore plays,
  // each transient value's key becomes E's own at once, with the value it
  // inherits from R before the capture writes R; its key callbacks run at
  // the next flush with that value, unchanged or not [ORACLE 2026-10-30,
  // Wine oracle: PropertyIsLocal on AgentGetTransientProperties is true
  // right after ChorePlay returns; Ep102 MagnusInterior's griefers get
  // their "Runtime: Visible" callbacks (true, unchanged) at the next flush
  // after cs_magnusFight_1 is played; in the Ep106 swamp Jesse's Location
  // Info callback puts him at R's pre-play value].
  test('a played chore makes its transient keys local in E at once', () {
    final f = SessionFixture(
      prepare: (fx) => fx.chore(
        'hide.chore',
        chore(
          'hide.chore',
          1.0,
          [
            resource(
              resName: '7777777777777777',
              agentResource: true,
              flags: 0x8,
              values: [
                kv('bool', 'Runtime: Visible', [
                  sample(0, false, 1),
                ], flags: 0x05100000),
              ],
            ),
          ],
          [
            ('Hero', [0]),
          ],
        ),
      ),
    );
    addTearDown(f.close);
    f.tick();
    f.run('AgentSetProperty("Hero", "Runtime: Visible", true)');
    f.tick();
    f.run(
      'PropertyAddKeyCallback(AgentGetProperties("Hero"), '
      '"Runtime: Visible", function(k, v) rec("cb", tostring(v)) end)',
    );
    f.run(
      'local e = AgentGetTransientProperties("Hero") '
      'rec("before", tostring(PropertyIsLocal(e, "Runtime: Visible"))) '
      'ChorePlay("hide.chore") '
      'rec("after", tostring(PropertyIsLocal(e, "Runtime: Visible")))',
    );
    expect(f.out, ['before false', 'after true']);
    f.tick();
    // The play's own callback with the unchanged value, then the chore's
    // first value at the frame's flush #5.
    expect(f.out.sublist(2), ['cb true', 'cb false']);
  });
  // ControllerStop (0x5fc310) deactivates without the +0x90 list, so the
  // chore keeps its place in the AnimationManager: its held transient keys
  // stay local in E, mirroring R while it gives nothing, a second chore's
  // kill leaves them there, ControllerPlay resumes it, and only its kill
  // lets them go [ORACLE 2026-10-30, Wine oracle: Ep106 swamp,
  // freerun_tilingStageOne_1 on Jesse stopped, played, killed].
  test('a stopped chore keeps its held keys until it is killed', () {
    Map<String, Object?> attachChore(String name, String res) => chore(
      name,
      5.0,
      [
        resource(
          resName: res,
          agentResource: true,
          flags: 0x8,
          values: [
            kv('LocationInfo', 'Scene: Location Info', [
              sample(0, _attach('Hero', [0.0, 0.0, 5.0]), 1),
            ], flags: 0x05500000),
          ],
        ),
      ],
      [
        ('Panel', [0]),
      ],
    );
    final f = SessionFixture(
      prepare: (fx) => fx
        ..chore('a.chore', attachChore('a.chore', '7777777777777771'))
        ..chore('b.chore', attachChore('b.chore', '7777777777777772')),
    );
    addTearDown(f.close);
    f.tick();
    f.run(
      'H_st = function(tag) '
      'local p = AgentGetParent("Panel") '
      'rec(tag, tostring(PropertyIsLocal(AgentGetTransientProperties("Panel"), '
      '"Scene: Location Info")), p and AgentGetName(p) or "none") end',
    );
    f.run('H_a = ChorePlay("a.chore")');
    f.tick(3);
    f.run('H_st("playing")');
    f.run('ControllerStop(H_a) H_st("stopped")');
    f.tick(2);
    f.run('H_st("stopped later") rec(tostring(ControllerIsPlaying(H_a)))');
    f.run('ControllerPlay(H_a)');
    f.tick(2);
    f.run('H_st("resumed")');
    f.run('ControllerStop(H_a) H_b = ChorePlay("b.chore")');
    f.tick(2);
    f.run('ControllerKill(H_b) H_st("other killed")');
    f.tick(2);
    f.run('H_st("other killed later")');
    f.run('ControllerKill(H_a) H_st("killed")');
    f.tick(2);
    f.run('H_st("killed later")');
    expect(f.out, [
      'playing true Hero',
      'stopped true Hero',
      'stopped later true none',
      'false',
      'resumed true Hero',
      'other killed true Hero',
      'other killed later true none',
      'killed false none',
      'killed later false none',
    ]);
  });
  // 0x7deb10 on the chore controller's +0x94 list runs at every activation:
  // a ControllerStop'd chore played again writes its ChoreAgent attachments
  // anew, a Pause + Play of a playing one doesn't [ORACLE 2026-10-30, Wine
  // oracle, Ep101 Town Fair: skM1_idle_otisHoldsAxe, obj_axeStoneA back on
  // Otis's wrist_R the frame after ControllerPlay; detached again while it
  // plays, it stays detached through ControllerPause + ControllerPlay].
  test('a resumed chore re-applies its ChoreAgent attachment', () {
    final f = SessionFixture(
      prepare: (fx) => fx.chore(
        'hold.chore',
        chore(
          'hold.chore',
          5.0,
          [
            resource(
              resName: '7777777777777773',
              agentResource: true,
              flags: 0x8,
              values: [
                kv('float', 'Speed', [sample(0, 1.0, 1)]),
              ],
            ),
          ],
          [
            ('Panel', [0]),
          ],
          attachments: {
            'Panel': attachment(
              to: 'Hero',
              pos: [0.0, 0.0, 5.0],
              preserveWorldPos: false,
              leaveAttached: true,
            ),
          },
        ),
      ),
    );
    addTearDown(f.close);
    f.tick();
    f.run(
      'H_st = function(tag) local p = AgentGetParent("Panel") '
      'rec(tag, p and AgentGetName(p) or "none") end',
    );
    f.run('H_c = ChorePlay("hold.chore")');
    f.tick(2);
    f.run('H_st("playing")');
    f.run('ControllerStop(H_c)');
    f.tick(2);
    f.run('H_st("stopped")');
    f.run('AgentDetach("Panel")');
    f.tick(2);
    f.run('H_st("detached")');
    f.run('ControllerPlay(H_c)');
    f.tick(2);
    f.run('H_st("resumed")');
    f.run('AgentDetach("Panel")');
    f.tick(2);
    f.run('ControllerPause(H_c) ControllerPlay(H_c)');
    f.tick(2);
    f.run('H_st("pause and play")');
    expect(f.out, [
      'playing Hero',
      'stopped Hero',
      'detached none',
      'resumed Hero',
      'pause and play none',
    ]);
  });
}
