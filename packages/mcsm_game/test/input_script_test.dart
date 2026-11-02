import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _imap(List<(int, int, String)> m) => {
  'root': {
    r'$type': 'InputMapper',
    'mName': 'Test.imap',
    'mMappedEvents': [
      for (final (code, type, fn) in m)
        {
          'mInputCode': code,
          'mEvent': type,
          'mScriptFunction': fn,
          'mControllerIndexOverride': -1,
        },
    ],
  },
};

/// Capture runs drive input from a script: time- and event-triggered clicks
/// and key presses, posted as the engine's own events.
void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(
      prepare: (fx) => fx.json(
        'json/imap/Test.imap.json',
        _imap([
          (0x330, 0, 'OnDown'),
          (0x330, 1, 'OnUp'),
          (0x41, 0, 'OnA'),
          (0x41, 1, 'OnAUp'),
        ]),
      ),
    );
    f.session.controls.focused = true;
    f.run('''
      function OnDown(e) rec("down", e.agentName, GetFrameNumber()) end
      function OnUp(e) rec("up", e.agentName, GetFrameNumber()) end
      function OnA(e) rec("A", GetFrameNumber()) end
      function OnAUp(e) rec("A up", GetFrameNumber()) end
      InputMapperActivate("Test")
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, 5))
    ''');
  });
  tearDown(() => f.close());

  void run(InputScript script, int frames) {
    final r = InputScriptRunner(f.session, script);
    for (var i = 0; i < frames; i++) {
      r.beforeTick();
      f.session.tick();
    }
  }

  test('parse: time and choices triggers; click and key actions', () {
    final s = InputScript.parse('''[
      {"at": 1.5, "click": "Other"},
      {"on": "choices", "n": 2, "after": 0.5, "key": "0x41"}
    ]''');
    expect(s.steps, hasLength(2));
    expect(s.steps[0].at, 1.5);
    expect(s.steps[1].onChoices, 2);
    expect(s.steps[1].after, 0.5);
    expect(s.steps[1].vk, 0x41);
    expect(s.steps[0].click, 'Other');
    expect(() => InputScript.parse('[{"at": 1}]'), throwsFormatException);
  });

  test(
    'a click: the cursor on the agent, the press, then the release a frame later',
    () {
      run(InputScript.parse('[{"at": 0, "click": "Other"}]'), 4);
      final down = f.out.firstWhere((l) => l.startsWith('down')).split(' ');
      final up = f.out.firstWhere((l) => l.startsWith('up')).split(' ');
      expect(down[1], 'Other');
      expect(up[1], 'Other');
      expect(int.parse(up[2]) - int.parse(down[2]), 1);
      expect(f.session.controls.cursor.x, closeTo(.5, 1e-3));
    },
  );

  test('a key press after the n-th choices event', () {
    f.session.runtime.log.add(0.0, 'choices', const {});
    run(
      InputScript.parse(
        '[{"on": "choices", "n": 1, "after": 0.1, "key": "0x41"}]',
      ),
      8,
    );
    expect(f.out.where((l) => l.startsWith('A')).length, 2);
    final t = f.session.runtime.time;
    expect(t, greaterThan(0.1));
  });

  // Episode routes (M0c): a step's time counts from its scene's first
  // open, so a scene's route plays wherever the episode reaches it.
  test('a scene-relative step fires that long after the scene opens', () {
    final r = InputScriptRunner(
      f.session,
      InputScript.parse('[{"scene": "b", "at": 0.05, "key": "0x41"}]'),
    );
    for (var i = 0; i < 6; i++) {
      r.beforeTick();
      f.session.tick();
    }
    bool press(String l) => RegExp(r'^A \d').hasMatch(l);
    expect(f.out.where(press), isEmpty);
    f.run('function b() end SceneOpen("b")');
    for (var i = 0; i < 6; i++) {
      r.beforeTick();
      f.session.tick();
    }
    expect(f.out.where(press), hasLength(1));
  });

  test('a hold: the key down now, up after the given seconds', () {
    run(InputScript.parse('[{"at": 0, "hold": ["0x41", 0.2]}]'), 12);
    final down = f.out.firstWhere((l) => l.startsWith('A ')).split(' ');
    final up = f.out.firstWhere((l) => l.startsWith('A up')).split(' ');
    // 0.2 s at 1/30: the release is posted six frames after the press.
    expect(int.parse(up[2]) - int.parse(down[1]), 6);
  });

  test('a move offsets the cursor once; the game\'s warps then stand', () {
    f.session.controls.cursor = (x: 0.5, y: 0.5);
    final r = InputScriptRunner(
      f.session,
      InputScript.parse('[{"at": 0, "move": [0.1, -0.05]}]'),
    );
    r.beforeTick();
    f.session.tick();
    final moved = f.session.controls.cursor;
    f.run('CursorSetPos(Vector(0.5, 0.5, 0))');
    r.beforeTick();
    f.session.tick();
    expect(moved.x, closeTo(0.6, 1e-9));
    expect(moved.y, closeTo(0.45, 1e-9));
    expect(f.session.controls.cursor.x, closeTo(0.5, 1e-6));
  });

  test('a mouse-button key presses at the cursor without moving it', () {
    f.session.controls.cursor = (x: 0.5, y: 0.5);
    run(InputScript.parse('[{"at": 0, "key": "0x1080"}]'), 3);
    expect(
      f.out.where((l) => l.startsWith('down')).single,
      startsWith('down Other'),
    );
  });

  test('an aim moves by the agent\'s screen position minus the aim point', () {
    // Without a reticle the aim point is the cursor.
    f.session.controls.cursor = (x: 0.3, y: 0.3);
    final r = InputScriptRunner(
      f.session,
      InputScript.parse(
        '[{"at": 0, "aim": "Other"}, {"at": 0.1, "aim": "Other"}]',
      ),
    );
    r.beforeTick();
    f.session.tick();
    final first = f.session.controls.cursor;
    // With the game's reticle at (0.4, 0.4), from a cursor at the centre.
    f.run(
      'function ReticleController_GetScreenPos() return Vector(0.4, 0.4, 0) end',
    );
    f.session.controls.cursor = (x: 0.5, y: 0.5);
    for (var i = 0; i < 4; i++) {
      r.beforeTick();
      f.session.tick();
    }
    expect(first.x, closeTo(0.5, 1e-3));
    expect(first.y, closeTo(0.5, 1e-3));
    expect(f.session.controls.cursor.x, closeTo(0.6, 1e-3));
    expect(f.session.controls.cursor.y, closeTo(0.6, 1e-3));
  });

  test(
    'the host\'s own cursor stands: only the script\'s offsets are one-shot',
    () {
      final r = InputScriptRunner(f.session, InputScript.parse('[]'));
      f.session.controls.hostCursor = (x: 0.3, y: 0.7);
      r.beforeTick();
      f.session.tick();
      expect(f.session.controls.hostCursor, (x: 0.3, y: 0.7));
      expect(f.session.controls.cursor, (x: 0.3, y: 0.7));
    },
  );
}
