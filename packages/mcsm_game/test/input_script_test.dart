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
    f.session.focused = true;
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
      expect(f.session.cursor.x, closeTo(.5, 1e-3));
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
}
