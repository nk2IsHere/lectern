import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _prop(
  List<String> parents,
  List<(String, String, Object?)> keys,
) => {
  'root': {
    'flags': 0,
    'parents': [
      for (final p in parents) {r'$handle': hex64(symbolOfLua(p)), 'file': p},
    ],
    'props': [
      for (final (k, t, v) in keys)
        {
          'key': {r'$sym': hex64(symbolOfLua(k))},
          'type': t,
          'value': v,
        },
    ],
  },
};

Map<String, Object?> _trs(double x) => {
  'mRot': [0.0, 0.0, 0.0, 1.0],
  'mTrans': [x, 0.0, 0.0],
};

/// A camera module, the NavCam module (its shipped defaults) and `t_nav`
/// (both, in Track with 0.5 triggers as cam_nav.prop), plus
/// `nav_track.chore`: 1 s trucking its agent from x = −1 to x = 1.
void _navSlice(SliceFixture fx) {
  fx.json(
    'json/prop/module_camera.prop.json',
    _prop([], [
      ('Field of View', 'float', 60.0),
      ('Field of View Scale', 'float', 1.0),
      ('Aspect Ratio', 'float', 0.0),
      ('Clip Plane - Near', 'float', 0.1),
      ('Clip Plane - Far', 'float', 100.0),
    ]),
  );
  fx.json(
    'json/prop/module_nav_cam.prop.json',
    _prop([], [
      (
        'NavCam - Mode',
        'NavCam::EnumMode',
        {r'$type': 'NavCam::EnumMode', 'mVal': 2, 'Baseclass_EnumBase': null},
      ),
      ('NavCam - Target Agent', 'String', ''),
      ('NavCam - Target Agent Node', 'String', ''),
      ('NavCam - Target Offset', 'Vector3', [0.0, 0.0, 0.0]),
      ('NavCam - Home Position', 'Vector3', [0.0, 0.0, 0.0]),
      (
        'NavCam - Animation',
        'AnimOrChore',
        {
          r'$type': 'AnimOrChore',
          'mhAnim': {r'$handle': '0000000000000000'},
          'mhChore': {r'$handle': '0000000000000000'},
        },
      ),
      ('NavCam - Animation Time', 'float', 0.0),
      ('NavCam - Animation Min Time', 'float', 0.0),
      ('NavCam - Animation Max Time', 'float', 1000.0),
      ('NavCam - Dampen', 'float', 5.0),
      ('NavCam - Trigger Horizontal Percentage', 'float', 0.4),
      ('NavCam - Trigger Vertical Percentage', 'float', 0.4),
      ('NavCam - Locked', 'bool', false),
      ('NavCam - Always Active', 'bool', false),
      ('NavCam - Reset on Activate', 'bool', true),
    ]),
  );
  fx.json(
    'json/prop/t_nav.prop.json',
    _prop(
      ['module_camera.prop', 'module_nav_cam.prop'],
      [
        (
          'NavCam - Mode',
          'NavCam::EnumMode',
          {r'$type': 'NavCam::EnumMode', 'mVal': 4, 'Baseclass_EnumBase': null},
        ),
        ('NavCam - Trigger Horizontal Percentage', 'float', 0.5),
        ('NavCam - Trigger Vertical Percentage', 'float', 0.5),
      ],
    ),
  );
  fx.chore(
    'nav_track.chore',
    chore(
      'nav_track.chore',
      1,
      [
        resource(
          resName: '5555555555555555',
          agentResource: true,
          flags: 0x10,
          values: [
            kv('Transform', 'absoluteNode', [
              sample(0, _trs(-1)),
              sample(1, _trs(1)),
            ]),
          ],
        ),
      ],
      [
        ('cam_x', [0]),
      ],
    ),
  );
  // A pan chore keying no transform (the dog-bone station's).
  fx.chore(
    'nav_empty.chore',
    chore(
      'nav_empty.chore',
      1,
      [
        resource(
          resName: '6666666666666666',
          agentResource: true,
          flags: 0x10,
          values: [kv('Transform', 'absoluteNode', [])],
        ),
      ],
      [
        ('cam_x', [0]),
      ],
    ),
  );
  // A chore camera cut: the scene agent's "Active Camera" names cam2.
  fx.chore(
    'cut.chore',
    chore(
      'cut.chore',
      1,
      [
        resource(
          resName: '7777777777777777',
          agentResource: true,
          flags: 0x8,
          values: [
            kv('String', 'Active Camera', [
              sample(0, 'cut.chore:cam2', 1),
            ], flags: 0x05100000),
          ],
        ),
      ],
      [
        ('a.scene', [0]),
      ],
    ),
  );
}

/// NavCams: frame step 18 drives cameras made from module_nav_cam +
/// module_camera props along their animation.
void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture(prepare: _navSlice));
  tearDown(() => f.close());

  String r(String e) => 'math.floor(($e) * 1000 + 0.5)';

  /// A NavCam over nav_track.chore targeting Hero at (hx, 0, 5).
  void navCam({
    String name = 'navA',
    double hx = 0.3,
    bool alwaysActive = true,
  }) => f.run('''
    AgentSetPos("Hero", Vector($hx, 0, 5))
    cam = AgentCreate("$name", "t_nav.prop")
    CameraSetNavChore(cam, "nav_track.chore")
    CameraSetNavTarget(cam, "Hero")
    AgentSetProperty(cam, "NavCam - Always Active", $alwaysActive)
  ''');

  test(
    'a created agent attached keeping its world position follows its parent',
    () {
      f.run('''
      k = AgentCreate("kid", "module_x.prop")
      AgentAttach(k, "Hero")
      AgentSetPos("Hero", Vector(2, 2, 3))
      local p = AgentGetWorldPos(k); rec(p.x, p.y, p.z)
    ''');
      expect(f.out, ['1 0 0']);
    },
  );

  test('a created agent with camera props is a camera', () {
    navCam();
    f.run('rec(CameraGetFOV(cam), CameraGetFOV("kid"))');
    expect(f.out, ['60 0']);
  });

  test('Track: the first update snaps to the time that centres the target', () {
    navCam();
    f.tick();
    f.run('''
      local p = AgentGetWorldPos(cam)
      rec(${r('p.x')}, ${r('AgentGetProperty(cam, "NavCam - Animation Time")')})
    ''');
    expect(f.out, ['300 650']);
  });

  test('Track samples the animation under the camera\'s parent', () {
    navCam();
    f.run('''
      AgentSetPos("Other", Vector(1, 0, 0))
      AgentAttach(cam, "Other", false)
    ''');
    f.tick();
    f.run('''
      local p = AgentGetWorldPos(cam)
      rec(${r('p.x')}, ${r('AgentGetProperty(cam, "NavCam - Animation Time")')})
    ''');
    expect(f.out, ['300 150']);
  });

  test('later moves damp by Dampen·dt and settle', () {
    navCam();
    f.tick();
    f.run('AgentSetPos("Hero", Vector(0.5, 0, 5))');
    f.tick();
    f.run('rec(${r('AgentGetWorldPos(cam).x')}, CameraGetSettled(cam))');
    f.tick(60);
    f.run('rec(${r('AgentGetWorldPos(cam).x')}, CameraGetSettled(cam))');
    final alpha = 5 * f.session.dt;
    expect(f.out, [
      '${((0.3 + 0.2 * alpha) * 1000).round()} false',
      '500 true',
    ]);
  });

  test('a target inside the trigger percentages does not re-solve', () {
    navCam();
    f.run('''
      AgentSetProperty(cam, "NavCam - Trigger Horizontal Percentage", 0.4)
      AgentSetProperty(cam, "NavCam - Trigger Vertical Percentage", 0.4)
    ''');
    f.tick();
    f.run('AgentSetPos("Hero", Vector(0.35, 0, 5))');
    f.tick(5);
    f.run('rec(${r('AgentGetWorldPos(cam).x')})');
    expect(f.out, ['300']);
  });

  test('Time mode clamps the animation time; mode names are coerced', () {
    navCam();
    f.run('''
      AgentSetProperty(cam, "NavCam - Mode", "eAnimation_Time")
      AgentSetProperty(cam, "NavCam - Animation Time", 0.25)
      rec(AgentGetProperty(cam, "NavCam - Mode"))
    ''');
    f.tick();
    f.run('rec(${r('AgentGetWorldPos(cam).x')})');
    f.run('AgentSetProperty(cam, "NavCam - Animation Max Time", 0.1)');
    f.tick();
    f.run('rec(${r('AgentGetWorldPos(cam).x')})');
    // CameraSettle snaps at once.
    f.run('CameraSettle(cam); rec(${r('AgentGetWorldPos(cam).x')})');
    expect(f.out[0], '5');
    expect(f.out[1], '-500');
    expect(f.out[2], isNot('-800'));
    expect(f.out[3], '-800');
  });

  test('an inactive NavCam pauses; activation snaps', () {
    navCam(alwaysActive: false);
    f.tick(2);
    f.run('rec(${r('AgentGetWorldPos(cam).x')})');
    f.run('AgentSetProperty(cam, "NavCam - Always Active", true)');
    f.tick();
    f.run('rec(${r('AgentGetWorldPos(cam).x')})');
    expect(f.out, ['0', '300']);
  });

  test('an animation keying no transform poses the camera at its parent', () {
    navCam();
    f.run('''
      CameraSetNavChore(cam, "nav_empty.chore")
      AgentSetPos("Other", Vector(1, 2, 3))
      AgentAttach(cam, "Other")
    ''');
    f.tick();
    f.run('''
      local p = AgentGetWorldPos(cam)
      rec(${r('p.x')}, ${r('p.y')}, ${r('p.z')})
    ''');
    expect(f.out, ['1000 2000 3000']);
  });

  test('the CameraSetNav* setters write the NavCam keys', () {
    navCam();
    f.run('''
      CameraSetNavMode(cam, "eAnimation_Time")
      CameraSetNavTargetOffset(cam, 1, 2, 3)
      CameraSetNavHome(cam, 4, 5, 6)
      CameraSetNavResetOnActivate(cam, false)
      local o = AgentGetProperty(cam, "NavCam - Target Offset")
      local h = AgentGetProperty(cam, "NavCam - Home Position")
      rec(AgentGetProperty(cam, "NavCam - Mode"), o.x, o.y, o.z, h.z,
        AgentGetProperty(cam, "NavCam - Reset on Activate"),
        AgentGetProperty(cam, "NavCam - Target Agent"))
      rec(CameraGetSettled("cam1"))
    ''');
    expect(f.out, ['5 1 2 3 6 false Hero', 'true']);
  });

  // A pan camera's rig is made and set up by Minecraft2ReticleCameraControl's
  // camera-change callback; at a chore cut that callback is a key callback
  // of flush #5, which runs the keys it writes before the NavCams update, so
  // the new NavCam is posed in the cut's own frame [ORACLE2 Cave Wonders
  // first chored walk].
  test(
    'S2: a NavCam made at a chore camera cut updates in the cut\'s frame',
    () {
      f.close();
      f = SessionFixture(season: 's2', prepare: _navSlice);
      f.run('''
      SceneAddOnCameraChangeCallback("a", "OnCam")
      function OnCam(name)
        if name ~= "cam2" or cam then return end
        AgentSetPos("Hero", Vector(0.3, 0, 5))
        cam = AgentCreate("navA", "t_nav.prop")
        CameraSetNavChore(cam, "nav_track.chore")
        CameraSetNavTarget(cam, "Hero")
        AgentSetProperty(cam, "NavCam - Always Active", true)
      end
      CameraPush("cam1")
      ChorePlay("cut.chore")
    ''');
      for (var i = 0; i < 10 && f.out.isEmpty; i++) {
        f.tick();
        f.run('if cam then rec(${r('AgentGetWorldPos(cam).x')}) end');
      }
      expect(f.out, ['300']);
    },
  );
}
