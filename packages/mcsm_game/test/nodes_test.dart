import 'package:mcsm_chore/mcsm_chore.dart' show AgentState, JointValue;
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart' show GameSessionBoot;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import 'support/session_fixture.dart';

/// `cam.chore` (1 s) and `cam_empty.chore` (1.5 s, empty from 0.5 s): the
/// scene agent's transient "Active Camera" naming cam2.
void _cameraChores(SliceFixture fx) {
  for (final (name, len, samples) in [
    ('cam.chore', 1.0, [sample(0, 'cam.chore:cam2', 1)]),
    (
      'cam_empty.chore',
      1.5,
      [sample(0, 'cam_empty.chore:cam2', 1), sample(0.5, '', 1)],
    ),
  ]) {
    fx.chore(
      name,
      chore(
        name,
        len,
        [
          resource(
            resName: '6666666666666666',
            agentResource: true,
            flags: 0x8,
            values: [kv('String', 'Active Camera', samples, flags: 0x05100000)],
          ),
        ],
        [
          ('a.scene', [0]),
        ],
      ),
    );
  }
}

/// One node per agent: chore movers and Lua setters move the same node.
void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture(prepare: _cameraChores));
  tearDown(() => f.close());

  test('a Lua setter moves the runtime world\'s anchor', () {
    f.run('AgentSetPos("Hero", Vector(5, 0, 0))');
    expect(f.session.runtime.world.local('Hero').translation.storage, [
      5.0,
      0.0,
      0.0,
    ]);
  });

  test('a chore mover moves the agent Lua reads', () {
    f.session.runtime.world.update({
      'Hero': AgentState(
        const {},
        const {},
        JointValue(Quaternion.identity(), Vector3(2, 3, 4)),
      ),
    }, (a, k) => null);
    f.run('local p = AgentGetPos("Hero"); rec(p.x, p.y, p.z)');
    expect(f.out, ['2 3 4']);
  });

  // The scene's "Chore" camera layer: pushed while a chore with the scene
  // agent plays, in front of the Lua layer; its camera is what "Active
  // Camera" ("<chore>:<cam>") names. Its add, at the play, fires the
  // camera-change callbacks with the current camera (the second "changed
  // cam1"). When the layer goes while it held the current camera, that
  // frame's render is skipped (see formats/telltale/engine-api/scenes.md,
  // "The Chore camera layer").
  test(
    'a scene chore\'s Active Camera outranks the Lua layer while it plays; its end skips one render',
    () {
      f.run('''
      SceneAddOnCameraChangeCallback("a", "OnCam")
      function OnCam(name) rec("changed", name) end
      CameraPush("cam1")
      ChorePlay("cam.chore")
    ''');
      f.tick(2);
      f.run('rec(AgentGetName(SceneGetCamera("a")))');
      final skipped = <int>[];
      for (var i = 0; i < 40; i++) {
        f.tick();
        if (!f.session.render.drawn) skipped.add(f.session.frame);
      }
      f.run('rec(AgentGetName(SceneGetCamera("a")))');
      expect(f.out, [
        'changed cam1',
        'changed cam1',
        'changed cam2',
        'cam2',
        'changed cam1',
        'cam1',
      ]);
      expect(skipped, hasLength(1));
    },
  );

  // The skip comes with the layer's removal, wherever in the frame the chore
  // goes (a dialog node ending it after the camera step).
  test(
    'a chore camera killed late in the frame skips that frame\'s render',
    () {
      f.run('''
      CameraPush("cam1")
      gCam = ChorePlay("cam.chore")
    ''');
      f.tick(5);
      f.run('''
      function EnginePostUpdate()
        if gCam then ControllerKill(gCam) gCam = nil end
      end
    ''');
      f.session.postUpdate = true;
      f.tick();
      expect(f.session.render.drawn, isFalse);
      f.run('rec(AgentGetName(SceneGetCamera("a")))');
      expect(f.out, ['cam1']);
    },
  );

  test('a Lua-written Active Camera without a scene chore changes nothing', () {
    f.run('''
      CameraPush("cam1")
      PropertyCreate(AgentGetRuntimeProperties("a.scene"), "Active Camera", "String", "x.chore:cam2")
    ''');
    f.tick();
    f.run('rec(AgentGetName(SceneGetCamera("a")))');
    expect(f.out, ['cam1']);
  });

  // A camera's "Camera Push" key: true pushes it on its scene's layer, false
  // pops it — at setup too (see formats/telltale/engine-api/dialog.md, "UI
  // cameras").
  test('"Camera Push" pushes a camera at setup and pops it when cleared', () {
    f.run('function ui_test() end SceneAdd("ui_test")');
    f.tick();
    f.run('rec(AgentGetName(SceneGetCamera("ui_test")))');
    f.run('AgentSetProperty("ui_cam", "Camera Push", false)');
    f.tick();
    f.run('rec(SceneGetCamera("ui_test"))');
    expect(f.out, ['ui_cam', 'nil']);
  });

  test('engine key callbacks survive a LoadScript reset; Lua ones don\'t', () {
    f.run('function ui_test() end SceneAdd("ui_test")');
    f.tick();
    f.session.loadScript('none');
    f.session.scriptManagerStep();
    f.run('AgentSetProperty("ui_cam", "Camera Push", false)');
    f.tick();
    f.run('rec(SceneGetCamera("ui_test"))');
    expect(f.out, ['nil']);
  });

  // An empty value clears the "Chore" layer's camera: the Lua layer shows
  // while the chore still plays, and its later end skips no render (the
  // layer no longer held the current camera).
  test(
    'an empty Active Camera falls back to the Lua layer; the log follows',
    () {
      f.run('CameraPush("cam1"); ChorePlay("cam_empty.chore")');
      f.tick(2);
      f.run('rec(AgentGetName(SceneGetCamera("a")))');
      f.tick(20);
      f.run('rec(AgentGetName(SceneGetCamera("a")))');
      var skipped = 0;
      for (var i = 0; i < 20; i++) {
        f.tick();
        if (!f.session.render.drawn) skipped++;
      }
      expect(f.out, ['cam2', 'cam1']);
      expect(skipped, 0);
      expect(
        [
          for (final l in f.session.runtime.log.lines)
            if (l['type'] == 'camera') l['name'],
        ],
        ['cam1', 'cam2', 'cam1'],
      );
    },
  );
}
